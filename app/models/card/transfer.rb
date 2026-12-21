# Moving a card to a column on another board, in this project or another, or
# duplicating it there. The member must be able to change both the card and
# the column (Access on each project). On another board the card goes to the
# bottom of the column; on another project it keeps only the assignees on that
# project, drops labels (labels belong to a project) and step assignees who
# are not there, its history follows it, what showed it to clients or
# anyone with a link is undone (Rehoming), and what it was blocked by or
# blocking is dropped (dropped_dependencies says how many). A duplicate copies the title,
# description, due date, priority, repeat and steps unticked, and the labels and
# assignees only within the same project, never what blocks it.
class Card::Transfer
  MODES = %w[ move duplicate ].freeze

  attr_reader :card, :column, :by, :mode, :dropped_dependencies

  def initialize(card:, column:, by:, mode: "move")
    @card, @column, @by, @mode = card, column, by, mode.to_s
    @same_project = column.board.project_id == card.board.project_id
    @dropped_dependencies = 0
  end

  # Returns the card moved or the new copy. Raises NotAllowed when the member
  # may not change either side, ArgumentError for an unknown mode, a card in
  # the trash or moving an archived card.
  def call
    raise ArgumentError, "choose move or duplicate" unless MODES.include?(mode)

    card.board.check_change!(by)
    column.board.check_change!(by)
    mode == "move" ? move : duplicate
  end

  private
    # Decided before anything moves.
    def same_project?
      @same_project
    end

    def move
      refuse_trashed!
      raise ArgumentError, "an archived card cannot be moved" if card.archived?
      return card.move_to(column, position: column.active_cards.size, by: by) if column.board_id == card.board_id

      from_board, from_column = card.board, card.column_id
      Card.transaction do
        refuse_trashed!
        card.update_columns(board_id: column.board_id, column_id: column.id, position: Card.next_position(column_id: column.id), updated_at: Time.current)
        Card.write_order(Card.active.where(column_id: from_column).ordered.ids, column_id: from_column)
        card.reload
        unless same_project?
          card.update_columns(milestone_id: nil) if card.milestone_id.present?
          members = card.assignable_members.ids
          card.card_assignments.where.not(member_id: members).destroy_all
          card.card_labels.destroy_all
          @dropped_dependencies = card.drop_dependencies
          card.steps.where.not(assignee_id: nil).where.not(assignee_id: members).update_all(assignee_id: nil)
          Rehoming.call(card, column.project, children: card.steps.to_a)
        end
        Event.record(:moved, item: card, by: by, detail: "#{column.board.name} · #{column.name}")
        card.spawn_next_occurrence(by) if card.recurring? && column.terminal?
      end
      from_board.announce_change
      column.board.announce_change
      card.reload
    end

    # Read afresh: it may have been trashed since the card was found.
    def refuse_trashed!
      raise ArgumentError, "a card in the trash cannot be moved or duplicated" if card.reload.trashed?
    end

    def duplicate
      refuse_trashed!
      description = same_project? ? card.formatted_text&.body&.to_html : Rehoming.copy_formatted_text(card.formatted_text, by: by)
      copy = Card.new(board: column.board, column: column, created_by: by, edited_by: by, title: card.title,
        description: description, due_on: card.due_on, priority: card.priority,
        milestone_id: (card.milestone_id if same_project?), recurrence_rule: card.recurrence_rule)
      Card.transaction do
        copy.position = Card.next_position(column_id: column.id)
        copy.assignees = copy.assignable_members.where(id: card.assignees.ids).to_a if same_project?
        copy.save!
        card.labels.each { |label| copy.card_labels.create!(label: label) } if same_project?
        allowed = copy.assignable_members.ids
        card.steps.each_with_index do |step, index|
          copy.steps.create!(title: step.title, due_on: step.due_on, position: index,
            assignee_id: (step.assignee_id if allowed.include?(step.assignee_id)))
        end
      end
      column.board.announce_change
      copy
    end
end
