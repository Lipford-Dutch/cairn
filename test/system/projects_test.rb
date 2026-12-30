require "application_system_test_case"

class ProjectsTest < ApplicationSystemTestCase
  test "start a project, add someone, pin, archive and restore" do
    sign_in members(:other)
    click_on "Start a project"
    fill_in "Name", with: "Kitchen Remodel"
    fill_in "Description", with: "Cabinets and counters"
    click_on "Create project"
    assert_selector "h1", text: "Kitchen Remodel"
    assert_text "Cabinets and counters"
    # A new project has nothing in its tools yet: one row of start links (D6).
    assert_selector "#project-start a", text: "New board"
    assert_no_selector ".project-hub__gallery"

    open_tools_menu
    within("#project-tools-menu[open]") { click_on "People" }
    assert_selector "h1", text: "People"
    select "Pat Person", from: "Add someone"
    click_on "Add to project"
    # In the list, not the "Add someone" menu beside it, which names Pat before
    # the form is saved: leaving then lets the save bring this page back.
    assert_selector "#project-members .member-row__name", text: "Pat Person"

    within("nav.breadcrumb") { click_on "Kitchen Remodel" }
    assert_real_page
    click_on "Edit"
    fill_in "Name", with: "Kitchen and Bath"
    click_on "Save"
    assert_selector "h1", text: "Kitchen and Bath"

    assert_real_page
    click_on "Pin"
    assert_button "Unpin"
    within("nav.dock__nav") { click_on "Projects" }
    assert_selector "#pinned-projects", text: "Kitchen and Bath"

    # This page was seen before, so Turbo shows its cached copy first; the
    # menu must be opened on the real page (open_menu waits for it).
    click_on "Kitchen and Bath"
    assert_selector "h1", text: "Kitchen and Bath"
    open_menu
    accept_question("Archive Kitchen and Bath? It becomes read-only and leaves the main list.") { click_on "Archive" }
    assert_selector "#archived-notice"
    assert_no_link "Edit"
    within("nav.dock__nav") { click_on "Projects" }
    assert_no_text "Kitchen and Bath"
    click_on "Archived projects"
    click_on "Kitchen and Bath"
    assert_selector "#archived-notice"
    assert_real_page
    click_on "Restore"
    assert_text "Project restored."
    assert_link "Edit"
  end

  test "the project page has calm tool navigation, the visual tool gallery, and no panel" do
    sign_in members(:person)
    visit project_path(projects(:alpha))
    open_tools_menu
    within("#project-tools-menu[open]") do
      assert_equal [ "Overview", "Boards", "To-dos", "Docs & Files", "Messages", "Calendar", "Check-ins", "Hill chart", "Activity", "People" ],
        all(".project-tools-menu__label").map(&:text)
      assert_selector "a[aria-current=page]", text: "Overview"
    end
    find("#project-tools-menu > summary").click

    boards_card = find(".project-hub__gallery #project-boards")
    todos_card = find(".project-hub__gallery #project-todo_lists")
    assert_selector ".project-hub__gallery #project-vault"
    assert_selector ".project-hub__gallery #project-hill_chart svg.hub-hill__svg"
    assert_selector ".project-hub__lower #project-activity"
    assert_selector ".project-hub__lower #project-people"
    assert_operator todos_card.rect.x, :>, boards_card.rect.x, "gallery cards sit side by side on desktop"
    assert_no_selector ".panel"

    # Smart 1-board shortcut: clicking the Boards card navigates straight into Build Board.
    within("#project-boards") { click_on "Boards" }
    assert_selector "h1", text: "Build Board"
  end

  test "a member sees only their own projects" do
    sign_in members(:person)
    assert_text "Alpha Build"
    assert_no_text "Beta Secret"
  end
end
