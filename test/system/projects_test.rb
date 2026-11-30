require "application_system_test_case"

class ProjectsTest < ApplicationSystemTestCase
  test "start a project, add someone, pin, archive and restore" do
    sign_in members(:other)
    click_on "Start a project"
    fill_in "Name", with: "Kitchen Remodel"
    fill_in "Description", with: "Cabinets and counters"
    click_on "Start the project"
    assert_selector "h1", text: "Kitchen Remodel"
    assert_text "Cabinets and counters"
    assert_selector "#project-boards", text: "No boards yet."

    within("nav.tabs") { click_on "People" }
    assert_selector "nav.tabs a[aria-current=page]", text: "People"
    select "Pat Person", from: "Add someone"
    click_on "Add to project"
    assert_selector "#project-members", text: "Pat Person"

    click_on "Edit"
    fill_in "Name", with: "Kitchen and Bath"
    click_on "Save project"
    assert_selector "h1", text: "Kitchen and Bath"

    click_on "Pin"
    assert_button "Unpin"
    within(".site-nav") { click_on "Projects" }
    assert_selector "#pinned-projects", text: "Kitchen and Bath"

    click_on "Kitchen and Bath"
    open_menu
    accept_confirm { click_on "Archive" }
    assert_selector "#archived-notice"
    assert_no_link "Edit"
    within(".site-nav") { click_on "Projects" }
    assert_no_text "Kitchen and Bath"
    click_on "Archived projects"
    click_on "Kitchen and Bath"
    click_on "Restore"
    assert_text "Project restored."
    assert_link "Edit"
  end

  test "a member sees only their own projects" do
    sign_in members(:person)
    assert_text "Alpha Build"
    assert_no_text "Beta Secret"
  end
end
