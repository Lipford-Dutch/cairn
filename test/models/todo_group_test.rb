require "test_helper"

class TodoGroupTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @punch = todo_lists(:punch)
  end

  test "groups start at the end of the list's groups" do
    kitchen = TodoGroup.start(todo_list: @punch, by: @pat, name: "  Kitchen ")
    upstairs = TodoGroup.start(todo_list: @punch, by: @pat, name: "Upstairs")
    assert_equal "Kitchen", kitchen.name
    assert_equal [ kitchen, upstairs ], @punch.todo_groups.reload
    assert_equal [ 0, 1 ], [ kitchen.position, upstairs.position ]
  end

  test "a group needs a name" do
    assert_not TodoGroup.start(todo_list: @punch, by: @pat, name: " ").persisted?
  end

  test "only someone who can change the list adds, renames or deletes a group" do
    assert_raises(NotAllowed) { TodoGroup.start(todo_list: @punch, by: members(:other), name: "Nope") }
    assert_raises(NotAllowed) { TodoGroup.start(todo_list: todo_lists(:shelved), by: @pat, name: "Archived list") }
    group = TodoGroup.start(todo_list: @punch, by: @pat, name: "Kitchen")
    assert_raises(NotAllowed) { group.rename(by: members(:other), name: "Taken") }
    assert_raises(NotAllowed) { group.remove(by: members(:other)) }
  end

  test "a to-do's group must be on its own list" do
    group = TodoGroup.start(todo_list: todo_lists(:later), by: @pat, name: "Elsewhere")
    todo = todos(:nails)
    todo.todo_group = group
    assert_not todo.valid?
    assert_includes todo.errors[:todo_group], "must be in the same list"
  end

  test "adding a to-do to a group, and the list shows ungrouped first then each group" do
    group = TodoGroup.start(todo_list: @punch, by: @pat, name: "Kitchen")
    todo = @punch.add_todo(by: @pat, title: "Tile the backsplash", todo_group_id: group.id)
    assert todo.persisted?
    ungrouped, groups = @punch.reload.open_todos_by_group
    assert_equal %w[ nails paint trim ].map { |name| todos(name) }, ungrouped
    assert_equal [ [ group, [ todo ] ] ], groups
  end

  test "deleting a group moves its to-dos to the end of the ungrouped ones" do
    group = TodoGroup.start(todo_list: @punch, by: @pat, name: "Kitchen")
    todos(:nails).revise(by: @pat, todo_group_id: group.id)
    tile = @punch.add_todo(by: @pat, title: "Tile", todo_group_id: group.id)
    group.remove(by: @pat)

    assert_not TodoGroup.exists?(group.id)
    order = Todo.open.where(todo_list: @punch).ordered.to_a
    assert_equal [ todos(:paint), todos(:trim), todos(:nails), tile ], order
    assert order.all? { |todo| todo.todo_group_id.nil? }
    assert_equal (0...order.size).to_a, order.map(&:position)
  end

  test "moving a to-do into a group puts it at that place among the group's to-dos" do
    group = TodoGroup.start(todo_list: @punch, by: @pat, name: "Kitchen")
    first = @punch.add_todo(by: @pat, title: "First", todo_group_id: group.id)
    second = @punch.add_todo(by: @pat, title: "Second", todo_group_id: group.id)

    todos(:nails).move(by: @pat, position: 1, group: group)
    assert_equal [ first, todos(:nails), second ], group.todos.reload.select { |todo| !todo.completed? }

    todos(:nails).move(by: @pat, position: 0, group: nil)
    assert_nil todos(:nails).reload.todo_group_id
    assert_equal todos(:nails), Todo.open.where(todo_list: @punch, todo_group_id: nil).ordered.first
  end

  test "a group on another list cannot be moved into" do
    group = TodoGroup.start(todo_list: todo_lists(:later), by: @pat, name: "Elsewhere")
    assert_raises(NotAllowed) { todos(:nails).move(by: @pat, group: group) }
  end

  test "reordering groups" do
    a = TodoGroup.start(todo_list: @punch, by: @pat, name: "A")
    b = TodoGroup.start(todo_list: @punch, by: @pat, name: "B")
    b.move_to(0, by: @pat)
    assert_equal [ b, a ], @punch.todo_groups.reload
  end
end
