# The next card of a repeating card (see Recurring): in the board's first
# column, at the bottom, due one interval on, with the description, the
# priority, the steps unticked, the labels and the assignees. The finished card stops repeating, so
# moving it out of Done and back starts nothing more.
module Card::Recurrence
  extend ActiveSupport::Concern

  # Called inside the move that finished it (Card::Placement, Card::Transfer).
  def spawn_next_occurrence(by)
    first = board.columns.first
    following = Card.new(board: board, column: first, created_by: by, edited_by: by, title: title,
      description: formatted_text&.body&.to_html, due_on: next_due_on, priority: priority, recurrence_rule: recurrence_rule,
      position: Card.next_position(column_id: first.id))
    following.assignees = assignable_members.where(id: assignees.ids).to_a
    following.save!
    labels.each { |label| following.card_labels.create!(label: label) }
    steps.each_with_index do |step, index|
      following.steps.create!(title: step.title, assignee_id: step.assignee_id, due_on: step.due_on, position: index)
    end
    update_columns(recurrence_rule: "none")
    following
  end
end
