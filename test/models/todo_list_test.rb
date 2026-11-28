require "test_helper"

class TodoListTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @quinn = members(:other)
    @alpha = projects(:alpha)
  end

  test "start puts a new list last, only for someone who may change the project" do
    list = TodoList.start(project: @alpha, by: @pat, name: "  Inspection   prep ")
    assert list.persisted?
    assert_equal "Inspection prep", list.name
    assert_equal 2, list.position
    assert_equal @pat, list.created_by

    assert TodoList.start(project: @alpha, by: @pat, name: "").errors.key?(:name)
    assert_raises(NotAllowed) { TodoList.start(project: @alpha, by: @quinn, name: "Taken") }
    assert_raises(NotAllowed) { TodoList.start(project: projects(:archived), by: @pat, name: "Late") }
  end

  test "rename" do
    assert todo_lists(:punch).rename(by: @pat, name: "Snag list")
    assert_equal "Snag list", todo_lists(:punch).reload.name
    assert_not todo_lists(:punch).rename(by: @pat, name: " ")
    assert_raises(NotAllowed) { todo_lists(:punch).rename(by: @quinn, name: "Taken") }
  end

  test "move_to reorders the project's active lists" do
    third = TodoList.start(project: @alpha, by: @pat, name: "Third")
    third.move_to(0, by: @pat)
    assert_equal [ "Third", "Punch list", "Later" ], TodoList.where(project: @alpha).active.ordered.map(&:name)

    third.move_to(99, by: @pat)
    assert_equal [ "Punch list", "Later", "Third" ], TodoList.where(project: @alpha).active.ordered.map(&:name)
    assert_raises(NotAllowed) { third.move_to(0, by: @quinn) }
  end

  test "an archived list is read-only until restored" do
    list = todo_lists(:punch)
    list.archive!(by: @pat)
    assert list.archived?
    assert_nil list.position
    assert_equal [ [ "Later", 0 ] ], TodoList.active.where(project: @alpha).ordered.pluck(:name, :position)
    assert_not_includes TodoList.active, list

    assert_raises(NotAllowed) { list.rename(by: @pat, name: "No") }
    assert_raises(NotAllowed) { list.add_todo(by: @pat, title: "No") }
    assert_raises(NotAllowed) { todos(:nails).complete!(by: @pat) }
    assert_raises(NotAllowed) { list.archive!(by: @pat) }

    list.restore!(by: @pat)
    assert_not list.reload.archived?
    assert list.rename(by: @pat, name: "Back again")
  end

  test "everything is read-only in an archived project" do
    list = todo_lists(:old)
    assert_raises(NotAllowed) { list.rename(by: @pat, name: "No") }
    assert_raises(NotAllowed) { list.add_todo(by: @pat, title: "No") }
    assert_raises(NotAllowed) { list.archive!(by: @pat) }
    assert_raises(NotAllowed) { todos(:stale).complete!(by: @pat) }
    assert_not list.changeable?(Access.new(@pat))
  end

  test "progress counts completed to-dos" do
    progress = todo_lists(:punch).progress
    assert_equal 1, progress.done
    assert_equal 4, progress.total
    assert_equal 25, progress.percent
    assert_equal "1 of 4 done", progress.to_s
    assert_equal 0, TodoList.start(project: @alpha, by: @pat, name: "Empty").progress.percent
  end

  test "open to-dos are in order and completed ones apart" do
    list = todo_lists(:punch)
    assert_equal %w[ nails paint trim ].map { |name| todos(name) }, list.open_todos
    assert_equal [ todos(:sweep) ], list.completed_todos
  end

  test "add_todo appends with notes, a due date and assignees" do
    todo = todo_lists(:punch).add_todo(by: @pat, title: "Caulk", notes: "<p>Clear <b>silicone</b></p>",
      due_on: "2026-12-05", assignee_ids: [ @pat.id.to_s, "" ])
    assert todo.persisted?
    assert_equal 3, todo.position
    assert_equal Date.new(2026, 12, 5), todo.due_on
    assert_equal [ @pat ], todo.assignees
    assert_includes todo.notes.to_s, "<b>silicone</b>"
    assert todo_lists(:punch).add_todo(by: @pat, title: "").errors.key?(:title)
  end
end
