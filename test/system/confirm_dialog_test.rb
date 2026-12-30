require "application_system_test_case"

# The question before something is deleted, archived, revoked and the like
# (app/javascript/confirm.js): a no changes nothing, only a yes acts, and
# nothing else can answer for the person.
class ConfirmDialogTest < ApplicationSystemTestCase
  include ActionView::RecordIdentifier

  TRASH_CARD = "Move this card to trash? It can be restored for 30 days."

  setup do
    @pat, @alpha, @card = members(:person), projects(:alpha), cards(:frame_walls)
    sign_in @pat
  end

  test "deleting a comment" do
    comment = @card.comment(by: @pat, body: "<p>Studs are here.</p>")
    visit project_card_path(@alpha, @card)

    within("##{dom_id(comment)}") do
      open_menu "More actions for this comment"
      dismiss_question("Delete this comment and its files?") { click_on "Delete" }
    end
    visit current_path
    assert_text "Studs are here."

    within("##{dom_id(comment)}") do
      open_menu "More actions for this comment"
      accept_question("Delete this comment and its files?") { click_on "Delete" }
    end
    assert_text "Comment deleted."
    assert_no_text "Studs are here."
  end

  test "moving a card to trash and archiving one" do
    visit project_card_path(@alpha, @card)
    open_menu
    dismiss_question(TRASH_CARD) { click_on "Move to trash" }
    visit current_path
    assert_not @card.reload.trashed?

    open_menu
    accept_question(TRASH_CARD) { click_on "Move to trash" }
    assert_current_path project_board_path(@alpha, @card.board)
    assert @card.reload.trashed?

    other = cards(:hang_doors)
    visit project_card_path(@alpha, other)
    open_menu
    dismiss_question("Archive this card? It leaves the board until restored.") { click_on "Archive" }
    visit current_path
    assert_not other.reload.archived?
    open_menu
    accept_question("Archive this card? It leaves the board until restored.") { click_on "Archive" }
    assert_current_path project_board_path(@alpha, other.board)
    assert other.reload.archived?
  end

  test "revoking an agent" do
    agent = members(:pats_agent)
    AgentToken.issue!(agent)
    question = "Revoke #{agent.name}? Its token stops working at once. This cannot be undone."
    visit agents_path

    open_menu "More actions for #{agent.name}"
    dismiss_question(question) { within("##{dom_id(agent)}") { click_on "Revoke" } }
    visit agents_path
    assert_equal 1, agent.agent_tokens.active.count

    open_menu "More actions for #{agent.name}"
    accept_question(question) { within("##{dom_id(agent)}") { click_on "Revoke" } }
    assert_no_selector "##{dom_id(agent)}"
    assert_equal 0, agent.agent_tokens.active.count
  end

  # Turbo leaves these two forms alone, so it never asked for them.
  test "rotating an agent's token" do
    agent = members(:pats_agent)
    AgentToken.issue!(agent)
    before = agent.agent_tokens.active.ids
    question = "Rotate #{agent.name}'s token? Its current token will stop working right away."
    visit agents_path

    open_menu "More actions for #{agent.name}"
    dismiss_question(question) { click_on "Rotate token" }
    assert_selector "h1", text: "Agents"
    assert_equal before, agent.agent_tokens.active.ids

    accept_question(question) { click_on "Rotate token" }
    assert_selector "h1", text: "New token for #{agent.name}"
    assert_not_equal before, agent.agent_tokens.active.ids
  end

  test "rotating a personal access token" do
    AccessToken.issue_personal!(@pat, name: "Laptop", by: @pat)
    before = @pat.access_tokens.active.ids
    question = "Rotate Laptop? Its current token stops working right away."
    visit agents_path

    open_menu "More actions for Laptop"
    dismiss_question(question) { click_on "Rotate token" }
    assert_selector "h1", text: "Agents"
    assert_equal before, @pat.access_tokens.active.ids

    accept_question(question) { click_on "Rotate token" }
    assert_no_selector "h1", text: "Agents", exact_text: true
    assert_not_equal before, @pat.access_tokens.active.ids
  end

  test "it is a dialog named by its question, starts on Cancel and gives the focus back" do
    ask_to_trash
    assert_equal [ true, TRASH_CARD, "Cancel" ], page.evaluate_script(<<~JS)
      (() => {
        const dialog = document.querySelector("#confirm-dialog")
        return [ dialog.matches(":modal"), document.getElementById(dialog.getAttribute("aria-labelledby")).textContent, document.activeElement.textContent ]
      })()
    JS
    assert_equal "Move to trash", yes_button.text

    page.driver.browser.action.send_keys(:escape).perform
    assert_said_no
    assert_equal "Move to trash", page.evaluate_script("document.activeElement.textContent.trim()")

    # Enter on Cancel, by a person who does not look, is a no too.
    send_enter
    assert_selector "#confirm-dialog"
    send_enter
    assert_said_no
  end

  test "a click outside is a no, and the keys of the page behind do nothing" do
    ask_to_trash
    page.driver.browser.action.key_down(:control).send_keys("k").key_up(:control).send_keys("/").send_keys("?").perform
    assert_selector "dialog[open]", count: 1
    page.driver.browser.action.move_to_location(5, 5).click.perform
    assert_said_no
  end

  test "a double click and a held Enter do not answer" do
    visit project_card_path(@alpha, @card)
    open_menu
    # Where the second click lands: on the yes button.
    page.execute_script(<<~JS)
      const style = document.createElement("style")
      style.textContent = "[data-confirm-yes] { position: fixed; inset: 0; min-height: 100vh !important; width: 100vw }"
      document.head.append(style)
    JS
    page.driver.browser.action.double_click(find_button("Move to trash").native).perform
    assert_selector "#confirm-dialog [data-confirm-yes]:enabled"
    assert_not @card.reload.trashed?

    page.execute_script(<<~JS)
      const held = new KeyboardEvent("keydown", { key: "Enter", repeat: true, bubbles: true, cancelable: true })
      window.heldEnterStopped = !document.activeElement.dispatchEvent(held)
    JS
    assert page.evaluate_script("window.heldEnterStopped")
    assert_selector "#confirm-dialog"
  end

  # A press on what lies behind the question, or on the button that has the
  # focus again, sends something. Each way to press twice starts on Cancel.
  test "a double click on Cancel presses nothing behind it" do
    assert_one_press_only { |x, y| 2.times { |n| mouse_click(x, y, count: n + 1) } }
  end

  test "a double click too slow for the system to count on Cancel presses nothing behind it" do
    assert_one_press_only { |x, y| mouse_click(x, y); sleep 0.3; mouse_click(x, y) }
  end

  test "a double tap on Cancel presses nothing behind it" do
    assert_one_press_only { |x, y| 2.times { tap_at(x, y) } }
  end

  test "Enter held on Cancel does not ask again" do
    assert_one_press_only do
      key_event("keyDown", "Enter")
      # Longer than the page is covered for.
      15.times { sleep 0.1; key_event("keyDown", "Enter", autoRepeat: true) }
      key_event("keyUp", "Enter")
    end
  end

  test "Space pressed twice on Cancel does not ask again" do
    assert_one_press_only { 2.times { key_event("keyDown", " "); key_event("keyUp", " ") } }
  end

  test "clicking on and on after Cancel presses nothing behind it" do
    assert_one_press_only { |x, y| 10.times { mouse_click(x, y); sleep 0.1 } }
  end

  # The page hears a whole press or nothing of it: half of one would leave the
  # drag going with no button held, and the next click would save it.
  test "the second press of a double click on Cancel drags no dot on the hill chart" do
    board = @card.board
    HillChartPoint.place(trackable: board, by: @pat, position: 30)
    visit project_hill_chart_path(@alpha)
    dot = find("[data-hill-chart-key='board-#{board.id}'].hill-chart__point .hill-chart__dot")
    assert_nothing_dragged(dot, ".hill-chart__point--dragging")
    assert_equal 30, HillChartPoint.find_by!(trackable: board).position

    # The same, away from any question, does drag it.
    sent = record_sent { press_and_move(*middle_of(dot)); mouse("mouseReleased", *middle_of(dot)); assert_text "moved on the hill" }
    assert_equal 1, sent.size
  end

  test "the second press of a double click on Cancel drags no card" do
    visit project_board_path(@alpha, @card.board)
    before = @card.attributes.slice("column_id", "position")
    assert_nothing_dragged(find(".card-tile", text: @card.title), ".card-tile--chosen, .card-tile--ghost, .sortable-fallback")
    assert_equal before, @card.reload.attributes.slice("column_id", "position")
  end

  test "a drag that began before an answer hears its end" do
    HillChartPoint.place(trackable: @card.board, by: @pat, position: 30)
    visit project_hill_chart_path(@alpha)
    dot = find("[data-hill-chart-key='board-#{@card.board.id}'].hill-chart__point .hill-chart__dot")
    x, y = middle_of(dot)
    press_and_move(x, y)
    ask_over(x, y)
    page.execute_script("document.querySelector('#ask').remove()")
    assert_no_selector "#confirm-dialog"
    mouse("mouseReleased", x + 60, y)
    assert_no_selector ".hill-chart__point--dragging"
  end

  test "after an answer a field takes what is typed, but Enter does not send its form" do
    ask_to_trash
    page.execute_script(%(document.body.insertAdjacentHTML("beforeend", `<form id="behind" action="/my/notes" method="post"><input id="typed"></form>`)))
    cancel = find("#confirm-dialog button", text: "Cancel")
    sent = record_sent do
      mouse_click(*middle_of(cancel))
      page.execute_script("document.querySelector('#typed').focus()")
      page.driver.browser.action.send_keys("a b c", :enter).perform
      assert_said_no
      sleep 0.5
    end
    assert_empty sent
    assert_equal "a b c", find("#typed").value
  end

  test "a double click on yes sends one request, however long the answer takes" do
    ask_to_trash
    cover_page_with_button
    x, y = middle_of(yes_button)
    sent = record_sent(delay: 1) do
      2.times { |n| mouse_click(x, y, count: n + 1) }
      assert_current_path project_board_path(@alpha, @card.board)
    end
    assert_equal [ [ "POST", trash_path_of_card ] ], sent.map { |request| request.first(2) }
    assert @card.reload.trashed?
  end

  test "Enter held on yes sends one request, however long the answer takes" do
    ask_to_trash
    yes_button.execute_script("this.focus()")
    sent = record_sent(delay: 1) do
      key_event("keyDown", "Enter")
      15.times { sleep 0.1; key_event("keyDown", "Enter", autoRepeat: true) }
      key_event("keyUp", "Enter")
      assert_current_path project_board_path(@alpha, @card.board)
    end
    assert_equal [ [ "POST", trash_path_of_card ] ], sent.map { |request| request.first(2) }
    assert_no_selector "#confirm-dialog"
  end

  # The page the browser brings by itself knows nothing of the press before it.
  test "a form the browser sends itself goes once the press is over" do
    agent = members(:pats_agent)
    AgentToken.issue!(agent)
    visit agents_path
    open_menu "More actions for #{agent.name}"
    click_on "Rotate token"
    x, y = middle_of(yes_button)
    page.execute_script(<<~JS)
      new MutationObserver(() => {
        if (!document.querySelector("#confirm-dialog")) sessionStorage.closedAt ??= Date.now()
      }).observe(document.body, { childList: true })
    JS
    sent = record_sent do
      2.times { |n| mouse_click(x, y, count: n + 1) }
      assert_selector "h1", text: "New token for #{agent.name}"
    end
    assert_equal 1, sent.size, sent.inspect
    assert_operator sent.first.last - page.evaluate_script("Number(sessionStorage.closedAt)"), :>, 450
  end

  test "a second request while it is open is not sent, and does not answer the first" do
    ask_to_trash
    page.execute_script(%(document.querySelector("form[data-turbo-confirm^='Archive this card']").requestSubmit()))
    page.execute_script(%(document.querySelector("form[data-turbo-confirm^='Move this card']").requestSubmit()))
    assert_selector ".confirm-dialog__question", exact_text: TRASH_CARD, count: 1

    yes_button.click
    assert_current_path project_board_path(@alpha, @card.board)
    assert @card.reload.trashed?
    assert_not @card.archived?
  end

  test "a form is sent once, with its button's own name, address and method" do
    visit projects_path
    page.execute_script(<<~JS)
      document.querySelector("main").insertAdjacentHTML("afterbegin", `
        <form action="/elsewhere" method="post"><input name="asked" value="1">
          <button name="which" value="this one" formaction="/projects" formmethod="get" data-turbo-confirm="Sure?">Send it</button></form>`)
    JS
    sent = []
    subscription = ActiveSupport::Notifications.subscribe("start_processing.action_controller") do |*, payload|
      sent << [ payload[:method], URI(payload[:path]).path, payload[:params].slice("asked", "which") ] if payload[:params].key?("asked")
    end
    accept_question("Sure?") { click_on "Send it" }
    assert_current_path projects_path(asked: 1, which: "this one")
    assert_equal [ [ "GET", "/projects", { "asked" => "1", "which" => "this one" } ] ], sent
  ensure
    ActiveSupport::Notifications.unsubscribe(subscription)
  end

  test "a page that is replaced answers no" do
    ask_to_trash
    page.execute_script("Turbo.visit(arguments[0])", projects_path)
    assert_current_path projects_path
    assert_said_no
    page.go_back
    assert_current_path project_card_path(@alpha, @card)
    assert_said_no
  end

  test "a form that changed or went away answers no" do
    ask_to_trash
    page.execute_script(%(document.querySelector("form[data-turbo-confirm^='Move this card']").action = "/elsewhere"))
    assert_said_no

    ask_to_trash
    page.execute_script(%(document.querySelector("form[data-turbo-confirm^='Move this card']").remove()))
    assert_said_no
  end

  test "a live refresh behind it keeps the question, and yes still acts" do
    ask_to_trash
    page.execute_script(<<~JS)
      document.addEventListener("turbo:load", () => window.refreshed = true, { once: true })
      Turbo.visit(location.href, { action: "replace", shouldCacheSnapshot: false })
    JS
    page.document.synchronize { raise Capybara::ExpectationNotMet, "not refreshed" unless page.evaluate_script("window.refreshed") }
    assert_selector ".confirm-dialog__question", exact_text: TRASH_CARD

    yes_button.click
    assert_current_path project_board_path(@alpha, @card.board)
    assert @card.reload.trashed?
  end

  private
    def ask_to_trash
      visit project_card_path(@alpha, @card)
      open_menu
      click_on "Move to trash"
      yes_button
    end

    # There, and past the moment in which it takes no press.
    def yes_button = find("#confirm-dialog [data-confirm-yes]:enabled")

    def send_enter = page.driver.browser.action.send_keys(:enter).perform

    # Presses twice on a Cancel that lies over the element, moves with the
    # second, and lets go within the moment and after it.
    def assert_nothing_dragged(element, dragging)
      x, y = middle_of(element)
      [ 0, 0.8 ].each do |wait|
        ask_over(x, y)
        assert_selector "#confirm-dialog [data-confirm-yes]:enabled"
        sent = record_sent do
          mouse_click(x, y)
          press_and_move(x, y, count: 2)
          sleep wait
          assert_no_selector dragging
          mouse("mouseReleased", x + 60, y + 10, count: 2)
          assert_no_selector "#confirm-dialog"
          assert_question_over
          # Nothing is still going that a move and a click would finish.
          mouse("mouseMoved", x + 90, y)
          assert_no_selector dragging
          mouse_click(3, 3)
          sleep 0.3
        end
        assert_empty sent
      end
    end

    # A question whose Cancel lies over this place.
    def ask_over(x, y)
      page.execute_script(<<~JS, x, y)
        document.querySelector("#ask")?.remove()
        document.body.insertAdjacentHTML("beforeend", `<form id="ask" action="/my/notes" method="post" data-turbo-confirm="Sure?"></form>
          <style>#confirm-dialog button:not([data-confirm-yes]) { position: fixed; left: ${arguments[0] - 30}px; top: ${arguments[1] - 15}px }</style>`)
        document.querySelector("#ask").requestSubmit()
      JS
    end

    def press_and_move(x, y, count: 1)
      mouse("mouseMoved", x, y)
      mouse("mousePressed", x, y, count:)
      [ 5, 20, 60 ].each { |by| mouse("mouseMoved", x + by, y + by / 6, held: true) }
    end

    # One press on Cancel, and what follows it at once, does one thing. The
    # same button then asks again.
    def assert_one_press_only
      ask_to_trash
      cover_page_with_button
      page.execute_script("window.asked = 0; new MutationObserver((changes) => changes.forEach((change) => change.addedNodes.forEach((node) => { if (node.id === 'confirm-dialog') window.asked++ }))).observe(document.body, { childList: true })")
      cancel = find("#confirm-dialog button", text: "Cancel")
      sent = record_sent do
        yield(*middle_of(cancel))
        assert_said_no
        sleep 0.5 # what was sent has had time to arrive
      end
      assert_empty sent
      assert_equal 0, page.evaluate_script("window.asked")

      page.execute_script("document.querySelector('#behind').remove()")
      send_enter
      assert_selector ".confirm-dialog__question", exact_text: TRASH_CARD
    end

    def trash_path_of_card = project_trash_item_path(@alpha, "card", @card)

    # Behind the question, wherever it is pressed.
    def cover_page_with_button
      page.execute_script(<<~JS)
        document.body.insertAdjacentHTML("beforeend", `<form id="behind" action="/my/notes" method="post">
          <button style="position: fixed; inset: 0; z-index: 9999; opacity: 0">Behind</button></form>`)
      JS
    end

    # Everything sent that is not only read: method, path and when (ms).
    def record_sent(delay: 0)
      sent = []
      subscription = ActiveSupport::Notifications.subscribe("start_processing.action_controller") do |*, payload|
        next if payload[:method] == "GET"

        sent << [ payload[:method], URI(payload[:path]).path, Time.now.to_f * 1000 ]
        sleep delay
      end
      yield
      sent
    ensure
      ActiveSupport::Notifications.unsubscribe(subscription)
    end

    def middle_of(element)
      element.evaluate_script("(() => { const box = this.getBoundingClientRect(); return [ box.x + box.width / 2, box.y + box.height / 2 ] })()")
    end

    # As the system would report them, with its own count of the clicks.
    def mouse_click(x, y, count: 1)
      mouse("mousePressed", x, y, count:)
      mouse("mouseReleased", x, y, count:)
    end

    def mouse(type, x, y, count: 1, held: false)
      options = type == "mouseMoved" ? { button: held ? "left" : "none", buttons: held ? 1 : 0 } : { button: "left", clickCount: count }
      page.driver.browser.execute_cdp("Input.dispatchMouseEvent", type:, x:, y:, **options)
    end

    def tap_at(x, y)
      page.driver.browser.execute_cdp("Input.dispatchTouchEvent", type: "touchStart", touchPoints: [ { x:, y: } ])
      page.driver.browser.execute_cdp("Input.dispatchTouchEvent", type: "touchEnd", touchPoints: [])
    end

    def key_event(type, key, **options)
      code, number, text = { "Enter" => [ "Enter", 13, "\r" ], " " => [ "Space", 32, " " ] }.fetch(key)
      options[:text] = text if type == "keyDown"
      page.driver.browser.execute_cdp("Input.dispatchKeyEvent", type:, key:, code:, windowsVirtualKeyCode: number, **options)
    end

    def assert_said_no
      assert_no_selector "#confirm-dialog"
      assert_question_over
      assert_not @card.reload.trashed?
    end
end
