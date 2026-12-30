require "application_system_test_case"

class MilestonesTest < ApplicationSystemTestCase
  setup do
    @project = projects(:alpha)
    @board = boards(:alpha_board)
    @pat = members(:person)
  end

  test "milestones are off until the first one is made, then appear on hub, calendar, rails, bulk and board filter" do
    sign_in @pat

    # Off until the first one is made: hidden on hub, card rail, to-do list rail, and board filter.
    visit project_path(@project)
    assert_no_selector "#project-milestones"

    visit project_card_path(@project, cards(:frame_walls))
    assert_no_selector "#card-milestone"

    visit project_todo_list_path(@project, todo_lists(:punch))
    assert_no_selector "#todo-list-milestone"

    visit project_board_path(@project, @board)
    assert_no_selector "select[aria-label='Filter by milestone']"

    # Create first milestone via the project ••• menu -> Milestones.
    visit project_path(@project)
    find("summary[aria-label='More actions']").click
    click_on "Milestones"
    assert_text "No milestones yet."
    click_on "New milestone"
    target_date = Date.current + 2.days
    fill_in "Name", with: "v0.5 Launch"
    fill_in "Target date", with: target_date
    click_on "Create milestone"
    assert_selector "h1", text: "v0.5 Launch"
    milestone = @project.milestones.find_by!(name: "v0.5 Launch")

    # Assign a card from the card rail.
    visit project_card_path(@project, cards(:frame_walls))
    select "v0.5 Launch", from: "rail_card_milestone_id"
    assert_selector "#card-milestone select option[selected]", text: "v0.5 Launch"
    assert_equal milestone.id, cards(:frame_walls).reload.milestone_id

    # Assign a to-do list from its rail.
    visit project_todo_list_path(@project, todo_lists(:punch))
    select "v0.5 Launch", from: "rail_todo_list_milestone_id"
    assert_selector "#todo-list-milestone select option[selected]", text: "v0.5 Launch"
    assert_equal milestone.id, todo_lists(:punch).reload.milestone_id

    # Bulk-assign another card on the board.
    visit project_board_path(@project, @board)
    click_on "Select"
    within("#card_#{cards(:hang_doors).id}") { find("input[type='checkbox']").check }
    within("#cards-bulk-form") do
      find("#bulk-bar-more > summary").click
      select "v0.5 Launch", from: "milestone_id"
      click_on "Set milestone"
    end
    assert_text "1 card updated."
    assert_equal milestone.id, cards(:hang_doors).reload.milestone_id

    # Move one card to the finishing column so progress updates.
    cards(:frame_walls).move_to(columns(:alpha_done), position: 0, by: @pat)

    # Project Hub shows the Milestones card with progress.
    visit project_path(@project)
    within("#project-milestones") do
      assert_link "v0.5 Launch"
      assert_text "done"
    end

    # Calendar shows the milestone on its date.
    visit project_calendar_path(@project)
    within(".calendar-cell[data-date='#{target_date.iso8601}']") do
      assert_link "v0.5 Launch"
    end

    # Board address filter by milestone works on Board view and persists across reload.
    visit project_board_path(@project, @board)
    find("select[aria-label='Filter by milestone']").select "v0.5 Launch"
    assert_selector ".card-tile", text: "Hang the doors"
    assert_no_selector ".card-tile", text: "Pour the footing"
    assert_includes current_url, "milestone=#{milestone.id}"

    visit current_url
    assert_equal milestone.id.to_s, find("select[aria-label='Filter by milestone']").value
    assert_selector ".card-tile", text: "Hang the doors"
    assert_no_selector ".card-tile", text: "Pour the footing"

    # Table view address filter by milestone works too.
    visit project_board_path(@project, @board, view: "table", milestone: milestone.id)
    assert_equal milestone.id.to_s, find("select[aria-label='Filter by milestone']").value
    assert_selector "#board-table tbody tr", text: "Hang the doors"
    assert_no_selector "#board-table tbody tr", text: "Pour the footing"

    click_on "Clear"
    assert_selector "#board-table tbody tr", text: "Pour the footing"
    assert_not_includes current_url, "milestone="

    # Edit and delete the milestone from its page; cards and lists stay intact.
    visit project_milestone_path(@project, milestone)
    click_on "Edit"
    fill_in "Name", with: "v0.5 Shipped"
    click_on "Save"
    assert_selector "h1", text: "v0.5 Shipped"

    find(".page .menu__toggle").click
    accept_question("Delete v0.5 Shipped? Its cards and to-do lists stay in the project.") { click_on "Delete milestone" }
    assert_text "Milestone deleted."
    assert_text "No milestones yet."
    assert_nil cards(:hang_doors).reload.milestone_id
    assert_nil todo_lists(:punch).reload.milestone_id
  end
end
