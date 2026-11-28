require "test_helper"

# My assignments: cards, steps and to-dos given to a member across projects.
# From the fixtures, Pat has the card Pour the footing (in Doing), the step
# Cut the studs and the to-do Paint the door, all on Alpha.
class AssignmentsTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @sam = members(:teammate)
  end

  def records_for(member)
    Assignments.new(member).items.map(&:record)
  end

  test "cards, steps and to-dos assigned to you are all listed, grouped by project" do
    assert_equal [ cards(:pour_footing), steps(:studs), todos(:paint) ].to_set, records_for(@pat).to_set
    groups = Assignments.new(@pat).groups
    assert_equal [ projects(:alpha) ], groups.map(&:project)
    assert_empty records_for(@sam)
  end

  test "completing a step or a to-do takes it off" do
    steps(:studs).complete!(by: @pat)
    todos(:paint).complete!(by: @sam)
    assert_equal [ cards(:pour_footing) ], records_for(@pat)
  end

  test "unassigning a card, step or to-do takes it off" do
    assert cards(:pour_footing).revise(by: @sam, assignee_ids: [ @sam.id ])
    assert steps(:studs).revise(by: @sam, assignee_id: nil)
    assert todos(:paint).revise(by: @sam, assignee_ids: [])
    assert_empty records_for(@pat)
    assert_equal [ cards(:pour_footing) ], records_for(@sam)
  end

  test "a card moved to its board's last column, or archived, is finished" do
    card = cards(:pour_footing)
    card.move_to(columns(:alpha_done), position: 0, by: @pat)
    assert_not_includes records_for(@pat), card
    card.move_to(columns(:alpha_doing), position: 0, by: @pat)
    assert_includes records_for(@pat), card
    card.archive!(by: @pat)
    assert_not_includes records_for(@pat), card
  end

  test "a step on an archived card, or a to-do on an archived list, is not listed" do
    cards(:frame_walls).archive!(by: @pat)
    todo_lists(:punch).archive!(by: @pat)
    assert_equal [ cards(:pour_footing) ], records_for(@pat)
  end

  test "nothing from a project you are not on, or one that is archived" do
    beta_card = cards(:beta_card)
    CardAssignment.create!(card: beta_card, member: @pat) # left over from when Pat was on Beta
    Todo::Assignment.create!(todo: todos(:stale), member: @pat)
    assert_not_includes records_for(@pat), beta_card
    assert_not_includes records_for(@pat), todos(:stale)
  end

  test "overdue work comes first, then by due date, then undated" do
    todos(:paint).update!(due_on: 2.days.ago.to_date)
    steps(:studs).update!(due_on: 10.days.from_now.to_date)
    items = Assignments.new(@pat).groups.sole.items
    assert_equal [ todos(:paint), cards(:pour_footing), steps(:studs) ], items.map(&:record)
    assert items.first.overdue?
    assert_equal 1, Assignments.new(@pat).groups.first.overdue_count
  end
end
