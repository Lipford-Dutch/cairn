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

  test "names at the same spot on the hill chart stack, at any width and as one is moved" do
    long = Board.start(project: @project, by: members(:person), name: "Kitchen and pantry fit out")
    others = [ "Site drawings", "Permits" ].map { |name| Board.start(project: @project, by: members(:person), name: name) }
    { @board => 50, long => 50, others.first => 52 }.each { |board, position| HillChartPoint.place(trackable: board, by: members(:person), position: position) }
    sign_in members(:person)

    [ [ 1280, 900 ], [ 390, 844 ] ].each do |size|
      page.current_window.resize_to(*size)
      visit project_hill_chart_path(@project)
      assert_selector ".hill-chart__label", text: "Permits"
      assert_labels_apart

      # Onto the others at the top: it finds a place of its own at once.
      find_field("hill_position_board-#{others.last.id}").execute_script("this.value = 50; this.dispatchEvent(new Event('input', { bubbles: true }))")
      assert_labels_apart
    end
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

  private
    # No two names on the hill chart touch, and all are inside the drawing.
    def assert_labels_apart
      boxes = "[...document.querySelectorAll('.hill-chart__label')].map((label) => { const r = label.getBoundingClientRect(); return [ label.textContent, r.left, r.right, r.top, r.bottom ] })"
      canvas = "(() => { const r = document.querySelector('.hill-chart__canvas').getBoundingClientRect(); return [ r.left, r.right, r.top, r.bottom ] })()"
      page.document.synchronize(5) do
        labels, (left, right, top, bottom) = evaluate_script(boxes), evaluate_script(canvas)
        overlapping = labels.combination(2).select { |(_, l1, r1, t1, b1), (_, l2, r2, t2, b2)| l1 < r2 && l2 < r1 && t1 < b2 && t2 < b1 }
        outside = labels.reject { |_, l, r, t, b| l >= left - 1 && r <= right + 1 && t >= top - 1 && b <= bottom + 1 }
        next if labels.size >= 4 && overlapping.empty? && outside.empty?

        raise Capybara::ExpectationNotMet, "overlapping: #{overlapping.map { |pair| pair.map(&:first) }}, outside: #{outside.map(&:first)}, of #{labels.size}"
      end
    end
end
