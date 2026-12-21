# A Cairn project (or a card or to-do in it) tied to a record in a connected
# app (SPEC §1 "Link"): the deal a project was started from (§11.3), the chat
# room a project is linked to, or the chat message or thread a card or to-do
# was sent from (§12.2, §12.3). Always team-only (visible_to_clients is
# false): shown to the project's team, never to the client role, as a chip
# with the peer's last preview: title, subtitle and status, as plain text.
# Money and message bodies are never part of it.
#
# A link the connected app made from its side (its link.created) is pending
# until a team member who may change the project accepts it on the project's
# page: until then the app gets no previews, events or items from it.
class Link::ExternalLink < ApplicationRecord
  belongs_to :connection, class_name: "Link::Connection", foreign_key: :link_connection_id, inverse_of: :external_links
  belongs_to :project
  belongs_to :card, optional: true
  belongs_to :todo, optional: true

  normalizes :title, :subtitle, :status, with: ->(text) { Link::ExternalLink.plain(text) }

  validates :remote_app, format: { with: /\A[a-z][a-z0-9-]{1,31}\z/ }
  validates :remote_type, format: { with: /\A[a-z][a-z0-9_]{1,31}\z/ }
  validates :remote_id, format: { with: /\A[A-Za-z0-9_-]{1,64}\z/ }
  validates :visible_to_clients, inclusion: { in: [ false ], message: "must be false: links to connected apps are for the team only" }
  validate :url_on_the_peers_origin
  validate :item_in_project

  scope :for_project_level, -> { where(card_id: nil, todo_id: nil) }
  scope :accepted, -> { where(pending: false) }
  scope :pending, -> { where(pending: true) }
  # What a project's header shows: its own accepted links (not its cards' or to-dos'), oldest first.
  scope :linked_to, ->(project) { accepted.for_project_level.where(project: project).includes(:connection).order(:id) }
  # What a card's or to-do's page shows: the accepted links made on it, oldest first.
  scope :on_item, ->(item) { accepted.where(item.is_a?(Card) ? { card: item } : { todo: item }).includes(:connection).order(:id) }
  # Links waiting for the project's team, on the project or anything in it.
  scope :awaiting, ->(project) { pending.where(project: project).includes(:connection, :card, :todo).order(:id) }
  scope :chat_rooms, -> { where(remote_app: "techat", remote_type: "room") }

  # Single-line plain text, at most 200 characters.
  def self.plain(text)
    text.to_s.gsub(/[\u0000-\u001f\u007f]/, " ").squish.truncate(200).presence
  end

  # The record_ref the peer knows its own record by, for an event's links.
  def record_ref
    { app: remote_app, instance_id: connection.peer_instance_id, type: remote_type, id: remote_id,
      url: remote_url, title: title }.compact
  end

  # A team member who may change the project accepts a link the connected
  # app made: from now on it works as one made here.
  def accept!(by:)
    check_team!(by)
    update!(pending: false)
  end

  # Or declines it: the link goes, and the app is told with link.deleted,
  # without the title of a record it was never shown or who declined.
  def decline!(by:)
    check_team!(by)
    transaction do
      Link::Outbox.link_changed(self, "link.deleted", by: nil, untitled: true) unless connection.revoked?
      destroy!
    end
  end

  def chat_room?
    remote_app == "techat" && remote_type == "room"
  end

  # Does the peer preview this kind of record? A chat message does not.
  def previewable?
    Link::Profile.previewable?(remote_app, remote_type)
  end

  def preview_stale?
    previewable? && (preview_fetched_at.nil? || preview_fetched_at < Link::Previews::CACHE_SECONDS.seconds.ago)
  end

  private
    def check_team!(by)
      access = Access.new(by)
      raise ActiveRecord::RecordNotFound unless pending? && access.team_on?(project)

      access.change!(project)
    end

    def url_on_the_peers_origin
      uri = URI.parse(remote_url.to_s)
      origin = "#{uri.scheme}://#{uri.host}#{":#{uri.port}" unless uri.port == uri.default_port}"
      errors.add(:remote_url, "must be on the connected app's address") unless connection && origin == connection.peer_origin
    rescue URI::InvalidURIError
      errors.add(:remote_url, "is not a web address")
    end

    def item_in_project
      errors.add(:base, "a link is on a card or a to-do, not both") if card && todo
      errors.add(:card, "must be in the project") if card && card.project.id != project_id
      errors.add(:todo, "must be in the project") if todo && todo.project&.id != project_id
    end
end
