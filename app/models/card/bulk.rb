# One change to many cards on a board at once: move them to a column, give
# them to a member or take them off one, set or clear their due date, set
# their priority, put a label on them, archive them or move them to trash.
# Every card is checked with Access before any is changed, and all change in
# one transaction, so a batch with one card the member may not change
# changes nothing.
class Card::Bulk
  OPERATIONS = %w[ move assign unassign due undue priority label milestone archive trash ].freeze

  attr_reader :cards, :by

  def initialize(cards:, by:)
    @cards, @by = cards.to_a, by
  end

  # operation is one of OPERATIONS; column (move), assignee_id (assign and
  # unassign), due_on (due, required), priority (blank clears it),
  # label_id (label) and milestone_id (milestone; blank clears it) go with it.
  # Returns how many changed. Raises NotAllowed, or ArgumentError for a request it cannot do.
  def apply(operation, column: nil, assignee_id: nil, due_on: nil, priority: nil, label_id: nil, milestone_id: nil)
    operation = operation.to_s
    raise ArgumentError, "choose what to do with the cards" unless OPERATIONS.include?(operation)
    raise ArgumentError, "select at least one card" if cards.empty?

    options = {
      column: column, assignee_id: assignee_id, due_on: due_on, priority: priority,
      label: find_label(operation, label_id), milestone: find_milestone(operation, milestone_id)
    }
    check_options!(operation, options)

    access = Access.new(by)
    cards.each { |card| access.change!(card) }

    Card.transaction do
      cards.each { |card| apply_one(card, operation, **options) }
    end
    cards.size
  end

  private
    def check_options!(operation, options)
      case operation
      when "move" then raise ArgumentError, "choose a column" unless options[:column]
      when "assign", "unassign" then raise ArgumentError, "choose a member" if options[:assignee_id].blank?
      when "due" then raise ArgumentError, "choose a due date" if options[:due_on].blank?
      end
    end

    # A label of the cards' project, or nil when the operation needs none.
    def find_label(operation, label_id)
      return unless operation == "label"
      raise ArgumentError, "choose a label" if label_id.blank?

      projects = cards.map(&:project).uniq
      raise ArgumentError, "the cards must be in one project" unless projects.one?

      projects.first.labels.find_by(id: label_id) or raise ArgumentError, "choose a label of this project"
    end

    # A milestone of the cards' project, or nil when clearing or not needed.
    def find_milestone(operation, milestone_id)
      return unless operation == "milestone"
      return if milestone_id.blank?

      projects = cards.map(&:project).uniq
      raise ArgumentError, "the cards must be in one project" unless projects.one?

      projects.first.milestones.find_by(id: milestone_id) or raise ArgumentError, "choose a milestone of this project"
    end

    def apply_one(card, operation, column:, assignee_id:, due_on:, priority:, label:, milestone:)
      case operation
      when "move"
        card.move_to(column, position: column.active_cards.size, by: by) unless card.archived?
      when "assign"
        revise(card, assignee_ids: (card.assignees.ids + [ assignee_id ]).map(&:to_i).uniq)
      when "unassign"
        revise(card, assignee_ids: card.assignees.ids - [ assignee_id.to_i ])
      when "due"
        revise(card, due_on: due_on)
      when "undue"
        revise(card, due_on: nil)
      when "priority"
        revise(card, priority: priority.presence)
      when "label"
        card_label = card.add_label(label, by: by)
        raise ArgumentError, card_label.errors.full_messages.to_sentence.downcase unless card_label.persisted?
      when "milestone"
        revise(card, milestone_id: milestone&.id)
      when "archive"
        card.archive!(by: by) unless card.archived?
      when "trash"
        card.trash!(by: by)
      end
    end

    def revise(card, **changes)
      card.revise(by: by, **changes) or raise ArgumentError, card.errors.full_messages.to_sentence.downcase
    end
end
