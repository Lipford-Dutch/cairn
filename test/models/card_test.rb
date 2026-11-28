require "test_helper"

class CardTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @todo = columns(:alpha_todo)
    @doing = columns(:alpha_doing)
  end

  def titles(column)
    Card.active.where(column: column).ordered.pluck(:title)
  end

  def positions(column)
    Card.active.where(column: column).ordered.pluck(:position)
  end

  test "a new card goes to the bottom of its column" do
    card = @todo.add_card(by: @pat, title: " Order  lumber ")
    assert_equal "Order lumber", card.title
    assert_equal [ "Frame the walls", "Hang the doors", "Order lumber" ], titles(@todo)
    assert_not @todo.add_card(by: @pat, title: "").persisted?
  end

  test "reorder within a column" do
    cards(:hang_doors).move_to(@todo, position: 0, by: @pat)
    assert_equal [ "Hang the doors", "Frame the walls" ], titles(@todo)
    assert_equal [ 0, 1 ], positions(@todo)
  end

  test "move to another column closes the gap behind it" do
    cards(:frame_walls).move_to(@doing, position: 1, by: @pat)
    assert_equal [ "Hang the doors" ], titles(@todo)
    assert_equal [ "Pour the footing", "Frame the walls" ], titles(@doing)
    assert_equal [ 0 ], positions(@todo)
    assert_equal [ 0, 1 ], positions(@doing)
  end

  test "a place past the end means the bottom, and below zero the top" do
    cards(:frame_walls).move_to(@doing, position: 99, by: @pat)
    assert_equal [ "Pour the footing", "Frame the walls" ], titles(@doing)
    cards(:hang_doors).move_to(@doing, position: -5, by: @pat)
    assert_equal [ "Hang the doors", "Pour the footing", "Frame the walls" ], titles(@doing)
  end

  test "a card moves only within its board, and an archived card not at all" do
    assert_raises(ArgumentError) { cards(:frame_walls).move_to(columns(:beta_todo), position: 0, by: members(:owner)) }
    assert_raises(ArgumentError) { cards(:old_permit).move_to(@todo, position: 0, by: @pat) }
  end

  test "only someone who may change the project moves or edits a card" do
    assert_raises(NotAllowed) { cards(:frame_walls).move_to(@doing, position: 0, by: members(:other)) }
    assert_raises(NotAllowed) { cards(:archived_card).revise(by: @pat, title: "New") }
    assert_raises(NotAllowed) { columns(:archived_todo).add_card(by: @pat, title: "New") }
    assert_raises(NotAllowed) { cards(:frame_walls).move_to(@doing, position: 0, by: members(:removed)) }
  end

  test "revise sets the title, description, due date and assignees" do
    card = cards(:frame_walls)
    assert card.revise(by: @pat, title: "Frame it", description: "<p>Use <strong>2x6</strong></p>",
      due_on: "2026-12-15", assignee_ids: [ "", @pat.id.to_s ])
    card.reload
    assert_equal "Frame it", card.title
    assert_equal "Use 2x6", card.description.to_plain_text
    assert_equal Date.new(2026, 12, 15), card.due_on
    assert_equal [ @pat ], card.assignees
    assert card.revise(by: @pat, assignee_ids: [ "" ])
    assert_empty card.reload.assignees
  end

  test "only active members of the project can be assigned" do
    card = cards(:frame_walls)
    [ members(:other), members(:removed) ].each do |member|
      assert_not card.revise(by: @pat, assignee_ids: [ member.id ])
      assert card.errors.key?(:assignees)
    end
    assert_empty card.reload.assignees
  end

  test "archive takes a card off the board; restore puts it at the bottom" do
    card = cards(:frame_walls)
    card.archive!(by: @pat)
    assert card.archived?
    assert_nil card.position
    assert_equal [ "Hang the doors" ], titles(@todo)
    assert_equal [ 0 ], positions(@todo)

    card.restore!(by: @pat)
    assert_equal [ "Hang the doors", "Frame the walls" ], titles(@todo)
    assert_equal [ 0, 1 ], positions(@todo)
  end

  test "progress counts ticked steps" do
    assert_equal [ 1, 3 ], cards(:frame_walls).progress
    assert_equal [ 0, 0 ], cards(:hang_doors).progress
  end

  test "two cards can never share a place in a column" do
    assert_raises(ActiveRecord::RecordNotUnique) { cards(:hang_doors).update_column(:position, 0) }
  end
end
