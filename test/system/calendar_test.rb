require "application_system_test_case"

class CalendarTest < ApplicationSystemTestCase
  setup do
    @project = projects(:alpha)
    @pat = members(:person)
  end

  test "create an event, see due-date projections, switch views and filters, and create an ICS feed" do
    today = Date.current
    board = boards(:alpha_board)
    column = board.columns.first
    Card.create!(board: board, column: column, created_by: @pat, title: "Projected Card", due_on: today, position: 95)

    list = TodoList.start(project: @project, by: @pat, name: "Sprint List")
    list.add_todo(by: @pat, title: "Projected Todo", due_on: today)

    sign_in @pat
    visit project_path(@project)
    within("#project-calendar") { click_on "Calendar" }
    assert_selector "h1", text: "Calendar"

    # Create a new event on today
    click_on "+ New event"
    fill_in "Title", with: "Architecture review"
    fill_in "Location", with: "Main studio"
    click_on "Create event"

    assert_selector "h1", text: "Architecture review"
    assert_text "Main studio"

    # Return to project calendar and verify event + card + to-do appear
    within("nav.breadcrumb") { click_on "Calendar" }
    assert_selector ".calendar-cell--today"
    assert_text "Architecture review"
    assert_text "Projected Card"
    assert_text column.name
    assert_text "Projected Todo"
    assert_text "Sprint List"

    # Filter to Events only
    within("[aria-label='Filter items']") { click_on "Events" }
    assert_text "Architecture review"
    assert_no_text "Projected Card"
    assert_no_text "Projected Todo"

    # Switch to Agenda view
    within("[aria-label='View']") { click_on "Agenda" }
    assert_selector "#calendar-agenda"
    assert_text "Architecture review"

    # Create a subscription (.ics) link via popover
    find("#calendar-subscribe-popover summary").click
    click_on "Create subscription link"
    assert_selector "#calendar-feed-url-banner"
    assert_selector "input.calendar-feed-banner__url"

    # Global calendar shows the event too
    within("nav.dock__nav") { click_on "Calendar" }
    assert_selector "h1", text: "Calendar"
    assert_text "Architecture review"
  end

  test "an event's times read in the reader's own zone, and All day turns the fields into dates" do
    event = CalendarEvent.schedule(project: @project, by: @pat, title: "Tokyo call",
      starts_at: Time.utc(2026, 12, 10, 9, 0), ends_at: Time.utc(2026, 12, 10, 10, 0))
    sign_in @pat
    page.driver.browser.execute_cdp("Emulation.setTimezoneOverride", timezoneId: "Asia/Tokyo")
    visit project_calendar_event_path(@project, event)
    assert_selector ".calendar-event-meta time[data-controller='event-time']", text: /6:00\D+7:00\s?PM/
    assert_no_selector ".calendar-event-meta time", text: "09:00"

    visit new_project_calendar_event_path(@project, date: "2026-12-12")
    assert_text "Times are in"
    assert_equal "datetime-local", find("#calendar_event_starts_at")[:type]
    check "All-day event"
    assert_equal "date", find("#calendar_event_starts_at")[:type]
    assert_equal "2026-12-12", find("#calendar_event_starts_at").value
    find("#calendar_event_ends_at").execute_script("this.value = '2026-12-13'")
    fill_in "Title", with: "Site closed"
    click_on "Create event"
    assert_selector "h1", text: "Site closed"
    assert_text "2026-12-12 to 2026-12-13 (all day)"
  ensure
    page.driver.browser.execute_cdp("Emulation.setTimezoneOverride", timezoneId: "")
  end

  test "an event is on its day in the reader's own zone in the grid, the agenda and Mine; an all-day one does not move" do
    CalendarEvent.schedule(project: @project, by: @pat, title: "Late call", attendee_ids: [ @pat.id ],
      starts_at: Time.utc(2026, 12, 10, 11, 0), ends_at: Time.utc(2026, 12, 10, 11, 30))
    CalendarEvent.schedule(project: @project, by: @pat, title: "Site closed", all_day: true, attendee_ids: [ @pat.id ],
      starts_at: Time.utc(2026, 12, 10), ends_at: Time.utc(2026, 12, 10))
    sign_in @pat
    visit project_calendar_path(@project, start: "2026-12-06")
    assert_selector "#calendar-grid [data-date='2026-12-10']", text: "Late call"

    # The browser is somewhere else now: the page asks again by itself.
    { "Pacific/Kiritimati" => "2026-12-11", "Pacific/Pago_Pago" => "2026-12-10", "Asia/Tokyo" => "2026-12-10" }.each do |zone, day|
      page.driver.browser.execute_cdp("Emulation.setTimezoneOverride", timezoneId: zone)
      [ {}, { filter: "mine" } ].each do |params|
        open_in_page project_calendar_path(@project, start: "2026-12-06", **params)
        assert_selector "#calendar-grid[data-time-zone-used='#{zone}']"
        assert_selector "#calendar-grid [data-date='#{day}']", text: "Late call"
        assert_selector "#calendar-grid .calendar-entry", text: "Late call", count: 1
        assert_selector "#calendar-grid [data-date='2026-12-10']", text: "Site closed"
      end
      visit calendar_path(start: "2026-12-06", view: "agenda")
      assert_selector "#calendar-agenda [data-date='#{day}']", text: "Late call"
      assert_selector "#calendar-agenda [data-date='2026-12-10']", text: "Site closed"
      assert_selector "#calendar-agenda .calendar-agenda__row", text: "Late call", count: 1
    end
  ensure
    page.driver.browser.execute_cdp("Emulation.setTimezoneOverride", timezoneId: "")
  end

  test "an attendee finds the event under Mine" do
    sam = members(:teammate)
    CalendarEvent.schedule(project: @project, by: @pat, title: "Walkthrough with Sam", attendee_ids: [ sam.id ],
      starts_at: Time.zone.now.change(hour: 9), ends_at: Time.zone.now.change(hour: 10))
    CalendarEvent.schedule(project: @project, by: @pat, title: "Pat alone",
      starts_at: Time.zone.now.change(hour: 11), ends_at: Time.zone.now.change(hour: 12))
    sign_in sam
    visit project_calendar_path(@project)
    within("[aria-label='Filter items']") { click_on "Mine" }
    assert_text "Walkthrough with Sam"
    assert_no_text "Pat alone"
  end

  test "on a phone the board's calendar shows short weekday names and the month on one line" do
    page.current_window.resize_to(390, 844)
    sign_in @pat
    visit project_board_path(@project, boards(:alpha_board), view: "calendar", start: "2027-01-01")
    headers = all(".calendar-grid__weekday")
    assert_equal %w[ Su Mo Tu We Th Fr Sa ], headers.map(&:text)
    # Taller than two font sizes is two lines.
    lines = page.evaluate_script(<<~JS)
      [ ...document.querySelectorAll(".calendar-grid__weekday-short, .calendar-cell__ribbon") ].filter((e) => e.offsetParent)
        .map((e) => e.getBoundingClientRect().height < parseFloat(getComputedStyle(e).fontSize) * 2 ? 1 : 2)
    JS
    assert_operator lines.size, :>=, 8
    assert lines.all?(1), "a weekday or month name broke onto a second line: #{lines.inspect}"
    assert_selector ".calendar-cell__ribbon", text: /\AJan 1\z/
  end

  private
    # Goes to a page that asks for itself again as it loads. ChromeDriver's own
    # navigation (visit) sometimes hangs on that and then raises a stale
    # element error, though the page is long since right.
    def open_in_page(path)
      page.execute_script("window.leaving = true; window.location.assign(arguments[0])", path)
      assert page.document.synchronize { page.evaluate_script("!window.leaving") || raise(Capybara::ExpectationNotMet, "still on the old page") }
    end
end
