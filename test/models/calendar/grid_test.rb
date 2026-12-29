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
    assert_equal 0, Calendar::Grid.new(@quinn, start_date: @window_start, project: @alpha).total_items_count
  end

  test "an event saved before its dates were checked costs only the days in view" do
    event = CalendarEvent.schedule(project: @alpha, by: @pat, title: "Old typo",
      starts_at: Time.zone.local(2026, 12, 1, 9, 0), ends_at: Time.zone.local(2026, 12, 1, 10, 0))
    event.update_columns(ends_at: Time.zone.local(9999, 12, 1, 10, 0))

    allocated = GC.stat(:total_allocated_objects)
    Calendar::Grid.new(@pat, start_date: @window_start, filter: :events).items_by_date
    assert_operator GC.stat(:total_allocated_objects) - allocated, :<, 1_000_000
  end

  # The days, as "Dec 10", that a record is on for a viewer in a zone.
  def days_of(record, zone, **options)
    grid = Calendar::Grid.new(@pat, start_date: @window_start, zone: ActiveSupport::TimeZone[zone], **options)
    assert_equal grid.agenda_days, grid.days.select { |day| grid.items_on(day).any? }
    grid.agenda_days.select { |day| grid.items_on(day).map(&:record).include?(record) }.map { |day| day.strftime("%b %-d") }
  end

  test "a timed event is on its day in the viewer's zone, in every filter, up to a day away" do
    event = CalendarEvent.schedule(project: @alpha, by: @pat, title: "Late call", attendee_ids: [ @pat.id ],
      starts_at: Time.utc(2026, 12, 10, 10, 30), ends_at: Time.utc(2026, 12, 10, 11, 30))
    [ :all, :mine, :events ].each do |filter|
      assert_equal [ "Dec 10" ], days_of(event, "UTC", filter: filter)
      assert_equal [ "Dec 11" ], days_of(event, "Pacific/Kiritimati", filter: filter)
      assert_equal [ "Dec 9", "Dec 10" ], days_of(event, "Pacific/Pago_Pago", filter: filter), "it runs over midnight there"
    end
  end

  test "an event just outside the days shown in Cairn's zone is found when it is inside them for the viewer" do
    before = CalendarEvent.schedule(project: @alpha, by: @pat, title: "Before",
      starts_at: Time.utc(2026, 12, 5, 20), ends_at: Time.utc(2026, 12, 5, 21))
    after = CalendarEvent.schedule(project: @alpha, by: @pat, title: "After",
      starts_at: Time.utc(2027, 1, 17, 2), ends_at: Time.utc(2027, 1, 17, 3))
    assert_equal [ [], [] ], [ days_of(before, "UTC"), days_of(after, "UTC") ]
    assert_equal [ "Dec 6" ], days_of(before, "Asia/Tokyo")
    assert_equal [ "Jan 16" ], days_of(after, "America/New_York")
  end

  test "a repeating event keeps its own days in Cairn's zone and shifts whole for the viewer, its last one too" do
    event = CalendarEvent.schedule(project: @alpha, by: @pat, title: "Weekly", recurrence_rule: "weekly", recurrence_until: Date.new(2026, 12, 17),
      starts_at: Time.utc(2026, 12, 3, 20), ends_at: Time.utc(2026, 12, 3, 21))
    assert_equal [ "Dec 10", "Dec 17" ], days_of(event, "UTC")
    assert_equal [ "Dec 11", "Dec 18" ], days_of(event, "Asia/Tokyo")
  end

  test "all-day events and due dates stay on their dates in every zone" do
    event = CalendarEvent.schedule(project: @alpha, by: @pat, title: "Site closed", all_day: true,
      starts_at: Time.zone.local(2026, 12, 10), ends_at: Time.zone.local(2026, 12, 11))
    card = Card.create!(board: boards(:alpha_board), column: columns(:alpha_todo), created_by: @pat, title: "Ship", due_on: Date.new(2026, 12, 10), position: 97)
    %w[ UTC Pacific/Kiritimati Pacific/Pago_Pago ].each do |zone|
      assert_equal [ "Dec 10", "Dec 11" ], days_of(event, zone)
      assert_equal [ "Dec 10" ], days_of(card, zone)
    end
  end

  test "an event ending at midnight is not on the day after" do
    event = CalendarEvent.schedule(project: @alpha, by: @pat, title: "Until midnight",
      starts_at: Time.utc(2026, 12, 10, 13), ends_at: Time.utc(2026, 12, 10, 15))
    assert_equal [ "Dec 10" ], days_of(event, "Asia/Tokyo")
  end

  test "today is the viewer's" do
    travel_to Time.utc(2026, 12, 12, 20) do
      assert_equal Date.new(2026, 12, 12), Calendar::Grid.new(@pat).today
      tokyo = Calendar::Grid.new(@pat, zone: ActiveSupport::TimeZone["Asia/Tokyo"])
      assert_equal Date.new(2026, 12, 13), tokyo.today
      assert_equal Date.new(2026, 12, 13), tokyo.start_date, "Sunday there already"
    end
  end
end
