# Assigning an agent to a card or to-do asks it to work (M9). Whoever assigns
# it is the requester: when Access#start? allows them, a WorkRequest is
# queued; when not, the assignment stands and nothing starts, which the item
# shows (#agent_work). Taking the agent off the item cancels its unfinished
# request. Wraps #revise, the one way assignees change, and to-dos made with
# assignees.
module AgentWork
  extend ActiveSupport::Concern

  included do
    has_many :work_requests, as: :item, dependent: :delete_all
    prepend Requesting
    after_save -> { ask_agents([], by: created_by) }, if: :saved_change_to_id?
  end

  module Requesting
    def revise(by:, **attributes)
      transaction do
        before = agent_assignee_ids
        super.tap { |saved| ask_agents(before, by: by) if saved }
      end
    end
  end

  # Each agent assigned, with the request this assignment made (nil when the
  # one who assigned it could not start it).
  def agent_work
    assignment_rows.includes(member: :owned_by).select { |row| row.member.agent? }.map do |row|
      [ row.member, work_requests.where(agent_id: row.member_id, created_at: row.created_at..).order(:id).last ]
    end
  end

  # What is sent: the description as plain text, and the path back here.
  def work_description
    formatted_text&.to_plain_text.to_s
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
      Member.where(id: after - before).find_each { |agent| WorkRequest.ask(agent: agent, item: self, by: by) }
      work_requests.unfinished.where(agent_id: before - after).find_each { |request| request.cancel_unassigned!(by: by) }
    end
end
