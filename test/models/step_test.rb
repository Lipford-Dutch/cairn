require "test_helper"

class StepTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @card = cards(:frame_walls)
  end

  def titles
    @card.steps.reload.pluck(:title)
  end

  test "add a step at the end, with an assignee and a due date" do
    step = @card.add_step(by: @pat, title: "Sheathe", assignee_id: @pat.id, due_on: "2026-12-01")
    assert step.persisted?
    assert_equal 3, step.position
    assert_equal @pat, step.assignee
    assert_equal Date.new(2026, 12, 1), step.due_on
    assert_not @card.add_step(by: @pat, title: "").persisted?
  end

  test "a step can only be assigned to someone on the project" do
    step = @card.add_step(by: @pat, title: "Sheathe", assignee_id: members(:other).id)
    assert_not step.persisted?
    assert step.errors.key?(:assignee)
    assert_not steps(:studs).revise(by: @pat, assignee_id: members(:other).id)
    assert_equal @pat, steps(:studs).reload.assignee
    assert steps(:studs).revise(by: @pat, assignee_id: "", title: "Cut studs", due_on: "2026-12-02")
    assert_nil steps(:studs).reload.assignee
    assert_equal "Cut studs", steps(:studs).title
  end

  test "tick and untick" do
    steps(:studs).complete!(by: @pat)
    assert steps(:studs).reload.completed?
    assert_equal [ 2, 3 ], @card.reload.progress
    steps(:layout).reopen!(by: @pat)
    assert_equal [ 1, 3 ], @card.reload.progress
  end

  test "reorder and remove keep positions whole" do
    steps(:raise_walls).move_to(0, by: @pat)
    assert_equal [ "Raise the walls", "Lay out the plates", "Cut the studs" ], titles
    steps(:layout).remove(by: @pat)
    assert_equal [ "Raise the walls", "Cut the studs" ], titles
    assert_equal [ 0, 1 ], @card.steps.pluck(:position)
  end

  test "steps follow the access check" do
    assert_raises(NotAllowed) { steps(:beta_step).complete!(by: @pat) }
    assert_raises(NotAllowed) { @card.add_step(by: members(:other), title: "No") }
  end
end
