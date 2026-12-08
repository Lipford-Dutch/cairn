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
    within("header.site-header") { click_on "Calendar" }
    assert_selector "h1", text: "Calendar"
    assert_text "Architecture review"
  end
end
