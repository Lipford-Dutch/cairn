require "application_system_test_case"

# The v0.2 tools in a browser: the command palette from the keyboard,
# bookmarking from a page's ribbon, the bell, the theme toggle, the
# scratchpad, and the bottom dock.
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
    # Matches that arrive late keep the one moved to.
    page.evaluate_async_script(<<~JS)
      const done = arguments[0], frame = document.querySelector("dialog.command-palette turbo-frame")
      frame.addEventListener("turbo:frame-load", () => setTimeout(done), { once: true })
      frame.reload()
    JS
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
    click_on "Create note"
    assert_text "Only you can see it."

    select "Alpha Build · Build Board", from: "As a card on"
    click_on "Copy as a card"
    assert_selector "h1", text: "Order lumber"
    assert_text "Copied into Alpha Build."
  end

  test "on a phone the dock keeps its six places, the account menu holds the rest, and the trigger opens the palette" do
    page.current_window.resize_to(360, 740)
    sign_in @pat
    within("nav.dock__nav") do
      %w[Projects Next Mine Calendar Agents Activity].each { |name| assert_link name, visible: true }
      assert_no_link "Mentions", visible: true
      assert_no_link "My notes", visible: true
      # Each place keeps a usable width and its word on one line.
      all("a.dock__place").each do |place|
        assert_operator place.rect.width, :>=, 44, "#{place.text} is squeezed"
        assert_operator place.find(".dock__label").rect.height, :<, 24, "#{place.text} wraps"
      end
    end
    assert_selector ".inbox-bell", visible: true

    find("a.header-tools__jump").click
    assert_selector "dialog.command-palette[open]"
    find("#command-palette-q").send_keys(:escape)

    open_menu "Account"
    within("#account-menu") { click_on "My notes" }
    assert_current_path personal_notes_path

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

  test "the dock's account menu opens upward, inside the window, with nothing clipped" do
    sign_in @pat
    visit activity_path
    within("nav.dock__nav") { assert_selector "a[aria-current=page]", text: "Activity" }
    open_menu "Account"
    box = page.evaluate_script(<<~JS)
      (() => { const r = document.querySelector("#account-menu .menu__items").getBoundingClientRect()
               return [r.top, r.bottom, r.left, r.right, window.innerHeight, window.innerWidth] })()
    JS
    top, bottom, left, right, height, width = box
    assert_operator top, :>=, 0
    assert_operator bottom, :<=, height
    assert_operator left, :>=, 0
    assert_operator right, :<=, width
    dock_top = page.evaluate_script("document.querySelector('.dock').getBoundingClientRect().top")
    assert_operator bottom, :<=, dock_top, "the menu opens above the dock"
  end

  test "the top bar's theme toggle cycles system, dark and light, in step with the account menu" do
    sign_in @pat
    toggle = find("header button.theme-toggle")
    assert_equal "Theme: System. Switch to Dark", toggle["aria-label"]

    toggle.click
    assert_selector "html[data-theme=dark]", visible: :all
    assert_equal "Theme: Dark. Switch to Light", find("header button.theme-toggle")["aria-label"]
    assert_selector "#account-menu .segmented__option[data-theme-mode=dark][aria-pressed=true]", visible: :all

    find("header button.theme-toggle").click
    assert_selector "html[data-theme=light]", visible: :all
    assert_equal "light", evaluate_script("localStorage.getItem('cairn-theme')")

    open_menu "Account"
    within("#account-menu") { click_on "System" }
    assert_no_selector "html[data-theme]", visible: :all
    assert_equal "Theme: System. Switch to Dark", find("header button.theme-toggle")["aria-label"]
  end

  test "the page keeps clear of the dock at the bottom" do
    sign_in @pat
    visit new_project_path
    padding = page.evaluate_script("parseFloat(getComputedStyle(document.body).paddingBottom)")
    dock = page.evaluate_script("document.querySelector('.dock').getBoundingClientRect().height")
    assert_operator padding, :>=, dock - 1
  end

  test "times read in the reader's own words, with the exact moment in the title" do
    sign_in @pat
    words = evaluate_async_script(<<~JS)
      const done = arguments[0]
      import("controllers/local_time_controller").then(({ humanize }) => {
        const now = new Date(2026, 11, 8, 15, 0)
        done([
          humanize(new Date(2026, 11, 8, 14, 59, 30), now),
          humanize(new Date(2026, 11, 8, 14, 55), now),
          humanize(new Date(2026, 11, 8, 1, 12), now),
          humanize(new Date(2026, 11, 7, 16, 30), now),
          humanize(new Date(2026, 10, 2, 9, 0), now),
          humanize(new Date(2025, 11, 8, 9, 0), now)
        ])
      })
    JS
    assert_equal [ "Just now", "5m ago", "Today 1:12am", "Yesterday 4:30pm", "Nov 2", "Dec 8, 2025" ], words
  end
end
