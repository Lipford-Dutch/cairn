require "test_helper"

class ColumnTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @board = boards(:alpha_board)
  end

  def names
    @board.columns.reload.pluck(:name)
  end

  test "rename" do
    assert columns(:alpha_doing).rename(by: @pat, name: "In progress")
    assert_equal [ "To do", "In progress", "Done" ], names
    assert_not columns(:alpha_doing).rename(by: @pat, name: "")
    assert_raises(NotAllowed) { columns(:beta_todo).rename(by: @pat, name: "Mine") }
  end

  test "move a column" do
    columns(:alpha_done).move_to(0, by: @pat)
    assert_equal [ "Done", "To do", "Doing" ], names
    columns(:alpha_done).move_to(9, by: @pat)
    assert_equal [ "To do", "Doing", "Done" ], names
    assert_equal [ 0, 1, 2 ], @board.columns.pluck(:position)
  end

  test "an empty column is removed and the rest close up" do
    column = @board.add_column(by: @pat, name: "Spare")
    columns(:alpha_doing).remove(by: @pat, cards_to: columns(:alpha_done))
    column.remove(by: @pat)
    assert_equal [ "To do", "Done" ], names
    assert_equal [ 0, 1 ], @board.columns.pluck(:position)
  end

  test "a column with cards asks where they go" do
    assert_raises(ArgumentError) { columns(:alpha_todo).remove(by: @pat) }
    assert_raises(ArgumentError) { columns(:alpha_todo).remove(by: @pat, cards_to: columns(:alpha_todo)) }
    assert_raises(ArgumentError) { columns(:alpha_todo).remove(by: members(:owner), cards_to: columns(:beta_todo)) }
    assert Column.exists?(columns(:alpha_todo).id)
  end

  test "removing a column moves its cards, in order, to the bottom of another" do
    columns(:alpha_todo).remove(by: @pat, cards_to: columns(:alpha_doing))
    doing = Card.active.where(column: columns(:alpha_doing)).ordered
    assert_equal [ "Pour the footing", "Frame the walls", "Hang the doors" ], doing.pluck(:title)
    assert_equal [ 0, 1, 2 ], doing.pluck(:position)
  end

  test "an archived card goes with the others" do
    columns(:alpha_done).remove(by: @pat, cards_to: columns(:alpha_todo))
    assert_equal columns(:alpha_todo), cards(:old_permit).reload.column
    assert cards(:old_permit).archived?
  end
end
