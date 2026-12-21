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

  test "start a board, add a card, edit it, add and tick steps" do
    sign_in members(:person)
    visit project_path(@project)
    click_on "New board"
    fill_in "Name", with: "Punch list"
    click_on "Start the board"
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
    click_on "Save card"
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

  test "typing a due date in the card rail saves once on Enter with the right year" do
    sign_in members(:person)
    card = cards(:frame_walls)
    visit project_card_path(@project, card)

    before_events = Event.where(eventable: card, action: "updated").count
    input = find("#rail_card_due_on")
    input.send_keys("12242026")
    assert_equal "2026-12-24", input.value
    # Before Enter or blur, nothing is saved yet.
    assert_nil card.reload.due_on

    input.send_keys(:enter)
    assert_text "2026-12-24", wait: 10
    assert_equal Date.new(2026, 12, 24), card.reload.due_on
    assert_equal before_events + 1, Event.where(eventable: card, action: "updated").count
  end

  test "details rail stacks directly under the title as a two-column grid in the drawer and on narrow screens" do
    sign_in members(:person)
    card = cards(:frame_walls)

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

    # Quick-peek drawer: rail stacks above main, directly under title, in 2 columns.
    visit project_board_path(@project, @board)
    click_on card.title
    assert_selector "turbo-frame#card_drawer .detail-layout__rail"
    drawer = evaluate_script(<<~JS)
      (() => {
        const frame = document.querySelector("turbo-frame#card_drawer")
        const h1 = frame.querySelector("h1").getBoundingClientRect()
        const rail = frame.querySelector(".detail-layout__rail").getBoundingClientRect()
        const main = frame.querySelector(".detail-layout__main").getBoundingClientRect()
        const cols = getComputedStyle(frame.querySelector(".detail-rail__facts")).gridTemplateColumns.trim().split(/\\s+/).length
        return { h1Bottom: h1.bottom, railTop: rail.top, railBottom: rail.bottom, mainTop: main.top, cols }
      })()
    JS
    assert_operator drawer["railTop"], :>=, drawer["h1Bottom"] - 1
    assert_operator drawer["railBottom"], :<=, drawer["mainTop"] + 1
    assert_equal 2, drawer["cols"]

    # Narrow viewport (390px): rail stacks above main in 2 columns with no horizontal overflow.
    page.driver.browser.manage.window.resize_to(390, 844)
    visit project_card_path(@project, card)
    narrow = evaluate_script(<<~JS)
      (() => {
        const h1 = document.querySelector("h1").getBoundingClientRect()
        const rail = document.querySelector(".detail-layout__rail").getBoundingClientRect()
        const main = document.querySelector(".detail-layout__main").getBoundingClientRect()
        const cols = getComputedStyle(document.querySelector(".detail-rail__facts")).gridTemplateColumns.trim().split(/\\s+/).length
        return { h1Bottom: h1.bottom, railTop: rail.top, railBottom: rail.bottom, mainTop: main.top, cols, overflow: document.documentElement.scrollWidth - window.innerWidth }
      })()
    JS
    assert_operator narrow["railTop"], :>=, narrow["h1Bottom"] - 1
    assert_operator narrow["railBottom"], :<=, narrow["mainTop"] + 1
    assert_equal 2, narrow["cols"]
    assert_operator narrow["overflow"], :<=, 1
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
end
