require "test_helper"

class Calendar::GridTest < ActiveSupport::TestCase
  setup do
    @alpha = projects(:alpha)
    @beta = projects(:beta)
    @pat = members(:person)
    @quinn = members(:other)
    @window_start = Date.new(2026, 12, 6) # Sunday
  end

  test "builds a 6-week 42-day grid aligned to Sunday" do
    grid = Calendar::Grid.new(@pat, start_date: Date.new(2026, 12, 9), weeks: 6)
    assert_equal Date.new(2026, 12, 6), grid.start_date
    assert_equal 42, grid.days.size
    assert_equal 6, grid.weeks_rows.size
    assert_equal Date.new(2027, 1, 16), grid.end_date
  end

  test "projects events, active cards, open steps, and open todos with parent context" do
    event = CalendarEvent.schedule(
      project: @alpha, by: @pat, title: "Design sync",
      starts_at: Time.zone.local(2026, 12, 10, 10, 0),
      ends_at: Time.zone.local(2026, 12, 10, 11, 0),
      recurrence_rule: "weekly",
      recurrence_until: Date.new(2026, 12, 24)
    )

    board = boards(:alpha_board)
    column = board.columns.first
    card = Card.create!(board: board, column: column, created_by: @pat, title: "Ship calendar", due_on: Date.new(2026, 12, 11), position: 99)
    archived_card = Card.create!(board: board, column: column, created_by: @pat, title: "Old card", due_on: Date.new(2026, 12, 11), archived_at: Time.current)
    step = card.add_step(by: @pat, title: "Write ICS generator", due_on: Date.new(2026, 12, 12))
    done_step = card.add_step(by: @pat, title: "Done step", due_on: Date.new(2026, 12, 12))
    done_step.complete!(by: @pat)

    list = TodoList.start(project: @alpha, by: @pat, name: "Launch list")
    todo = list.add_todo(by: @pat, title: "Deploy v0.3", due_on: Date.new(2026, 12, 13))
    done_todo = list.add_todo(by: @pat, title: "Already done", due_on: Date.new(2026, 12, 13))
    done_todo.complete!(by: @pat)

    archived_list = TodoList.start(project: @alpha, by: @pat, name: "Archived list")
    archived_list.add_todo(by: @pat, title: "Hidden todo", due_on: Date.new(2026, 12, 13))
    archived_list.archive!(by: @pat)

    # Off-project event in beta (Pat is not on beta)
    CalendarEvent.schedule(
      project: @beta, by: @quinn, title: "Secret beta meeting",
      starts_at: Time.zone.local(2026, 12, 10, 14, 0),
      ends_at: Time.zone.local(2026, 12, 10, 15, 0)
    )

    grid = Calendar::Grid.new(@pat, start_date: @window_start, weeks: 6)

    # Weekly event appears on Dec 10, Dec 17, Dec 24; beta secret does not
    [ Date.new(2026, 12, 10), Date.new(2026, 12, 17), Date.new(2026, 12, 24) ].each do |day|
      assert_includes grid.items_on(day).map(&:record), event
    end
    assert_not_includes grid.items_on(Date.new(2026, 12, 10)).map(&:title), "Secret beta meeting"

    # Card projected with column context; archived card excluded
    dec11 = grid.items_on(Date.new(2026, 12, 11))
    card_item = dec11.find { |i| i.record == card }
    assert card_item
    assert_equal column.name, card_item.context
    assert_not_includes dec11.map(&:record), archived_card

    # Open step projected with card + column context; completed step excluded
    dec12 = grid.items_on(Date.new(2026, 12, 12))
    step_item = dec12.find { |i| i.record == step }
    assert step_item
    assert_includes step_item.context, card.title
    assert_includes step_item.context, column.name
    assert_not_includes dec12.map(&:record), done_step

    # Open todo projected with list context; completed and archived-list todos excluded
    dec13 = grid.items_on(Date.new(2026, 12, 13))
    todo_item = dec13.find { |i| i.record == todo }
    assert todo_item
    assert_equal "Launch list", todo_item.context
    assert_not_includes dec13.map(&:record), done_todo
    assert_not_includes dec13.map(&:title), "Hidden todo"
  end

  test "respects filter parameter and project scoping" do
    CalendarEvent.schedule(
      project: @alpha, by: @pat, title: "Alpha event",
      starts_at: Time.zone.local(2026, 12, 10, 9, 0),
      ends_at: Time.zone.local(2026, 12, 10, 10, 0)
    )
    board = boards(:alpha_board)
    Card.create!(board: board, column: board.columns.first, created_by: @pat, title: "Alpha card", due_on: Date.new(2026, 12, 10), position: 98)
    list = TodoList.start(project: @alpha, by: @pat, name: "Alpha list")
    list.add_todo(by: @pat, title: "Alpha todo", due_on: Date.new(2026, 12, 10))

    day = Date.new(2026, 12, 10)
    assert_equal [ :event ], Calendar::Grid.new(@pat, start_date: @window_start, filter: :events).items_on(day).map(&:kind)
    assert_equal [ :card ], Calendar::Grid.new(@pat, start_date: @window_start, filter: :cards).items_on(day).map(&:kind)
    assert_equal [ :todo ], Calendar::Grid.new(@pat, start_date: @window_start, filter: :todos).items_on(day).map(&:kind)

    # Non-member asking for a specific project gets empty grid
    assert Calendar::Grid.new(@quinn, start_date: @window_start, project: @alpha).empty?
  end

  test "an event saved before its dates were checked costs only the days in view" do
    event = CalendarEvent.schedule(project: @alpha, by: @pat, title: "Old typo",
      starts_at: Time.zone.local(2026, 12, 1, 9, 0), ends_at: Time.zone.local(2026, 12, 1, 10, 0))
    event.update_columns(ends_at: Time.zone.local(9999, 12, 1, 10, 0))

    allocated = GC.stat(:total_allocated_objects)
    Calendar::Grid.new(@pat, start_date: @window_start, filter: :events).items_by_date
    assert_operator GC.stat(:total_allocated_objects) - allocated, :<, 1_000_000
  end
end
