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

  test "on the same due date a card's priority orders it, urgent first and unset with normal" do
    due = 5.days.from_now.to_date
    card = cards(:pour_footing)
    others = [ [ "Low card", "low" ], [ "Urgent card", "urgent" ], [ "Plain card", nil ], [ "High card", "high" ] ].map do |title, priority|
      columns(:alpha_todo).add_card(by: @pat, title: title).tap do |added|
        assert added.revise(by: @pat, due_on: due, priority: priority, assignee_ids: [ @pat.id ])
      end
    end
    assert card.revise(by: @pat, due_on: due, priority: "normal")

    cards = Assignments.new(@pat).groups.first.items.select { |item| item.kind == :card }
    assert_equal [ "Urgent card", "High card", "Plain card", "Pour the footing", "Low card" ], cards.map(&:title)
    assert_equal "urgent", cards.first.priority
    assert_equal others.size + 1, cards.size
  end

  test "an earlier due date still comes before a higher priority" do
    soon = columns(:alpha_todo).add_card(by: @pat, title: "Soon and low")
    assert soon.revise(by: @pat, due_on: 1.day.from_now.to_date, priority: "low", assignee_ids: [ @pat.id ])
    assert cards(:pour_footing).revise(by: @pat, priority: "urgent")

    titles = Assignments.new(@pat).groups.first.items.map(&:title)
    assert_operator titles.index("Soon and low"), :<, titles.index("Pour the footing")
  end
end
