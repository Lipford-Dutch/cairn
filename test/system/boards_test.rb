require "application_system_test_case"

class BoardsTest < ApplicationSystemTestCase
  setup do
    @project = projects(:alpha)
    @board = boards(:alpha_board)
  end

  def column(name)
    find(".board-column", text: name, match: :first) { |section| section.find("h2").text == name }
  end

  def titles_in(name)
    column(name).all(".card-tile__title").map(&:text)
  end

  # SortableJS runs in pointer (fallback) mode, so a press, a few moves and a
  # release drag a card the way a mouse or finger would.
  def drag(card_title, onto:)
    source = find(".card-tile", text: card_title).native
    page.driver.browser.action
      .click_and_hold(source).move_by(0, 8).pause(duration: 0.1)
      .move_to(onto.native).pause(duration: 0.2).move_by(0, 2).pause(duration: 0.2)
      .release.perform
  end

  test "a refused drawer save keeps the reason beside the error" do
    card = cards(:hang_doors)
    card.update!(on_hold: true)
    sign_in members(:person)
    visit project_board_path(@project, @board)
    click_on card.title
    within("#card-drawer .hold-form") do
      find(".hold-form__reason").execute_script("this.removeAttribute('maxlength')")
      reason = "x" * (Holdable::REASON_MAX + 1)
      fill_in "Reason", with: reason
      click_on "Save reason"
      assert_selector "[role=alert]", text: /too long/
      assert_field "Reason", with: reason
      fill_in "Reason", with: "Waiting"
      click_on "Save reason"
    end
    assert_no_selector "#card-drawer [role=alert]"
    assert_equal "Waiting", card.reload.on_hold_reason
  end

  test "the drawer reports redirected errors and failed connections on the form" do
    sign_in members(:person)
    visit project_board_path(@project, @board)
    click_on "Hang the doors"
    within("#card-drawer .gh-form") do
      fill_in "GitHub pull request or issue", with: "https://example.com/bad"
      click_on "Link"
      assert_selector "[role=alert]", text: /must be a GitHub/
      page.execute_script("window.fetch = () => Promise.reject(new TypeError('Failed to fetch'))")
      click_on "Link"
      assert_selector "[role=alert]", text: /connection/
      assert_field "GitHub pull request or issue", with: "https://example.com/bad"
    end
    # Turbo throws the failure again once the form has said so. The browser logs
    # that a moment later: wait for the line, or the check after each test finds it.
    logged = []
    page.document.synchronize do
      logged.concat(browser_console_log.map(&:message).grep(/Uncaught/))
      raise Capybara::ExpectationNotMet, "the failed request was not logged" if logged.empty?
    end
    assert_equal 1, logged.size, logged.inspect
    assert_match "(in promise) TypeError: Failed to fetch", logged.first
  end

  test "start a board, add a card, edit it, add and tick steps" do
    sign_in members(:person)
    visit project_path(@project)
    click_on "New board"
    fill_in "Name", with: "Punch list"
    click_on "Create board"
    assert_selector "h1", text: "Punch list"
    assert_equal [ "To do", "Doing", "Done" ], all(".board-column h2").map(&:text)

    within(column("To do")) do
      find("summary", text: "+ Add card").click
      fill_in "New card in To do", with: "Fix the gate latch"
      click_on "Add card"
    end
    assert_equal [ "Fix the gate latch" ], titles_in("To do")

    click_on "Fix the gate latch"
    click_on "Edit"
    fill_in_rich_textarea "Description", with: "The latch sticks in the cold."
    fill_in "Due date", with: Date.new(2026, 12, 18)
    check "Pat Person"
    click_on "Save"
    assert_text "Card saved."
    assert_text "The latch sticks in the cold."
    assert_selector "#card-assignees", text: "Pat Person"

    [ "Buy a latch", "Fit it", "Test it" ].each do |step|
      fill_in "New step", with: step
      click_on "Add step"
      assert_selector ".step__title", text: step
    end
    click_on "Tick Buy a latch"
    assert_selector "#steps-progress", text: "1 of 3 done"
    click_on "Tick Fit it"
    assert_selector "#steps-progress", text: "2 of 3 done"
    click_on "Untick Buy a latch"
    assert_selector "#steps-progress", text: "1 of 3 done"

    click_on "Punch list"
    assert_selector ".card-tile", text: "Fix the gate latch"
    assert_selector ".card-tile__progress", text: "1 of 3"
  end

  test "drag a card to another column, and reorder within one" do
    sign_in members(:person)
    visit project_board_path(@project, @board)

    drag "Hang the doors", onto: find(".card-tile", text: "Frame the walls")
    assert_equal [ "Hang the doors", "Frame the walls" ], titles_in("To do")

    drag "Frame the walls", onto: column("Done").find(".card-list")
    assert_equal [ "Frame the walls" ], titles_in("Done")
    assert_selector "[aria-live]", text: "Moved Frame the walls to Done", visible: :all

    visit current_path
    assert_equal [ "Hang the doors" ], titles_in("To do")
    assert_equal [ "Frame the walls" ], titles_in("Done")
    assert_equal [ [ "Hang the doors", 0 ] ], Card.active.where(column: columns(:alpha_todo)).pluck(:title, :position)
  end

  test "move a card with the keyboard" do
    sign_in members(:person)
    visit project_board_path(@project, @board)

    handle = find_button("Move Frame the walls")
    handle.send_keys(:arrow_down)
    assert_equal [ "Hang the doors", "Frame the walls" ], titles_in("To do")
    find_button("Move Frame the walls").send_keys(:arrow_right)
    assert_equal [ "Pour the footing", "Frame the walls" ], titles_in("Doing")
    assert_equal "Move Frame the walls", page.evaluate_script("document.activeElement.getAttribute('aria-label')")

    visit current_path
    assert_equal [ "Hang the doors" ], titles_in("To do")
    assert_equal [ "Pour the footing", "Frame the walls" ], titles_in("Doing")
  end

  test "move a card from its page, without dragging" do
    sign_in members(:person)
    visit project_card_path(@project, cards(:frame_walls))
    within(".card-move") do
      assert_no_button "Move"
    end
    assert_no_selector ".detail-rail__row .detail-rail__value"
    select "Done", from: "Column"
    assert_text "Card moved."
    assert_select "Column", selected: "Done"
    assert_equal columns(:alpha_done), cards(:frame_walls).reload.column
  end

  test "card rail due date saves after typing with one Tab, on picker change, with one activity entry, and when cleared" do
    sign_in members(:person)
    card = cards(:frame_walls)
    visit project_card_path(@project, card)

    # (a) & (c) Type 12/24/2026 quickly and press Tab once (focus stays inside the date input's calendar button).
    before_events = Event.where(eventable: card, action: "updated").count
    input = find("#rail_card_due_on")
    input.send_keys("12242026", :tab)
    assert_text "2026-12-24", wait: 10
    assert_equal Date.new(2026, 12, 24), card.reload.due_on
    assert_equal before_events + 1, Event.where(eventable: card, action: "updated").count

    # (b) Picker sets value and dispatches change without blurring.
    execute_script(<<~JS)
      const el = document.getElementById("rail_card_due_on")
      el.value = "2026-12-30"
      el.dispatchEvent(new Event("change", { bubbles: true }))
    JS
    assert_text "2026-12-30", wait: 10
    assert_equal Date.new(2026, 12, 30), card.reload.due_on

    # (d) Clearing the field saves the empty date.
    execute_script(<<~JS)
      const el = document.getElementById("rail_card_due_on")
      el.value = ""
      el.dispatchEvent(new Event("change", { bubbles: true }))
    JS
    assert_no_text "2026-12-30", wait: 10
    assert_nil card.reload.due_on
  end

  test "details rail stacks directly under the title as a two-column grid in the drawer and on narrow screens" do
    sign_in members(:person)
    card = cards(:frame_walls)
    card.update!(description: "<p>Frame the exterior walls before the roof trusses arrive.</p>")

    # Wide desktop: rail sits to the right of main content.
    page.driver.browser.manage.window.resize_to(1440, 900)
    visit project_card_path(@project, card)
    wide = evaluate_script(<<~JS)
      (() => {
        const main = document.querySelector(".detail-layout__main").getBoundingClientRect()
        const rail = document.querySelector(".detail-layout__rail").getBoundingClientRect()
        return { mainRight: main.right, railLeft: rail.left }
      })()
    JS
    assert_operator wide["railLeft"], :>=, wide["mainRight"] - 1

    # Quick-peek drawer: details grid above description, GitHub & Sharing after comments.
    visit project_board_path(@project, @board)
    click_on card.title
    assert_selector "turbo-frame#card_drawer .detail-rail-primary"
    drawer = evaluate_script(<<~JS)
      (() => {
        const frame = document.querySelector("turbo-frame#card_drawer")
        const h1 = frame.querySelector("h1").getBoundingClientRect()
        const primary = frame.querySelector(".detail-rail-primary").getBoundingClientRect()
        const desc = frame.querySelector(".card-description").getBoundingClientRect()
        const main = frame.querySelector(".detail-layout__main").getBoundingClientRect()
        const github = frame.querySelector("#github-links").getBoundingClientRect()
        const cols = getComputedStyle(frame.querySelector(".detail-rail__facts")).gridTemplateColumns.trim().split(/\\s+/).length
        return {
          h1Bottom: h1.bottom, primaryTop: primary.top, primaryBottom: primary.bottom,
          descTop: desc.top, descBottom: desc.bottom, mainBottom: main.bottom,
          githubTop: github.top, cols
        }
      })()
    JS
    assert_operator drawer["primaryTop"], :>=, drawer["h1Bottom"] - 1
    assert_operator drawer["primaryBottom"], :<=, drawer["descTop"] + 1
    assert_operator drawer["descBottom"], :<=, drawer["githubTop"] + 1
    assert_operator drawer["mainBottom"], :<=, drawer["githubTop"] + 1
    assert_equal 2, drawer["cols"]

    # Narrow viewport (390px): details grid above description, GitHub after comments, no overflow.
    page.driver.browser.manage.window.resize_to(390, 844)
    visit project_card_path(@project, card)
    assert_no_sideways_scroll
    narrow = evaluate_script(<<~JS)
      (() => {
        const h1 = document.querySelector("h1").getBoundingClientRect()
        const primary = document.querySelector(".detail-rail-primary").getBoundingClientRect()
        const desc = document.querySelector(".card-description").getBoundingClientRect()
        const main = document.querySelector(".detail-layout__main").getBoundingClientRect()
        const github = document.querySelector("#github-links").getBoundingClientRect()
        const cols = getComputedStyle(document.querySelector(".detail-rail__facts")).gridTemplateColumns.trim().split(/\\s+/).length
        return {
          h1Bottom: h1.bottom, primaryTop: primary.top, primaryBottom: primary.bottom,
          descTop: desc.top, descBottom: desc.bottom, mainBottom: main.bottom,
          githubTop: github.top, cols
        }
      })()
    JS
    assert_operator narrow["primaryTop"], :>=, narrow["h1Bottom"] - 1
    assert_operator narrow["primaryBottom"], :<=, narrow["descTop"] + 1
    assert_operator narrow["descBottom"], :<=, narrow["githubTop"] + 1
    assert_operator narrow["mainBottom"], :<=, narrow["githubTop"] + 1
    assert_equal 2, narrow["cols"]
  ensure
    page.driver.browser.manage.window.resize_to(1400, 1400)
  end

  test "remove a column, choosing where its cards go" do
    sign_in members(:person)
    visit project_board_path(@project, @board)
    within(column("To do")) do
      find("summary[aria-label^='Column options']").click
      select "Done", from: "Move its cards to"
      click_on "Remove column"
    end
    assert_text "Column removed."
    assert_equal [ "Doing", "Done" ], all(".board-column h2").map(&:text)
    assert_equal [ "Frame the walls", "Hang the doors" ], titles_in("Done")
  end

  # The filter's controls are named by aria-label, which Capybara's fill_in
  # does not look at.
  def filter_cards(text)
    find("input[aria-label='Filter cards']").set(text)
  end

  # Visible card titles on the board, column by column.
  def visible_titles
    all(".card-tile__title").map(&:text)
  end

  def filter_board
    Label.create_for(project: @project, by: members(:person), name: "Framing").tap do |label|
      cards(:frame_walls).revise(by: members(:person), assignee_ids: [ members(:teammate).id ])
      cards(:frame_walls).add_label(label, by: members(:person))
      cards(:hang_doors).revise(by: members(:person), on_hold: true)
      cards(:pour_footing).revise(by: members(:person), due_on: 2.days.ago.to_date)
    end
  end

  test "the board filter hides the cards that do not match, alone and combined" do
    filter_board
    sign_in members(:person)
    visit project_board_path(@project, @board)
    assert_equal [ "Frame the walls", "Hang the doors", "Pour the footing" ], visible_titles

    filter_cards "frame"
    assert_no_selector ".card-tile", text: "Hang the doors"
    assert_equal [ "Frame the walls" ], visible_titles
    assert_selector ".board-column__count", text: "1/2"
    filter_cards ""

    find("select[aria-label='Filter by assignee']").select "Sam Teammate"
    assert_no_selector ".card-tile", text: "Pour the footing"
    assert_equal [ "Frame the walls" ], visible_titles
    find("select[aria-label='Filter by assignee']").select "Unassigned"
    assert_no_selector ".card-tile", text: "Frame the walls"
    assert_equal [ "Hang the doors" ], visible_titles
    find("select[aria-label='Filter by assignee']").select "All assignees"

    find("select[aria-label='Filter by label']").select "Framing"
    assert_no_selector ".card-tile", text: "Hang the doors"
    assert_equal [ "Frame the walls" ], visible_titles
    find("select[aria-label='Filter by label']").select "All labels"

    click_on "On hold"
    assert_no_selector ".card-tile", text: "Frame the walls"
    assert_equal [ "Hang the doors" ], visible_titles
    click_on "On hold"

    click_on "Overdue"
    assert_no_selector ".card-tile", text: "Frame the walls"
    assert_equal [ "Pour the footing" ], visible_titles

    find("select[aria-label='Filter by assignee']").select "Sam Teammate"
    assert_no_selector ".card-tile__title"
    assert_selector ".board-column__count", text: "0/1"
    click_on "Overdue"
    filter_cards "walls"
    assert_equal [ "Frame the walls" ], visible_titles
    filter_cards "doors"
    assert_no_selector ".card-tile__title"

    click_on "Clear"
    assert_equal [ "Frame the walls", "Hang the doors", "Pour the footing" ], visible_titles
    assert_no_button "Clear"
  end

  test "the filter is kept in the address, restored on load, and cleared" do
    filter_board
    sign_in members(:person)
    visit project_board_path(@project, @board)

    filter_cards "the"
    find("select[aria-label='Filter by assignee']").select "Sam Teammate"
    click_on "Overdue"
    assert_no_selector ".card-tile__title"
    query = Rack::Utils.parse_query(URI(page.current_url).query)
    assert_equal({ "q" => "the", "assignee" => members(:teammate).id.to_s, "overdue" => "1" }, query)

    visit page.current_url
    assert_selector "button[aria-pressed='true']", text: "Overdue"
    assert_equal "the", find("input[aria-label='Filter cards']").value
    assert_no_selector ".card-tile__title"

    click_on "Clear"
    assert_equal 3, visible_titles.size
    assert_nil URI(page.current_url).query

    visit project_board_path(@project, @board, overdue: 1)
    assert_selector "button[aria-pressed='true']", text: "Overdue"
    assert_equal [ "Pour the footing" ], visible_titles
    assert_selector "button", text: "Clear"
  end

  test "a save made while the board is still refreshing shows on it too" do
    sign_in members(:person)
    visit project_board_path(@project, @board)
    page.execute_script(<<~JS)
      const fetchNow = window.fetch
      window.slowed = 0
      window.fetch = async (input, options) => {
        const response = await fetchNow(input, options)
        const path = new URL(input.url || input, location.href).pathname
        if (path === location.pathname) { window.slowed += 1; await new Promise((done) => setTimeout(done, 1500)) }
        return response
      }
    JS
    click_on "Frame the walls"
    within("#card-drawer") do
      select "High", from: "Priority"
      assert_selector ".priority-meta", text: "High"
    end
    Timeout.timeout(Capybara.default_max_wait_time) { sleep 0.05 until page.evaluate_script("window.slowed").positive? }
    within("#card-drawer") { select "Done", from: "Column" }

    assert_selector ".board-column", text: /Done.*Frame the walls/m, wait: 15
  end

  test "Tab wraps in both directions past the closed menus of a read-only drawer" do
    @project.archive!(by: members(:person))
    sign_in members(:person)
    visit project_board_path(@project, @board)
    find_link("Frame the walls").send_keys(:enter)
    assert_selector "#card-drawer a:focus", text: "Open full page"
    page.send_keys([ :shift, :tab ])
    assert_selector "#card-drawer :focus"
    assert_no_selector "#card-drawer a:focus", text: "Open full page"
    page.send_keys(:tab)
    assert_selector "#card-drawer a:focus", text: "Open full page"
  end

  test "Escape dismisses the palette over quick peek without discarding a step" do
    sign_in members(:person)
    visit project_board_path(@project, @board)
    click_on "Frame the walls"
    assert_selector "#card-drawer a:focus", text: "Open full page"
    find("#new_step_title").send_keys("Half a step", [ :control, "k" ])
    assert_selector "dialog.command-palette[open]"
    find("#command-palette-q").send_keys(:escape)
    assert_no_selector "dialog.command-palette[open]"
    assert_field "new_step_title", with: "Half a step"
  end

  test "Tab stays in quick peek and Escape returns focus to the card" do
    sign_in members(:person)
    visit project_board_path(@project, @board)
    find_link("Frame the walls").send_keys(:enter)
    assert_selector "#card-drawer a:focus", text: "Open full page"

    page.send_keys([ :shift, :tab ])
    assert_selector "#card-drawer :focus"
    assert_no_selector "#card-drawer a:focus", text: "Open full page"
    page.send_keys(:tab)
    assert_selector "#card-drawer a:focus", text: "Open full page"

    find_link("Hang the doors").execute_script("this.focus()")
    assert_selector "#card-drawer:focus-within"
    page.send_keys(:escape)
    assert_selector ".card-tile__title:focus", text: "Frame the walls"
  end

  test "an edit in the quick-peek drawer shows on the board behind it" do
    sign_in members(:person)
    visit project_board_path(@project, @board)
    click_on "Frame the walls"

    within("#card-drawer") do
      assert_selector "h1", text: "Frame the walls"
      # Each control saves on change; wait for the drawer to show each saved.
      select "High", from: "Priority"
      assert_selector ".priority-meta", text: "High"
      check "Put on hold"
      assert_selector ".hold-form--on"
      select "Done", from: "Column"
      assert_select "Column", selected: "Done"
    end
    # The board behind updates while the drawer is still open.
    assert_equal [ "Frame the walls" ], titles_in("Done")

    find("#card-drawer").send_keys(:escape)
    assert_no_selector "#card-drawer"
    assert_selector ".card-tile__title:focus", text: "Frame the walls"
    assert_equal [ "Hang the doors" ], titles_in("To do")
    tile = find(".card-tile", text: "Frame the walls")
    assert_equal "high", tile["data-card-priority"]
    assert_includes tile[:class], "card-tile--on-hold"
  end

  test "j and k open the next and previous card in the column, skipping filtered cards" do
    columns(:alpha_todo).add_card(by: members(:person), title: "Fit the trim")
    sign_in members(:person)
    visit project_board_path(@project, @board)
    click_on "Frame the walls"
    drawer = find("#card-drawer")
    assert_selector "#card-drawer h1", text: "Frame the walls"

    drawer.send_keys("j")
    assert_selector "#card-drawer h1", text: "Hang the doors"
    assert_equal cards(:hang_doors).id.to_s, Rack::Utils.parse_query(URI(page.current_url).query)["card"]
    drawer.send_keys(:arrow_down)
    assert_selector "#card-drawer h1", text: "Fit the trim"
    drawer.send_keys("j")
    assert_selector "#card-drawer h1", text: "Fit the trim"
    drawer.send_keys("k")
    assert_selector "#card-drawer h1", text: "Hang the doors"
    drawer.send_keys(:escape)

    cards(:hang_doors).revise(by: members(:person), title: "Hang a door")
    visit project_board_path(@project, @board, q: "the")
    assert_equal [ "Frame the walls", "Fit the trim", "Pour the footing" ], visible_titles
    click_on "Frame the walls"
    assert_selector "#card-drawer h1", text: "Frame the walls"
    find("#card-drawer").send_keys("j")
    assert_selector "#card-drawer h1", text: "Fit the trim"
    find("#card-drawer").send_keys(:arrow_up)
    assert_selector "#card-drawer h1", text: "Frame the walls"
    find("#card-drawer").send_keys("k")
    assert_selector "#card-drawer h1", text: "Frame the walls"

    find("#card-drawer").send_keys(:escape)
    find("summary[aria-label='Keyboard shortcuts']").click
    assert_selector "#board-help", text: "the next card in its column"
  end

  test "the table filter matches a row's own words, not its column menu, and keeps the address" do
    sign_in members(:person)
    visit project_board_path(@project, @board, view: "table")
    rows = -> { all("#board-table tbody tr").map { |row| row.find("a.item-title").text } }
    assert_equal 3, rows.call.size
    assert_no_text "—"

    filter_cards "done"
    assert_selector "p", text: "No cards match."
    assert_equal [], rows.call

    filter_cards "doing"
    assert_selector ".board-table__count", text: "1 card"
    assert_equal [ "Pour the footing" ], rows.call
    assert_equal "doing", Rack::Utils.parse_query(URI(page.current_url).query)["q"]

    visit page.current_url
    assert_equal [ "Pour the footing" ], rows.call
    click_on "Clear"
    assert_equal 3, rows.call.size
    assert_equal({ "view" => "table" }, Rack::Utils.parse_query(URI(page.current_url).query))
  end

  test "the board fits the window: no page scroll, no column under the dock" do
    now = Time.current
    Card.insert_all(40.times.map do |i|
      { board_id: @board.id, column_id: columns(:alpha_todo).id, created_by_id: members(:person).id,
        title: "Extra card #{i}", position: i + 2, created_at: now, updated_at: now }
    end)
    sign_in members(:person)
    page.current_window.resize_to(1440, 900)
    visit project_board_path(@project, @board)
    assert_selector ".card-tile", text: "Extra card 0"

    sizes = page.evaluate_script(<<~JS)
      (() => {
        const dock = document.querySelector(".dock").getBoundingClientRect().top
        const columns = Array.from(document.querySelectorAll(".board-column"), (c) => c.getBoundingClientRect().bottom)
        const list = document.querySelector(".board-column .card-list")
        return { scroll: document.documentElement.scrollHeight, height: window.innerHeight, dock,
                 lowest: Math.max(...columns), listScrolls: list.scrollHeight > list.clientHeight }
      })()
    JS
    assert_operator sizes["scroll"], :<=, sizes["height"], "the page scrolls: #{sizes.inspect}"
    assert_operator sizes["lowest"], :<=, sizes["dock"], "a column sits under the dock: #{sizes.inspect}"
    assert sizes["listScrolls"], "the long column scrolls inside itself"

    page.current_window.resize_to(390, 844)
    visit project_board_path(@project, @board)
    assert_selector ".card-tile", text: "Extra card 0"
    page.execute_script("window.scrollTo(0, document.documentElement.scrollHeight)")
    phone = page.evaluate_script(<<~JS)
      (() => ({ dock: document.querySelector(".dock").getBoundingClientRect().top,
                board: document.querySelector(".board").getBoundingClientRect().bottom }))()
    JS
    assert_operator phone["board"], :<=, phone["dock"], "the board ends under the dock at 390px: #{phone.inspect}"
    assert_no_sideways_scroll
  end

  test "bulk clear due date asks first, and set due date needs a date" do
    [ cards(:frame_walls), cards(:hang_doors) ].each { |card| card.revise(by: members(:person), due_on: Date.new(2027, 1, 5)) }
    sign_in members(:person)
    visit project_board_path(@project, @board)
    click_on "Select"
    check "Select Frame the walls"
    check "Select Hang the doors"

    click_on "Set due date"
    assert_text "Choose a due date."
    assert_equal Date.new(2027, 1, 5), cards(:frame_walls).reload.due_on

    click_on "Select"
    check "Select Frame the walls"
    check "Select Hang the doors"
    find("#bulk-bar-more > summary").click
    dismiss_question("Clear the due date on the selected cards?") { click_on "Clear due date" }
    assert_equal Date.new(2027, 1, 5), cards(:frame_walls).reload.due_on
    find("#bulk-bar-more > summary").click unless has_selector?("#bulk-bar-more[open]", wait: 0)
    accept_question("Clear the due date on the selected cards?") { click_on "Clear due date" }
    assert_text "2 cards updated."
    assert_nil cards(:frame_walls).reload.due_on
    assert_nil cards(:hang_doors).reload.due_on
  end
end
