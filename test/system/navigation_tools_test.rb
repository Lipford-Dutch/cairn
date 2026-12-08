require "application_system_test_case"

# The v0.2 tools in a browser: the command palette from the keyboard,
# bookmarking from a page's ribbon, the bell, the scratchpad, and the phone's
# bottom bar.
class NavigationToolsTest < ApplicationSystemTestCase
  setup do
    @pat = members(:person)
    @project = projects(:alpha)
    @card = cards(:frame_walls)
  end

  test "Ctrl+K opens the palette; typing, the arrows and Enter jump to a match; Escape closes it" do
    sign_in @pat
    find("body").send_keys([ :control, "k" ])
    assert_selector "dialog.command-palette[open]"
    within("dialog.command-palette") { assert_selector "a[role=option]", text: "What is next" }

    find("#command-palette-q").send_keys(:escape)
    assert_no_selector "dialog.command-palette[open]"

    find("body").send_keys([ :control, "k" ])
    find("#command-palette-q").send_keys("build")
    within("dialog.command-palette") do
      assert_selector "a[role=option][aria-selected=true]", text: "Alpha Build"
      assert_selector "a[role=option]", text: "Build Board"
    end
    find("#command-palette-q").send_keys(:arrow_down)
    assert_selector "a[role=option][aria-selected=true]", text: "Build Board"
    find("#command-palette-q").send_keys(:enter)

    assert_selector "h1", text: "Build Board"
    assert_no_selector "dialog.command-palette[open]"
  end

  test "Ctrl+K works even while typing in a field, and the trigger opens it too" do
    sign_in @pat
    visit new_project_path
    fill_in "Name", with: "Half"
    find_field("Name").send_keys([ :control, "k" ])
    assert_selector "dialog.command-palette[open]"
    find("#command-palette-q").send_keys(:escape)

    find("a.header-tools__jump").click
    assert_selector "dialog.command-palette[open]"
  end

  test "bookmarking a card from its ribbon puts it in the bookmarks popover" do
    sign_in @pat
    visit project_card_path(@project, @card)
    click_on "Bookmark this card"
    assert_selector "button[aria-label='Remove bookmark'][aria-pressed=true]"
    assert_equal [ @card ], @pat.bookmarks.map(&:bookmarkable)

    find("summary[aria-label='Bookmarks']").click
    within(".bookmarks-popover") { assert_link "Frame the walls" }

    click_on "Remove bookmark"
    assert_selector "button[aria-label='Bookmark this card']"
    assert_empty @pat.bookmarks.reload
  end

  test "the bell counts unread notifications, lists them and marks them read" do
    Notification.create!(member: @pat, actor: members(:teammate), subject: @card, kind: "assigned",
      title: "Frame the walls", body: "Sam Teammate assigned this card to you", path: "/projects/#{@project.id}/cards/#{@card.id}")
    sign_in @pat
    assert_selector ".inbox-bell .inbox-count", text: "1"

    find("summary[aria-label='Notifications']").click
    within(".inbox-bell") do
      assert_text "Sam Teammate assigned this card to you"
      click_on "Frame the walls"
    end
    assert_current_path project_card_path(@project, @card)
    assert_no_selector ".inbox-bell .inbox-count", visible: true
  end

  test "a personal note is written and copied into a project as a card" do
    sign_in @pat
    visit personal_notes_path
    click_on "New note"
    fill_in "Title", with: "Order lumber"
    fill_in "Note", with: "Two pallets of studs"
    click_on "Save note"
    assert_text "Only you can see it."

    select "Alpha Build · Build Board", from: "As a card on"
    click_on "Copy as a card"
    assert_selector "h1", text: "Order lumber"
    assert_text "Copied into Alpha Build."
  end

  test "on a phone the bottom bar replaces the trigger and the bell, and Jump opens the palette" do
    page.current_window.resize_to(390, 844)
    sign_in @pat
    assert_selector "nav.mobile-nav", visible: true
    assert_no_selector "a.header-tools__jump", visible: true
    assert_no_selector ".inbox-bell", visible: true

    within("nav.mobile-nav") { click_on "Jump" }
    assert_selector "dialog.command-palette[open]"
    find("#command-palette-q").send_keys(:escape)

    within("nav.mobile-nav") { click_on "Inbox" }
    assert_selector "h1", text: "Notifications"

    [ inbox_path, bookmarks_path, personal_notes_path, new_personal_note_path, command_palette_path(q: "alpha"),
      project_card_path(@project, @card) ].each do |path|
      visit path
      overflow = page.evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth")
      assert_operator overflow, :<=, 0, "#{path} scrolls sideways"
    end
  end

  test "the header fits a wide screen with every tool on a card page" do
    sign_in @pat
    visit project_card_path(@project, @card)
    overflow = page.evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth")
    assert_operator overflow, :<=, 0
    heights = page.evaluate_script("document.querySelector('.site-header__inner').getBoundingClientRect().height")
    assert_operator heights, :<=, 57, "the header stays one line"
  end
end
