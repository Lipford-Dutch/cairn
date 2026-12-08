# Automated actions that run when a card moves into a column (v0.4):
# optionally auto-assigning and starting an active project agent, and/or
# opening a partnership Vote on the card.
class ColumnAutomation < ApplicationRecord
  belongs_to :column
  belongs_to :auto_assign_agent, class_name: "Member", optional: true
  belongs_to :configured_by, class_name: "Member"

  delegate :board, :project, to: :column

  validates :column_id, uniqueness: true
  validate :configured_by_can_change_column
  validate :auto_assign_agent_allowed

  # Saves or clears a column's automation, checking Access#change! on the column.
  def self.configure!(column:, by:, auto_assign_agent_id: nil, auto_enable_vote: false)
    Access.new(by).change!(column)
    enable_vote = ActiveModel::Type::Boolean.new.cast(auto_enable_vote)
    agent_id = auto_assign_agent_id.presence

    if agent_id.nil? && !enable_vote
      column.automation&.destroy!
      column.board.announce_change
      return nil
    end

    automation = column.automation || column.build_automation
    automation.assign_attributes(auto_assign_agent_id: agent_id, auto_enable_vote: enable_vote, configured_by: by)
    column.board.announce_change if automation.save
    automation
  end

  # Runs the column's rules when card is moved into this column by member.
  def apply_to!(card, by:)
    if auto_assign_agent.present? && auto_assign_agent.active? &&
        card.assignable_members.exists?(auto_assign_agent.id) && Access.new(by).start?(auto_assign_agent)
      card.card_assignments.find_or_create_by!(member: auto_assign_agent)
      begin
        WorkRequest.ask(agent: auto_assign_agent, item: card, by: by)
      rescue WorkRequest::Conflict
        nil
      end
    end

    if auto_enable_vote? && card.vote.nil?
      voter = by&.person? ? by : (configured_by if configured_by&.active? && configured_by.person? && Access.new(configured_by).change?(card))
      Vote.open_for(card, by: voter) if voter
    end
  end

  private
    def configured_by_can_change_column
      return if configured_by && column && Access.new(configured_by).change?(column)

      errors.add(:configured_by, "cannot change this column")
    end

    def auto_assign_agent_allowed
      return if auto_assign_agent.blank?

      unless auto_assign_agent.agent? && auto_assign_agent.active?
        errors.add(:auto_assign_agent, "must be an active agent")
        return
      end

      unless project && Membership.exists?(project_id: project.id, member_id: auto_assign_agent.id)
        errors.add(:auto_assign_agent, "must be on this project")
      end

      unless configured_by && Access.new(configured_by).start?(auto_assign_agent)
        errors.add(:auto_assign_agent, "cannot be started by you")
      end
    end
end
