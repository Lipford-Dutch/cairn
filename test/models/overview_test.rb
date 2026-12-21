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

  test "overdue and on hold filters count waiting and overflow cards, excluding the finishing column" do
    # Card in To do (waiting) is overdue and on hold.
    assert cards(:frame_walls).revise(by: @pat, due_on: 3.days.ago.to_date, on_hold: true, on_hold_reason: "Waiting on lumber")
    # Card in Done (finishing) is overdue — must NOT count.
    done_card = columns(:alpha_done).add_card(by: @pat, title: "Already finished")
    assert done_card.revise(by: @pat, due_on: 10.days.ago.to_date, on_hold: true)

    overdue_rows = Overview.new(@pat).rows(filter: "overdue")
    assert_equal [ projects(:alpha) ], overdue_rows.map(&:project)
    assert_equal 1, overdue_rows.sole.overdue_cards
    assert_equal [ cards(:frame_walls) ], overdue_rows.sole.overdue_items.map(&:record)

    held_rows = Overview.new(@pat).rows(filter: "on_hold")
    assert_equal [ projects(:alpha) ], held_rows.map(&:project)
    assert_equal 1, held_rows.sole.held_cards
  end

  test "a project with nothing in progress shows its top waiting card" do
    cards(:pour_footing).move_to(columns(:alpha_done), position: 0, by: @pat)
    line = row(@pat, projects(:alpha)).boards.sole
    assert_empty line.cards
    assert_equal cards(:frame_walls), line.waiting_card.card
  end

  test "a board with a column after Done treats Done as finished, and a custom finishing column overrides it" do
    board = boards(:alpha_board)
    shipped = board.add_column(by: @pat, name: "Shipped")
    cards(:pour_footing).move_to(columns(:alpha_done), position: 0, by: @pat)

    line = row(@pat, projects(:alpha)).boards.sole
    stages = line.columns.to_h { |c| [ c.column.name, c.stage ] }
    assert_equal :finished, stages["Done"]
    assert_equal :in_progress, stages["Shipped"]
    assert_empty line.cards

    assert board.revise(by: @pat, finishing_column_id: shipped.id)
    line = row(@pat, projects(:alpha)).boards.sole
    stages = line.columns.to_h { |c| [ c.column.name, c.stage ] }
    assert_equal :in_progress, stages["Done"]
    assert_equal :finished, stages["Shipped"]
    assert_equal [ cards(:pour_footing) ], line.cards.map(&:card)
  end

  test "archived boards and projects with tools turned off stay out of What is next" do
    boards(:alpha_board).archive!(by: @pat)
    assert_empty row(@pat, projects(:alpha)).boards

    boards(:alpha_board).restore!(by: @pat)
    assert projects(:alpha).revise(by: @pat, enabled_tools: %w[ messages ])
    alpha = row(@pat, projects(:alpha))
    assert_empty alpha.boards
    assert_equal 0, alpha.open_todos
  end
end
