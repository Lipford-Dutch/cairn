require "test_helper"

# What is next: Alpha's board has To do (2 cards), Doing (Pour the footing)
# and Done (none active); Frame the walls has three steps, the first ticked.
class OverviewTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
  end

  def row(member, project)
    Overview.new(member).rows.find { |row| row.project == project }
  end

  test "each board shows its columns with their card counts and the cards in progress" do
    line = row(@pat, projects(:alpha)).boards.sole
    assert_equal [ [ "To do", 2, :waiting ], [ "Doing", 1, :in_progress ], [ "Done", 0, :finished ] ],
      line.columns.map { |count| [ count.column.name, count.count, count.stage ] }
    assert_equal [ cards(:pour_footing) ], line.cards.map(&:card)
    assert_nil line.cards.first.next_step
  end

  test "an in-progress card shows its next unticked step and its progress" do
    cards(:frame_walls).move_to(columns(:alpha_doing), position: 0, by: @pat)
    card = row(@pat, projects(:alpha)).boards.sole.cards.first
    assert_equal [ cards(:frame_walls), steps(:studs), 1, 3 ], [ card.card, card.next_step, card.done, card.total ]
  end

  test "open and overdue to-dos are counted per project" do
    todos(:nails).update!(due_on: 1.day.ago.to_date)
    alpha = row(@pat, projects(:alpha))
    assert_equal [ 4, 1 ], [ alpha.open_todos, alpha.overdue_todos ] # shelved list left out
  end

  test "only active projects you are on, pinned first" do
    projects(:alpha).pin!(by: members(:owner))
    rows = Overview.new(members(:owner)).rows
    assert_equal projects(:alpha), rows.first.project
    assert_not_includes rows.map(&:project), projects(:archived)
    assert_equal [ projects(:alpha) ], Overview.new(@pat).rows.map(&:project)
  end

  test "a board shows a handful of cards in progress and counts the rest" do
    7.times { |i| columns(:alpha_doing).add_card(by: @pat, title: "Busy #{i}") }
    line = row(@pat, projects(:alpha)).boards.sole
    assert_equal [ Overview::CARDS_SHOWN, 8 - Overview::CARDS_SHOWN ], [ line.cards.size, line.more ]
  end
end
