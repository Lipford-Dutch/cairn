require "test_helper"

class RecurringTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
  end

  test "intervals shift a date" do
    date = Date.new(2026, 1, 31)
    assert_equal Date.new(2026, 2, 1), Recurring.shift(date, "daily")
    assert_equal Date.new(2026, 2, 7), Recurring.shift(date, "weekly")
    assert_equal Date.new(2026, 2, 14), Recurring.shift(date, "biweekly")
    assert_equal Date.new(2026, 2, 28), Recurring.shift(date, "monthly")
    assert_equal Date.new(2026, 4, 30), Recurring.shift(date, "quarterly")
    assert_equal Date.new(2027, 1, 31), Recurring.shift(date, "yearly")
  end

  test "an unknown rule is refused" do
    todo = todos(:nails)
    assert_not todo.revise(by: @pat, recurrence_rule: "hourly")
    assert todo.errors[:recurrence_rule].any?
  end

  test "completing a repeating to-do starts the next one in the same list and group" do
    group = TodoGroup.start(todo_list: todo_lists(:punch), by: @pat, name: "Weekly")
    todo = todos(:paint)
    todo.revise(by: @pat, recurrence_rule: "weekly", notes: "<p>Two coats</p>", assignee_ids: [ @pat.id ], todo_group_id: group.id)
    due = todo.due_on

    assert_difference -> { Todo.count }, 1 do
      todo.complete!(by: @pat)
    end
    following = Todo.order(:id).last
    assert_equal "Paint the door", following.title
    assert_equal due + 1.week, following.due_on
    assert_equal "weekly", following.recurrence_rule
    assert_equal group, following.todo_group
    assert_equal [ @pat ], following.assignees.to_a
    assert_includes following.notes.to_plain_text, "Two coats"
    assert_not following.completed?
    assert_equal "none", todo.reload.recurrence_rule
  end

  test "reopening and completing the finished copy again starts nothing more" do
    todo = todos(:nails)
    todo.revise(by: @pat, recurrence_rule: "daily")
    todo.complete!(by: @pat)
    assert_no_difference -> { Todo.count } do
      todo.reopen!(by: @pat)
      todo.complete!(by: @pat)
    end
  end

  test "a repeating to-do with no due date is next due one interval from today" do
    todo = todos(:nails)
    todo.revise(by: @pat, recurrence_rule: "monthly")
    todo.complete!(by: @pat)
    assert_equal Date.current >> 1, Todo.order(:id).last.due_on
  end

  test "moving a repeating card into Done starts the next one in the first column" do
    card = cards(:pour_footing)
    label = Label.create_for(project: projects(:alpha), by: @pat, name: "Concrete")
    card.add_label(label, by: @pat)
    card.revise(by: @pat, recurrence_rule: "biweekly", description: "<p>Check the forms</p>", assignee_ids: [ @pat.id ], priority: "high")
    card.add_step(by: @pat, title: "Order mix").complete!(by: @pat)
    due = card.due_on

    assert_difference -> { Card.count }, 1 do
      card.move_to(columns(:alpha_done), position: 0, by: @pat)
    end
    following = Card.order(:id).last
    assert_equal columns(:alpha_todo), following.column
    assert_equal "Pour the footing", following.title
    assert_equal due + 2.weeks, following.due_on
    assert_equal "biweekly", following.recurrence_rule
    assert_equal "high", following.priority
    assert_equal [ label ], following.labels.to_a
    assert_equal [ @pat ], following.assignees.to_a
    assert_equal [ "Order mix" ], following.steps.map(&:title)
    assert following.steps.none?(&:completed?)
    assert_includes following.description.to_plain_text, "Check the forms"
    assert_equal "none", card.reload.recurrence_rule
  end

  test "moving a repeating card between other columns starts nothing" do
    card = cards(:frame_walls)
    card.revise(by: @pat, recurrence_rule: "weekly")
    assert_no_difference -> { Card.count } do
      card.move_to(columns(:alpha_doing), position: 0, by: @pat)
    end
  end

  test "a column named Done is finishing even when it is not last, and a custom finishing column overrides it" do
    board = boards(:alpha_board)
    billed = board.add_column(by: @pat, name: "Billed")
    assert columns(:alpha_done).reload.finishing?
    assert columns(:alpha_done).terminal?
    assert_not columns(:alpha_doing).finishing?
    assert_not billed.finishing?

    assert board.revise(by: @pat, finishing_column_id: billed.id)
    assert billed.reload.finishing?
    assert_not columns(:alpha_done).reload.finishing?

    assert board.revise(by: @pat, finishing_column_id: nil)
    assert columns(:alpha_done).reload.finishing?
  end

  test "labels read as words" do
    todo = todos(:nails)
    todo.recurrence_rule = "biweekly"
    assert_equal "Repeats every 2 weeks", todo.recurrence_label
    todo.recurrence_rule = "none"
    assert_nil todo.recurrence_label
  end
end
