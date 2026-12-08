# Assigning an agent to a card or to-do asks it to work (M9). Whoever assigns
# it is the requester: when Access#start? allows them, a WorkRequest is
# queued; when not, the assignment stands and nothing starts, which the item
# shows (#agent_work), and someone who may start it can later (#start_agent!).
# Taking the agent off the item cancels its unfinished requests; so do
# archiving a card and deleting the item, which keeps the requests.
module AgentWork
  extend ActiveSupport::Concern

  included do
    has_many :work_requests, as: :item, inverse_of: :item
    prepend Requesting
    prepend Archiving if method_defined?(:archive!)
    after_save -> { ask_agents([], by: created_by) }, if: :saved_change_to_id?
    before_destroy :cancel_work_for_deletion
  end

  module Requesting
    def revise(by:, **attributes)
      transaction do
        before = agent_assignee_ids
        super.tap { |saved| ask_agents(before, by: by) if saved }
      end
    end
  end

  module Archiving
    def archive!(by:)
      super.tap { work_requests.unfinished.find_each(&:recheck!) }
    end
  end

  # Starts an agent already assigned here, for by, when it is not working on
  # this already: for an assignment that started nothing, or to go again.
  def start_agent!(agent, by:, note: nil)
    Access.new(by).change!(self)
    raise NotAllowed, "only its owner, or someone they allow, starts #{agent.name}" unless Access.new(by).start?(agent)
    raise NotAllowed, "#{agent.name} is not assigned to this" unless assignees.include?(agent)
    raise WorkRequest::Conflict, "#{agent.name} is already working on this" if work_requests.unfinished.exists?(agent: agent)

    WorkRequest.ask(agent: agent, item: self, by: by, note: note) or raise NotAllowed, agent_work_blocker(agent)
  end

  # Each agent assigned, with its unfinished requests here and the latest
  # one this assignment made, oldest first (empty when the one who assigned
  # it could not start it).
  def agent_work
    assignment_rows.includes(member: :owned_by).select { |row| row.member.agent? }.map do |row|
      mine = work_requests.where(agent_id: row.member_id).includes(:logs).order(:id)
      latest = mine.where(created_at: row.created_at..).last
      [ row.member, (mine.unfinished.to_a + [ latest ]).compact.uniq.sort_by(&:id) ]
    end
  end

  # Why agent could not work on this now, or nil: it must see and change the
  # item, and the item must not be archived (nor its list, nor its project).
  def agent_work_blocker(agent)
    access = Access.new(agent)
    return "its agent is no longer on the project" unless access.see?(self)
    return "its project was archived" if project.archived?
    return "its card was archived" if respond_to?(:archived?) && archived?
    return "its item was trashed" if respond_to?(:trashed?) && trashed?
    return "its to-do list was archived" if respond_to?(:todo_list) && todo_list.archived?

    "its agent can no longer change it" unless access.change?(self)
  end

  # What is sent: the description as plain text, with no files: an attached
  # file's name or caption never reaches a connector. Mentions stay, as @Name.
  def work_description
    content = formatted_text&.body
    return "" if content.blank?

    mentions = content.attachments.select { |attachment| attachment.attachable.is_a?(Member) }.map { |attachment| attachment.node["sgid"] }
    fragment = content.fragment.replace(ActionText::Attachment.tag_name) { |node| mentions.include?(node["sgid"]) ? node : "" }
    ActionText::Content.new(fragment.to_html).to_plain_text.gsub(/[ \t]+\n/, "\n").gsub(/\n{3,}/, "\n\n").strip
  end

  def work_path
    Rails.application.routes.url_helpers.polymorphic_path([ project, self ])
  end

  def announce_work_change
    respond_to?(:board) ? board.announce_change : announce_change
  end

  private
    def assignment_rows
      respond_to?(:card_assignments) ? card_assignments : assignments
    end

    def agent_assignee_ids
      assignees.agent.ids
    end

    def ask_agents(before, by:)
      after = agent_assignee_ids
      Member.where(id: after - before).find_each do |agent|
        WorkRequest.ask(agent: agent, item: self, by: by)
      rescue WorkRequest::Conflict
        # It is already working on this: nothing more to ask.
      end
      work_requests.unfinished.where(agent_id: before - after).find_each { |request| request.cancel_unassigned!(by: by) }
    end

    # The rows are kept, so a connector reading one sees it cancelled.
    def cancel_work_for_deletion
      now = Time.current
      work_requests.unfinished.update_all(status: "cancelled", reason: "its item was deleted", ended_at: now, updated_at: now)
    end
end
