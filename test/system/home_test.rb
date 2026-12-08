require "application_system_test_case"

class HomeTest < ApplicationSystemTestCase
  test "sign-in page shows the heading and a skip link" do
    visit root_path

    assert_selector "h1", text: "Sign in"
    assert_selector "a.skip-link[href='#main']", visible: :all, text: "Skip to content"
  end

  test "skip link is the first thing keyboard focus reaches" do
    sign_in members(:person)
    visit root_path
    find("body").send_keys(:tab)

    assert_equal "Skip to content", page.evaluate_script("document.activeElement.textContent").strip
    assert_selector "a.skip-link", visible: true
  end

  test "slash opens the command palette, but not while typing in a field" do
    sign_in members(:person)
    find("body").send_keys("/")
    assert_selector "dialog.command-palette[open]"
    assert_equal "command-palette-q", evaluate_script("document.activeElement.id")
    find("#command-palette-q").send_keys(:escape)
    assert_no_selector "dialog.command-palette[open]"

    visit new_project_path
    fill_in "Name", with: "Inside/outside"
    assert_equal "Inside/outside", find_field("Name").value
    assert_equal "project_name", evaluate_script("document.activeElement.id")
  end

  test "the account menu holds the name, profile and sign out" do
    sign_in members(:person)
    assert_no_button "Sign out"
    open_menu "Account"
    assert_text "Pat Person"
    assert_link "Profile"
    assert_no_link "Members"
    assert_button "Sign out"
  end

  test "no horizontal scroll at phone width" do
    page.current_window.resize_to(360, 740)
    sign_in members(:owner)
    [ root_path, members_path, profile_path, new_project_path, project_path(projects(:alpha)),
      edit_project_path(projects(:alpha)), project_boards_path(projects(:alpha)), project_people_path(projects(:alpha)),
      project_board_path(projects(:alpha), boards(:alpha_board)), project_todo_lists_path(projects(:alpha)),
      archived_projects_path, new_session_path ].each do |path|
      visit path
      overflow = page.evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth")
      assert_operator overflow, :<=, 0, "#{path} scrolls sideways"
    end
  end
end
