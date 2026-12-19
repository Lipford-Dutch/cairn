# A Cairn project (or a card in it) tied to a record in a connected app, such
# as the deal a project was started from (SPEC §1 "Link", §11.3). Shown on the
# project header to its team only, never to the client role, as a chip with
# the peer's last preview: title, subtitle and status, as plain text. Money is
# never part of it.
class Link::ExternalLink < ApplicationRecord
  belongs_to :connection, class_name: "Link::Connection", foreign_key: :link_connection_id, inverse_of: :external_links
  belongs_to :project
  belongs_to :card, optional: true

  normalizes :title, :subtitle, :status, with: ->(text) { Link::ExternalLink.plain(text) }

  validates :remote_app, format: { with: /\A[a-z][a-z0-9-]{1,31}\z/ }
  validates :remote_type, format: { with: /\A[a-z][a-z0-9_]{1,31}\z/ }
  validates :remote_id, format: { with: /\A[A-Za-z0-9_-]{1,64}\z/ }
  validate :url_on_the_peers_origin
  validate :card_in_project

  scope :for_project_level, -> { where(card_id: nil) }
  # What a project's header shows: its own links (not its cards'), oldest first.
  scope :linked_to, ->(project) { for_project_level.where(project: project).includes(:connection).order(:id) }

  # Single-line plain text, at most 200 characters.
  def self.plain(text)
    text.to_s.gsub(/[\u0000-\u001f\u007f]/, " ").squish.truncate(200).presence
  end

  # The record_ref the peer knows its own record by, for an event's links.
  def record_ref
    { app: remote_app, instance_id: connection.peer_instance_id, type: remote_type, id: remote_id,
      url: remote_url, title: title }.compact
  end

  def preview_stale?
    preview_fetched_at.nil? || preview_fetched_at < Link::Previews::CACHE_SECONDS.seconds.ago
  end

  private
    def url_on_the_peers_origin
      uri = URI.parse(remote_url.to_s)
      origin = "#{uri.scheme}://#{uri.host}#{":#{uri.port}" unless uri.port == uri.default_port}"
      errors.add(:remote_url, "must be on the connected app's address") unless connection && origin == connection.peer_origin
    rescue URI::InvalidURIError
      errors.add(:remote_url, "is not a web address")
    end

    def card_in_project
      errors.add(:card, "must be in the project") if card && card.project.id != project_id
    end
end
