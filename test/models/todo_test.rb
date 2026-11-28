require "test_helper"
require "turbo/broadcastable/test_helper"

class TodoTest < ActiveSupport::TestCase
  include Turbo::Broadcastable::TestHelper

  setup do
    @pat = members(:person)
    @quinn = members(:other)
  end

  def open_titles(list)
    list.reload.open_todos.map(&:title)
  end

  test "complete and reopen, keeping who completed it" do
    todo = todos(:nails)
    todo.complete!(by: @pat)
    assert todo.completed?
    assert_equal @pat, todo.completed_by
    assert_includes todo_lists(:punch).reload.completed_todos, todo

    todo.reopen!(by: @pat)
    assert_not todo.reload.completed?
    assert_nil todo.completed_by
    assert_equal "Buy nails", open_titles(todo_lists(:punch)).last
    assert_raises(NotAllowed) { todo.complete!(by: @quinn) }
  end

  test "open to-dos keep positions 0..n-1; a completed one gives up its place" do
    todos(:nails).complete!(by: @pat)
    assert_nil todos(:nails).reload.position
    assert_equal [ 0, 1 ], todo_lists(:punch).todos.open.ordered.pluck(:position)

    todos(:nails).reopen!(by: @pat)
    assert_equal [ 0, 1, 2 ], todo_lists(:punch).todos.open.ordered.pluck(:position)
    todos(:paint).move(by: @pat, to: todo_lists(:later), position: 0)
    assert_equal [ 0, 1 ], todo_lists(:punch).todos.open.ordered.pluck(:position)
    assert_equal [ 0, 1 ], todo_lists(:later).todos.open.ordered.pluck(:position)
  end

  test "move reorders within a list" do
    todos(:trim).move(by: @pat, position: 0)
    assert_equal [ "Fit the trim", "Buy nails", "Paint the door" ], open_titles(todo_lists(:punch))

    todos(:trim).move(by: @pat, position: 5)
    assert_equal [ "Buy nails", "Paint the door", "Fit the trim" ], open_titles(todo_lists(:punch))
  end

  test "move to another list in the project, at a place or at the bottom" do
    todos(:paint).move(by: @pat, to: todo_lists(:later), position: 0)
    assert_equal [ "Paint the door", "Plan the deck" ], open_titles(todo_lists(:later))
    assert_equal [ "Buy nails", "Fit the trim" ], open_titles(todo_lists(:punch))

    todos(:nails).move(by: @pat, to: todo_lists(:later))
    assert_equal [ "Paint the door", "Plan the deck", "Buy nails" ], open_titles(todo_lists(:later))
  end

  test "a to-do cannot move to another project, an archived list, or by someone off the project" do
    assert_raises(NotAllowed) { todos(:nails).move(by: @pat, to: todo_lists(:secret)) }
    assert_raises(NotAllowed) { todos(:nails).move(by: @pat, to: todo_lists(:shelved)) }
    assert_raises(NotAllowed) { todos(:nails).move(by: @quinn, position: 2) }
    assert_equal todo_lists(:punch), todos(:nails).reload.todo_list
  end

  test "revise changes the details, and only project members can be assigned" do
    todo = todos(:nails)
    assert todo.revise(by: @pat, title: "Buy 3in nails", due_on: "2026-12-01", notes: "<p>Galvanised</p>",
      assignee_ids: [ @pat.id ])
    todo.reload
    assert_equal "Buy 3in nails", todo.title
    assert_equal [ @pat ], todo.assignees

    assert_not todo.revise(by: @pat, assignee_ids: [ @quinn.id ])
    assert todo.errors.key?(:assignees)
    assert_not todo.revise(by: @pat, assignee_ids: [ members(:removed).id ])
    assert_equal [ @pat ], todo.reload.assignees

    assert todo.revise(by: @pat, assignee_ids: [ "" ])
    assert_empty todo.reload.assignees
    assert_raises(NotAllowed) { todo.revise(by: @quinn, title: "Taken") }
  end

  test "overdue when open and past its due date" do
    todo = todos(:nails)
    todo.due_on = Date.yesterday
    assert todo.overdue?
    todo.completed_at = Time.current
    assert_not todo.overdue?
  end

  test "in_project finds only that project's to-dos" do
    assert_includes Todo.in_project(projects(:alpha)), todos(:nails)
    assert_not_includes Todo.in_project(projects(:alpha)), todos(:hidden)
  end

  test "a change is broadcast as a refresh to the project's lists" do
    stream = TodoList.stream(projects(:alpha))
    refreshes = capture_turbo_stream_broadcasts(stream) { todos(:nails).complete!(by: @pat) }
    assert_equal [ "refresh" ], refreshes.map { |stream_tag| stream_tag["action"] }
    assert_turbo_stream_broadcasts(stream, count: 1) { todo_lists(:punch).rename(by: @pat, name: "Snags") }
  end
end
