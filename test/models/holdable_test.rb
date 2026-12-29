require "test_helper"

class HoldableTest < ActiveSupport::TestCase
  setup { @pat = members(:person) }

  test "a card goes on hold with a reason and comes off it without one" do
    card = cards(:frame_walls)
    assert card.revise(by: @pat, on_hold: "1", on_hold_reason: "  Waiting on   the inspector ")
    assert card.reload.on_hold?
    assert_equal "Waiting on the inspector", card.on_hold_reason
    assert_equal "On hold: Waiting on the inspector", card.on_hold_label

    assert card.revise(by: @pat, on_hold: "0")
    assert_not card.reload.on_hold?
    assert_nil card.on_hold_reason
  end

  test "a to-do goes on hold" do
    todo = todos(:nails)
    assert todo.revise(by: @pat, on_hold: true, on_hold_reason: "Store closed")
    assert todo.reload.on_hold?
    assert_equal "On hold: Store closed", todo.on_hold_label
  end

  test "the reason is one short line" do
    todo = todos(:nails)
    assert_not todo.revise(by: @pat, on_hold: true, on_hold_reason: "x" * (Holdable::REASON_MAX + 1))
  end

  test "someone who cannot change it cannot hold it" do
    assert_raises(NotAllowed) { cards(:frame_walls).revise(by: members(:other), on_hold: true) }
    assert_raises(NotAllowed) { todos(:nails).revise(by: members(:other), on_hold: true) }
  end
end
