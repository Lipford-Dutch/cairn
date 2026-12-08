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
    within("nav.dock__nav") { click_on "Projects" }
    assert_selector "#pinned-projects", text: "Kitchen and Bath"

    click_on "Kitchen and Bath"
    assert_selector "h1", text: "Kitchen and Bath"
    open_menu
    accept_confirm { click_on "Archive" }
    assert_selector "#archived-notice"
    assert_no_link "Edit"
    within("nav.dock__nav") { click_on "Projects" }
    assert_no_text "Kitchen and Bath"
    click_on "Archived projects"
    click_on "Kitchen and Bath"
    click_on "Restore"
    assert_text "Project restored."
    assert_link "Edit"
  end

  test "the project page has the tab bar, two columns and no panel" do
    sign_in members(:person)
    visit project_path(projects(:alpha))
    within("nav.tabs") do
      assert_equal [ "Overview", "Boards", "To-dos", "Messages", "Notes", "Docs & Files", "Calendar", "Check-ins", "Activity", "People" ],
        all("a").map { |tab| tab.text.sub(/\s*\d+\z/, "") }
      assert_selector "a[aria-current=page]", text: "Overview"
    end
    main = find(".project-overview__main")
    side = find(".project-overview__side")
    assert_selector ".project-overview__main #project-todo_lists"
    assert_selector ".project-overview__side #project-activity"
    assert_operator side.rect.x, :>, main.rect.x + main.rect.width, "the side column sits to the right of the main one"
    assert_no_selector ".panel"

    within("nav.tabs") { click_on "Boards" }
    assert_selector "nav.tabs a[aria-current=page]", text: "Boards"
    assert_selector "#project-boards", text: "Build Board"
  end

  test "a member sees only their own projects" do
    sign_in members(:person)
    assert_text "Alpha Build"
    assert_no_text "Beta Secret"
  end
end
