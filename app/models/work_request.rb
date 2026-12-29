# Work for an agent: an item (a card or a to-do) assigned to it by someone
# allowed to start it (Access#start?), queued for its owner's connector. It
# holds what is sent, as it was when asked for: the item's title, its
# description as plain text and the path back to it. Nothing else about the
# item is ever sent. States: queued, started, finished, failed, cancelled
# (WorkRequest::Reporting moves between them; WorkRequest::Expiry fails the
# ones a connector lost; WorkRequest::Rechecking cancels the ones whose
# access was lost).
class WorkRequest < ApplicationRecord
  # A report the request's state does not allow, such as finishing one that
  # was cancelled, or one sent with a stale claim. The request is left as it was.
  class Conflict < StandardError; end

  include WorkRequest::Reporting, WorkRequest::Expiry, WorkRequest::Rechecking, WorkRequest::Activity

  STATUSES = %w[ queued started finished failed cancelled ].freeze
  UNFINISHED = %w[ queued started ].freeze

  belongs_to :agent, class_name: "Member"
  belongs_to :requested_by, class_name: "Member"
  belongs_to :project
  # Nil once the item is deleted; its requests are kept, cancelled.
  belongs_to :item, polymorphic: true, optional: true
  belongs_to :cancelled_by, class_name: "Member", optional: true
  has_many :logs, -> { order(:id) }, class_name: "WorkRequestLog", dependent: :destroy

  enum :status, STATUSES.index_by(&:itself), default: "queued", validate: true

  scope :unfinished, -> { where(status: UNFINISHED) }
  # Work for the agents this person owns: what their connector may see.
  scope :for_owner, ->(person) { where(agent_id: Member.agent.where(owned_by: person).select(:id)) }

  # Asks agent to work on item, for by. Returns the queued request, or nil
  # when by may not start the agent, or the agent could not work on the item:
  # the assignment then stands and nothing starts. Raises Conflict when the
  # agent already has unfinished work on the item (one at a time, kept by a
  # unique index, so two asking at once cannot both queue it).
  def self.ask(agent:, item:, by:, note: nil)
    return unless Access.new(by).start?(agent) && item.agent_work_blocker(agent).nil?

    description = [ note.to_s.strip.presence, item.work_description.presence ].compact.join("\n\n")
    transaction(requires_new: true) do
      create!(agent: agent, requested_by: by, project: item.project, item: item,
        title: item.title, description: description, path: item.work_path)
    end
  rescue ActiveRecord::RecordNotUnique
    raise Conflict, "#{agent.name} is already working on this"
  end

  # Hands out as WorkRequest::Reporting does, and notes who took it: the agent
  # itself (next_work) or a connector, so its item can say which.
  def self.hand_out(agent_ids, by_agent: false)
    super(agent_ids)&.tap { |request| request.update_column(:taken_by_agent, by_agent) }
  end

  # What the agent's session is given: the title, the description as plain
  # text and the link back, in that order. The description is left out while
  # the item is in the trash and once it is deleted, for every reader.
  def text(base_url)
    [ title, (description.presence unless item_gone?), url(base_url) ].compact.join("\n\n")
  end

  # Asked of the database: the item may have been loaded before it went.
  def item_gone?
    item.nil? || item.class.uncached { item.class.not_trashed.where(id: item_id).none? }
  end

  def url(base_url)
    base_url.to_s.chomp("/") + path
  end

  def unfinished?
    status.in?(UNFINISHED)
  end

  def handed_out?
    handed_out_at.present?
  end

  # Whoever asked, and the agent's owner, may cancel it while it is unfinished,
  # but not while viewing its project as a client (Access#client_view?).
  def cancellable_by?(member)
    unfinished? && member.present? && member.active? && member.person? && !member.read_only? &&
      (member.id == requested_by_id || member.id == agent.owned_by_id) && !Access.new(member).client_view?(project)
  end

  # Queued for an agent that does not pull its own work, while none of its
  # owner's connectors has checked in lately.
  def waiting_for_connector?
    queued? && !agent.pulls_work? && !ConnectorToken.checked_in_for?(agent.owned_by)
  end

  # Queued, not yet taken, for an agent that asks for its own work (next_work).
  def waiting_for_agent?
    queued? && !handed_out? && agent.pulls_work?
  end

  # Why a report on it is refused when it was cancelled: who did it and why.
  def cancellation
    [ "it was cancelled", (" by #{cancelled_by.display_name}" if cancelled_by), (": #{reason}" if reason.present?),
      "; stop working on it" ].join
  end
end
