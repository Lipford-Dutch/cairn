# A checklist line inside a card, with an optional assignee and due date.
class Step < ApplicationRecord
  include Positioned
  include DueDate
  include Step::Activity
  include Searchable

  belongs_to :card
  belongs_to :assignee, class_name: "Member", optional: true

  delegate :project, :board, to: :card

  normalizes :title, with: ->(title) { title.squish }
  validates :title, presence: true, length: { maximum: 200 }
  validate :assignee_on_project, if: :assignee_id_changed?

  scope :in_project, ->(project) { joins(card: :board).where(boards: { project_id: project.id }) }

  def completed?
    completed_at.present?
  end

  # Edits title, assignee_id or due_on. Returns false with errors when invalid.
  def revise(by:, **attributes)
    Access.new(by).change!(self)
    update(attributes.slice(:title, :due_on, :assignee_id)).tap { |saved| board.announce_change if saved }
  end

  def complete!(by:)
    Access.new(by).change!(self)
    unless completed?
      update!(completed_at: Time.current)
      handoff_next_step!(by: by)
    end
    board.announce_change
  end

  def reopen!(by:)
    Access.new(by).change!(self)
    update!(completed_at: nil)
    board.announce_change
  end

  # Moves the step to this place on its card (0 is first).
  def move_to(position, by:)
    Access.new(by).change!(self)
    transaction do
      ids = Step.where(card_id: card_id).where.not(id: id).ordered.ids
      ids.insert(position.to_i.clamp(0, ids.size), id)
      Step.write_order(ids, card_id: card_id)
    end
    board.announce_change
  end

  def remove(by:)
    Access.new(by).change!(self)
    transaction do
      destroy!
      Step.write_order(Step.where(card_id: card_id).ordered.ids, card_id: card_id)
    end
    board.announce_change
  end

  private
    def assignee_on_project
      errors.add(:assignee, "must be someone on this project") if assignee_id && !card.assignable_members.exists?(assignee_id)
    end

    def handoff_next_step!(by:)
      next_step = card.steps.where(completed_at: nil).where("position > ?", position).ordered.first
      next_agent = next_step&.assignee
      return unless next_agent&.agent? && next_agent.active? && card.assignable_members.exists?(next_agent.id)

      requester = handoff_requester_for(next_agent, by: by)
      return unless requester

      card.card_assignments.find_or_create_by!(member: next_agent)
      WorkRequest.ask(agent: next_agent, item: card, by: requester, note: "Next step: #{next_step.title}")
    rescue WorkRequest::Conflict
      nil
    end

    def handoff_requester_for(agent, by:)
      return by if Access.new(by).start?(agent)

      card.work_requests.order(id: :desc).includes(:requested_by).find do |request|
        requester = request.requested_by
        requester&.active? && Access.new(requester).start?(agent) && Access.new(requester).see?(card)
      end&.requested_by
    end
end
