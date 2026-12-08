require "application_system_test_case"

class ViewsAndTemplatesTest < ApplicationSystemTestCase
  setup do
    @project = projects(:alpha)
    @board = boards(:alpha_board)
  end

  def table_titles
    all("#board-table tbody tr", visible: true).map { |row| row.find("td", match: :first).text }
  end

  test "the board's table sorts, filters and moves a card" do
    sign_in members(:person)
    visit project_board_path(@project, @board)
    within(".board-views") { click_on "Table" }
    assert_selector "#board-table tbody tr", count: 3

    click_on "Title"
    assert_equal [ "Frame the walls", "Hang the doors", "Pour the footing" ], table_titles
    click_on "Title"
    assert_equal [ "Pour the footing", "Hang the doors", "Frame the walls" ], table_titles

    find("[data-board-table-target=query]").set("door")
    assert_selector "#board-table tbody tr", count: 1
    assert_equal [ "Hang the doors" ], table_titles
    find("[data-board-table-target=query]").set("")

    select "Done", from: "Column for Frame the walls"
    assert_text "Card moved."
    assert_equal columns(:alpha_done), cards(:frame_walls).reload.column

    within(".board-views") { click_on "Calendar" }
    assert_selector ".calendar-grid .calendar-entry", text: "Pour the footing"
  end

  test "move a list on the hill chart with the keyboard" do
    sign_in members(:person)
    visit project_path(@project)
    within("#project-hill_chart") { click_on "Hill chart" }
    assert_selector "svg.hill-chart__svg"

    range = find_field("hill_position_board-#{@board.id}")
    range.send_keys(*([ :right ] * 5))
    range.execute_script("this.dispatchEvent(new Event('change', { bubbles: true }))")
    assert_text "Build Board moved on the hill."
    assert_operator HillChartPoint.find_by!(trackable: @board).position, :>, 0
  end

  test "a backlink shows on the item referenced" do
    sign_in members(:person)
    Note.write(project: @project, by: members(:person), title: "Framing notes", body: "<p>Tracks [[Frame the walls]]</p>")
    visit project_card_path(@project, cards(:frame_walls))
    within("#backlinks") { click_on "Framing notes" }
    assert_selector "h1", text: "Framing notes"
  end
end
