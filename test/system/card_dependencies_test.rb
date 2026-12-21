require "application_system_test_case"

class CardDependenciesTest < ApplicationSystemTestCase
  setup do
    @project = projects(:alpha)
    @board = boards(:alpha_board)
    @pat = members(:person)
    @walls = cards(:frame_walls)
    @doors = cards(:hang_doors)
  end

  test "pick a blocker by typing, see Blocked on the board and table, and finishing the blocker clears it" do
    sign_in @pat

    # Invisible on a card with none, but for the picker.
    visit project_card_path(@project, @doors)
    assert_no_selector "#card-blocking"
    assert_no_selector ".blocked-note"

    within("#card-blocked-by") do
      find("summary", text: "+ Blocked by").click
      fill_in "Find a card in this project", with: "fram"
      click_on "Frame the walls"
    end
    within("#card-blocked-by") do
      assert_link "Frame the walls"
      assert_selector ".blocked-note", text: "Blocked"
    end
    assert_equal [ @walls ], @doors.reload.blockers.to_a

    # Its mirror on the blocker.
    click_on "Frame the walls"
    within("#card-blocking") { assert_link "Hang the doors" }

    # The quiet mark on the tile and in Table view.
    visit project_board_path(@project, @board)
    within("#card_#{@doors.id}") { assert_selector ".blocked-note", text: "Blocked" }
    within("#card_#{@walls.id}") { assert_no_selector ".blocked-note" }
    visit project_board_path(@project, @board, view: "table")
    within("#row_card_#{@doors.id}") { assert_selector ".blocked-note", text: "Blocked" }

    # Finishing the blocker clears it.
    visit project_card_path(@project, @walls)
    select "Done", from: "Column"
    assert_select "Column", selected: "Done"
    visit project_board_path(@project, @board)
    assert_selector "#card_#{@doors.id}"
    within("#card_#{@doors.id}") { assert_no_selector ".blocked-note" }
    visit project_card_path(@project, @doors)
    within("#card-blocked-by") do
      assert_no_selector ".blocked-note"
      assert_text "Finished"
    end
  end

  test "in the drawer: add a blocker by search, then remove it" do
    sign_in @pat
    visit project_board_path(@project, @board)
    click_on "Hang the doors"

    within("#card-drawer") do
      assert_selector "h1", text: "Hang the doors"
      find("#card-blocked-by summary", text: "+ Blocked by").click
      fill_in "Find a card in this project", with: "pour"
      click_on "Pour the footing"
      assert_selector "#card-blocked-by a", text: "Pour the footing"
      assert_selector "h1", text: "Hang the doors"
    end
    # The board behind shows the mark while the drawer is open.
    within("#card_#{@doors.id}") { assert_selector ".blocked-note" }

    within("#card-drawer") do
      find("button[aria-label='Remove Pour the footing from blocked by']").click
      assert_no_selector "#card-blocked-by a", text: "Pour the footing"
    end
    within("#card_#{@doors.id}") { assert_no_selector ".blocked-note" }
    assert_empty @doors.reload.blockers
  end

  test "the search offers no card that would close a loop, and the move form warns about links" do
    @doors.add_blocker(@walls, by: @pat)
    sign_in @pat
    visit project_card_path(@project, @walls)

    within("#card-blocked-by") do
      find("summary", text: "+ Blocked by").click
      fill_in "Find a card in this project", with: "hang"
      assert_text "No card matches."
    end

    visit new_project_card_transfer_path(@project, @doors)
    assert_selector "#transfer-dependencies-note", text: "no longer blocked by or blocking"
  end
end
