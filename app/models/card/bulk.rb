# One change to many cards on a board at once: move them to a column, give
# them to a member, set their due date, or archive them. Every card is checked
# with Access before any is changed, and all change in one transaction, so a
# batch with one card the member may not change changes nothing.
class Card::Bulk
  OPERATIONS = %w[ move assign due archive ].freeze

  attr_reader :cards, :by

  def initialize(cards:, by:)
    @cards, @by = cards.to_a, by
  end

  # operation is one of OPERATIONS; column (move), assignee_id (assign) and
  # due_on (due, blank clears it) go with it. Returns how many changed.
  # Raises NotAllowed, or ArgumentError for a request it cannot do.
  def apply(operation, column: nil, assignee_id: nil, due_on: nil)
    raise ArgumentError, "choose what to do with the cards" unless OPERATIONS.include?(operation.to_s)
    raise ArgumentError, "select at least one card" if cards.empty?

    access = Access.new(by)
    cards.each { |card| access.change!(card) }

    Card.transaction do
      cards.each { |card| apply_one(card, operation.to_s, column: column, assignee_id: assignee_id, due_on: due_on) }
    end
    cards.size
  end

  private
    def apply_one(card, operation, column:, assignee_id:, due_on:)
      case operation
      when "move"
        raise ArgumentError, "choose a column" unless column
        card.move_to(column, position: column.active_cards.size, by: by) unless card.archived?
      when "assign"
        ids = (card.assignees.ids + [ assignee_id ]).compact.map(&:to_i).uniq
        card.revise(by: by, assignee_ids: ids) or raise ArgumentError, card.errors.full_messages.to_sentence.downcase
      when "due"
        card.revise(by: by, due_on: due_on.presence) or raise ArgumentError, card.errors.full_messages.to_sentence.downcase
      when "archive"
        card.archive!(by: by) unless card.archived?
      end
    end
end
