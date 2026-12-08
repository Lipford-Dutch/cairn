require "application_system_test_case"

class OpsAndTrashTest < ApplicationSystemTestCase
  test "global keyboard shortcuts open cheatsheet with ? and navigate with g chords" do
    sign_in members(:owner)
    visit projects_path
    assert_selector "h1", text: "Projects"

    # Pressing ? opens the shortcuts dialog.
    find("body").send_keys("?")
    assert_selector "dialog#keyboard-shortcuts-dialog[open]"
    assert_text "Keyboard shortcuts"
    assert_text "Command palette"

    # Escape closes it.
    find("body").send_keys(:escape)
    assert_no_selector "dialog#keyboard-shortcuts-dialog[open]"

    # The dock's keyboard button opens it too.
    find(".dock button[aria-label='Keyboard shortcuts']").click
    assert_selector "dialog#keyboard-shortcuts-dialog[open]"
    find("body").send_keys(:escape)
    assert_no_selector "dialog#keyboard-shortcuts-dialog[open]"

    # Pressing ? inside an input does NOT open the dialog.
    visit new_project_path
    fill_in "Name", with: "What?"
    assert_no_selector "dialog#keyboard-shortcuts-dialog[open]"
    find("h1").click

    # g then n navigates to Next (/next).
    find("body").send_keys("g", "n")
    assert_current_path overview_path

    # g then c navigates to Calendar (/calendar).
    find("body").send_keys("g", "c")
    assert_current_path calendar_path
  end

  test "owner accesses Admin dashboard from Account menu" do
    sign_in members(:owner)
    visit projects_path

    open_menu "Account"
    click_on "Admin"
    assert_current_path admin_path
    assert_selector "h1", text: "Admin"
    assert_text "System and storage"
    assert_text "Search index (FTS5)"
    assert_text "Download backup"
  end

  test "member moves a card to trash and restores it from the Trash Bin" do
    sign_in members(:person)
    alpha = projects(:alpha)
    card = cards(:frame_walls)

    visit project_card_path(alpha, card)
    open_menu
    accept_confirm do
      click_on "Move to trash"
    end
    assert_current_path project_board_path(alpha, card.board)
    assert_no_text "Frame the walls"

    visit project_trash_path(alpha)
    assert_text "Frame the walls"
    click_on "Restore"
    assert_text "Trash is empty."

    visit project_board_path(alpha, card.board)
    assert_text "Frame the walls"
  end
end
