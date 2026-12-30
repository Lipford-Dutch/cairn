require "application_system_test_case"

class BoardModelTest < ApplicationSystemTestCase
  setup do
    @pat = members(:person)
    @alpha = projects(:alpha)
    @board = boards(:alpha_board)
  end

  test "set a board's finishing column, archive it, see it under Archived boards, and restore it" do
    shipped = @board.add_column(by: @pat, name: "Shipped")
    sign_in @pat

    visit edit_project_board_path(@alpha, @board)
    select "Shipped", from: "Finishing column"
    click_on "Save"
    assert_text "Board saved."
    assert_equal shipped, @board.reload.finishing_column

    visit edit_project_board_path(@alpha, @board)
    accept_question("Archive \"Build Board\"? It becomes read-only until restored.") { click_on "Archive board" }
    assert_text "Build Board archived."
    assert_selector "#archived-boards", text: "Build Board"

    within("#archived-boards") { click_on "Build Board" }
    assert_no_selector ".card-tile__handle"
    assert_no_selector "summary", text: "+ Add card"

    visit project_boards_path(@alpha)
    within("#archived-boards") { click_on "Restore" }
    assert_text "Board restored."
    assert_not @board.reload.archived?
  end

  test "What is next shows overdue items with links, links overdue count to ?overdue=1, and shows top waiting card when idle" do
    assert cards(:frame_walls).revise(by: @pat, due_on: 3.days.ago.to_date)
    cards(:pour_footing).move_to(columns(:alpha_done), position: 0, by: @pat)
    sign_in @pat

    visit overview_path
    assert_selector ".next-cards--waiting", text: /Up next:\s+Frame the walls/
    assert_selector "a[href='#{project_board_path(@alpha, @board, overdue: 1)}']"

    click_on "Overdue"
    assert_selector ".next-overdue a", text: "Frame the walls"
  end

  test "Trash shows where items came from and marks to-dos on archived lists instead of showing broken buttons" do
    cards(:frame_walls).trash!(by: @pat)
    todos(:nails).trash!(by: @pat)
    todo_lists(:punch).archive!(by: @pat)
    sign_in @pat

    visit project_trash_path(@alpha)
    assert_selector "#trash_card_#{cards(:frame_walls).id}", text: "on Build Board · To do"
    within("#trash_todo_#{todos(:nails).id}") do
      assert_text "on Punch list"
      assert_text "Its list is archived"
      assert_no_button "Restore"
      assert_no_button "Delete permanently"
    end
  end

  test "Hill chart entry can be removed and put back" do
    sign_in @pat
    visit project_hill_chart_path(@alpha)
    assert_selector "#hill-board-#{@board.id}"

    within("#hill-board-#{@board.id}") { click_on "Remove" }
    assert_text "Build Board taken off the hill."
    assert_no_selector "#hill-board-#{@board.id}"
    assert_selector "#hill-hidden-board-#{@board.id}", text: "Build Board"

    within("#hill-hidden-board-#{@board.id}") { click_on "Put back" }
    assert_text "Build Board put back on the hill."
    assert_selector "#hill-board-#{@board.id}"
    assert_no_selector "#hill-chart-hidden"
  end
end
