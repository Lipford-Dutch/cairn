require "test_helper"

class BulkTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @sam = members(:teammate)
    @cards = [ cards(:frame_walls), cards(:hang_doors) ]
  end

  test "cards move together" do
    assert_equal 2, Card::Bulk.new(cards: @cards, by: @pat).apply("move", column: columns(:alpha_doing))
    assert @cards.all? { |card| card.reload.column == columns(:alpha_doing) }
  end

  test "cards are given to a member, keeping who had them" do
    @cards.first.revise(by: @pat, assignee_ids: [ @pat.id ])
    Card::Bulk.new(cards: @cards, by: @pat).apply("assign", assignee_id: @sam.id.to_s)
    assert_equal [ @pat, @sam ].sort_by(&:id), @cards.first.reload.assignees.sort_by(&:id)
    assert_equal [ @sam ], @cards.second.reload.assignees.to_a
  end

  test "cards get a due date, and archive" do
    Card::Bulk.new(cards: @cards, by: @pat).apply("due", due_on: "2027-01-15")
    assert @cards.all? { |card| card.reload.due_on == Date.new(2027, 1, 15) }
    Card::Bulk.new(cards: @cards, by: @pat).apply("archive")
    assert @cards.all? { |card| card.reload.archived? }
  end

  test "set due date needs a date, and clear due date clears it" do
    Card::Bulk.new(cards: @cards, by: @pat).apply("due", due_on: "2027-01-15")
    error = assert_raises(ArgumentError) { Card::Bulk.new(cards: @cards, by: @pat).apply("due", due_on: "") }
    assert_equal "choose a due date", error.message
    assert @cards.all? { |card| card.reload.due_on == Date.new(2027, 1, 15) }

    Card::Bulk.new(cards: @cards, by: @pat).apply("undue")
    assert @cards.all? { |card| card.reload.due_on.nil? }
  end

  test "cards are taken off a member, keeping the others" do
    @cards.each { |card| card.revise(by: @pat, assignee_ids: [ @pat.id, @sam.id ]) }
    Card::Bulk.new(cards: @cards, by: @pat).apply("unassign", assignee_id: @sam.id.to_s)
    assert @cards.all? { |card| card.reload.assignees.to_a == [ @pat ] }
    assert_raises(ArgumentError) { Card::Bulk.new(cards: @cards, by: @pat).apply("unassign") }
  end

  test "cards get a priority, and lose it" do
    Card::Bulk.new(cards: @cards, by: @pat).apply("priority", priority: "high")
    assert @cards.all? { |card| card.reload.priority == "high" }
    assert_raises(ArgumentError) { Card::Bulk.new(cards: @cards, by: @pat).apply("priority", priority: "loud") }
    assert @cards.all? { |card| card.reload.priority == "high" }
    Card::Bulk.new(cards: @cards, by: @pat).apply("priority", priority: "")
    assert @cards.all? { |card| card.reload.priority.nil? }
  end

  test "cards get a label of their project, once" do
    label = Label.create_for(project: projects(:alpha), by: @pat, name: "Framing")
    2.times { Card::Bulk.new(cards: @cards, by: @pat).apply("label", label_id: label.id) }
    assert @cards.all? { |card| card.reload.labels.to_a == [ label ] }

    secret = Label.create_for(project: projects(:beta), by: members(:owner), name: "Secret")
    assert_raises(ArgumentError) { Card::Bulk.new(cards: @cards, by: @pat).apply("label", label_id: secret.id) }
    assert_raises(ArgumentError) { Card::Bulk.new(cards: @cards, by: @pat).apply("label") }
  end

  test "cards move to trash together" do
    assert_equal 2, Card::Bulk.new(cards: @cards, by: @pat).apply("trash")
    assert @cards.all? { |card| card.reload.trashed? }
    assert_equal [ cards(:pour_footing) ], boards(:alpha_board).cards.active.to_a
  end

  test "one card the member cannot change stops the whole batch" do
    batch = @cards + [ cards(:beta_card) ]
    assert_raises(NotAllowed) { Card::Bulk.new(cards: batch, by: @pat).apply("archive") }
    assert @cards.none? { |card| card.reload.archived? }
  end

  test "an invalid change rolls the batch back" do
    assert_raises(ArgumentError) { Card::Bulk.new(cards: @cards, by: @pat).apply("assign", assignee_id: members(:other).id) }
    assert @cards.all? { |card| card.reload.assignees.empty? }
  end

  test "an unknown operation is refused" do
    assert_raises(ArgumentError) { Card::Bulk.new(cards: @cards, by: @pat).apply("delete") }
  end

  test "to-dos move, get a member and a due date, and are marked done together" do
    todos = [ todos(:nails), todos(:trim) ]
    Todo::Bulk.new(todos: todos, by: @pat).apply("assign", assignee_id: @sam.id)
    Todo::Bulk.new(todos: todos, by: @pat).apply("due", due_on: "2027-02-01")
    assert todos.all? { |todo| todo.reload.assignees.include?(@sam) && todo.due_on == Date.new(2027, 2, 1) }

    Todo::Bulk.new(todos: todos, by: @pat).apply("move", todo_list: todo_lists(:later))
    assert todos.all? { |todo| todo.reload.todo_list == todo_lists(:later) }

    Todo::Bulk.new(todos: todos, by: @pat).apply("complete")
    assert todos.all? { |todo| todo.reload.completed? }
  end

  test "a to-do the member cannot change stops the whole batch" do
    assert_raises(NotAllowed) { Todo::Bulk.new(todos: [ todos(:nails), todos(:hidden) ], by: @pat).apply("complete") }
    assert_not todos(:nails).reload.completed?
  end

  test "bulk due requires a date and clear_due clears it" do
    batch = [ todos(:nails), todos(:trim) ]
    Todo::Bulk.new(todos: batch, by: @pat).apply("due", due_on: "2027-02-01")
    assert_raises(ArgumentError) { Todo::Bulk.new(todos: batch, by: @pat).apply("due", due_on: "") }
    assert batch.all? { |todo| todo.reload.due_on == Date.new(2027, 2, 1) }

    Todo::Bulk.new(todos: batch, by: @pat).apply("clear_due")
    assert batch.all? { |todo| todo.reload.due_on.nil? }
  end
end
