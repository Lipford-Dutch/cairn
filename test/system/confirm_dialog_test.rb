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

    def assert_said_no
      assert_no_selector "#confirm-dialog"
      assert_not @card.reload.trashed?
    end
end
