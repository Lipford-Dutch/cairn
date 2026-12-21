# A unit of work on a board: a title, a formatted description, assignees, a due
# date and steps. It sits in one column at a position (see Positioned and
# Card::Placement). An archived card leaves the column's order but keeps its
# column, so restoring puts it back at the bottom.
class Card < ApplicationRecord
  include Positioned, Card::Placement, Card::Archiving, FormattedText, Commentable
  include DueDate
  include Card::Activity
  include Searchable
  include AgentWork
  include Votable, Reactable, Subscribable
  include Recurring, Holdable, Card::Recurrence
  include Backlinkable
  include Trashable
  include Shareable, Card::Integrations
  include Card::Priority
  include Card::Dependencies

  belongs_to :board
  belongs_to :column
  belongs_to :created_by, class_name: "Member"
  belongs_to :milestone, optional: true
  has_many :card_assignments, dependent: :destroy
  has_many :assignees, through: :card_assignments, source: :member
  has_many :card_labels, dependent: :destroy
  has_many :labels, through: :card_labels
  has_many :steps, -> { ordered }, dependent: :destroy
  # Capped as a message's body is.
  has_formatted_text :description, max: Writing::MAX_LENGTH

  delegate :project, to: :board

  normalizes :title, with: ->(title) { title.squish }
  validates :title, presence: true, length: { maximum: 200 }
  validate :column_on_same_board
  validate :milestone_in_same_project

  scope :in_project, ->(project) { joins(:board).where(boards: { project_id: project.id }) }

  REVISABLE = %i[ title description due_on priority milestone_id assignee_ids blocked_by_ids recurrence_rule on_hold on_hold_reason ].freeze

  # Edits the details; give any of title, description, due_on, priority, milestone_id, assignee_ids,
  # blocked_by_ids, recurrence_rule, on_hold and on_hold_reason. Assignees must be active
  # members of the project; blocked_by_ids replaces what the card waits on
  # (Card::Dependencies). Returns false with errors when invalid.
  def revise(by:, **attributes)
    Access.new(by).change!(self)
    attributes = attributes.slice(*REVISABLE)
    attributes[:milestone_id] = attributes[:milestone_id].presence if attributes.key?(:milestone_id)
    if attributes.key?(:assignee_ids)
      ids = Array(attributes.delete(:assignee_ids)).compact_blank
      unless ids.all? { |id| id.is_a?(Integer) || id.to_s.match?(/\A\d+\z/) }
        errors.add(:assignees, "must be given as member ids")
        return false
      end
      ids = ids.map(&:to_i)
      attributes[:assignees] = assignable_members.where(id: ids).to_a
      if attributes[:assignees].size != ids.uniq.size
        errors.add(:assignees, "must be people on this project")
        return false
      end
    end
    blocked_by_ids = Array(attributes.delete(:blocked_by_ids)).compact_blank if attributes.key?(:blocked_by_ids)
    self.edited_by = by
    # A savepoint, so a refused blocker undoes the rest even inside another transaction.
    saved = transaction(requires_new: true) do
      update(attributes) && (blocked_by_ids.nil? || replace_blockers(blocked_by_ids) || raise(ActiveRecord::Rollback))
    end || false
    board.announce_change if saved
    saved
  end

  # Who may be assigned: active members of the project.
  def assignable_members
    Member.active.where(id: project.memberships.team.select(:member_id)).by_name
  end

  # Ticked steps out of all steps, for the board ("3 of 7"). Uses loaded steps
  # when they are there, so a board needs no query per card.
  def progress
    [ steps.count(&:completed?), steps.size ]
  end

  def add_step(by:, title:, assignee_id: nil, due_on: nil)
    Access.new(by).change!(self)
    step = steps.new(title: title, due_on: due_on, assignee_id: assignee_id.presence)
    transaction do
      step.position = Step.next_position(card_id: id)
      step.save
    end
    board.announce_change if step.persisted?
    step
  end

  def add_label(label, by:)
    Access.new(by).change!(self)
    card_label = card_labels.find_or_initialize_by(label: label)
    return card_label if card_label.persisted?

    board.announce_change if card_label.save
    card_label
  end

  def remove_label(label, by:)
    Access.new(by).change!(self)
    card_label = card_labels.find_by(label: label)
    return false unless card_label

    card_label.destroy!
    board.announce_change
    true
  end

  private
    def column_on_same_board
      errors.add(:column, "must be on the card's board") if column && board_id && column.board_id != board_id
    end

    def milestone_in_same_project
      return if milestone_id.blank?
      return if milestone && board && milestone.project_id == board.project_id

      errors.add(:milestone, "must belong to this project")
    end
end
