require "application_system_test_case"

# Someone leaves a page and someone else changes what it shows. After Back the
# page, loaded again, shows that change, and nothing old is sent.
class FieldsAfterBackSystemTest < ApplicationSystemTestCase
  setup do
    @project = projects(:alpha)
    @pat, @owner = members(:person), members(:owner)
    @card, @todo = cards(:frame_walls), todos(:paint)
    sign_in @pat
  end

  test "a card's own page shows someone else's changes after Back" do
    open_page project_card_path(@project, @card)
    save { select "Low", from: "Priority" }
    save { set_date "rail_card_due_on", "2027-03-01" }
    save { find_field("rail_card_on_hold").click }
    find("#card-assignees summary", text: "Assign").click
    save { find_field("rail_card_assignee_#{@pat.id}").click }
    leave_and_go_back { @card.reload.revise(by: @owner, priority: "high", due_on: "2027-05-05", on_hold: false, assignee_ids: []) }
    assert_equal [ "high", "2027-05-05", false, false ],
      values("#rail_card_priority", "#rail_card_due_on", "#rail_card_on_hold", "#rail_card_assignee_#{@pat.id}")
    assert_equal [ "high", Date.new(2027, 5, 5), false, [] ], @card.reload.then { |card| [ card.priority, card.due_on, card.on_hold?, card.assignees.to_a ] }
  end

  test "Save reason after Back keeps the card on hold, and the tick box still takes it off" do
    open_page project_card_path(@project, @card)
    leave_and_go_back { @card.reload.revise(by: @owner, on_hold: true, on_hold_reason: "Waiting for steel") }
    assert_equal [ true, "Waiting for steel" ], values("#rail_card_on_hold", "#rail_card_on_hold_reason")
    save { click_on "Save reason" }
    assert_equal [ true, "Waiting for steel" ], @card.reload.then { |card| [ card.on_hold?, card.on_hold_reason ] }

    # Whatever the box shows, the reason goes alone.
    page.execute_script("document.querySelector('#rail_card_on_hold').checked = false")
    fill_in "rail_card_on_hold_reason", with: "Waiting for bolts"
    save { click_on "Save reason" }
    assert_equal [ true, "Waiting for bolts" ], @card.reload.then { |card| [ card.on_hold?, card.on_hold_reason ] }

    save { find_field("rail_card_on_hold", checked: true).click }
    assert_equal [ false, nil ], @card.reload.then { |card| [ card.on_hold?, card.on_hold_reason ] }
  end

  test "a to-do's page shows someone else's changes after Back" do
    open_page project_todo_path(@project, @todo)
    save { set_date "rail_todo_due_on", "2027-03-01" }
    save { find_field("rail_todo_on_hold").click }
    leave_and_go_back { @todo.reload.revise(by: @owner, on_hold: false, due_on: "2027-05-05") }
    assert_equal [ "2027-05-05", false ], values("#rail_todo_due_on", "#rail_todo_on_hold")
  end

  test "the card table shows where someone else moved a card after Back" do
    first, second = @card.board.columns.order(:position).where.not(id: @card.column_id).first(2)
    open_page project_board_path(@project, @card.board, view: "table")
    save { select first.name, from: "table_column_#{@card.id}" }
    leave_and_go_back { @card.reload.move_to(second, position: 0, by: @owner) }
    assert_equal [ second.id.to_s ], values("#table_column_#{@card.id}")
    assert_equal second, @card.reload.column
  end

  test "an edit page saved after Back does not undo someone else's changes" do
    open_page edit_project_card_path(@project, @card)
    leave_and_go_back { @card.reload.revise(by: @owner, title: "Frame the north walls", priority: "high", on_hold: true, assignee_ids: [ @pat.id ]) }
    click_on "Save"
    assert_text "Card saved."
    assert_equal [ "Frame the north walls", "high", true, [ @pat ] ], @card.reload.then { |card| [ card.title, card.priority, card.on_hold?, card.assignees.to_a ] }
  end

  test "an address and a password typed at sign-in are gone after Back" do
    sign_out
    type = -> { fill_in "Email address", with: "typed@example.com"; fill_in "Password", with: "typed-secret" }
    typed = -> { [ find_field("Email address").value, find_field("Password").value ] }
    assert_current_path new_session_path
    type.call
    page.execute_script("window.dispatchEvent(new PageTransitionEvent('pageshow', { persisted: true }))") # brought back whole
    assert_equal [ "", "" ], typed.call

    type.call
    browser.navigate.to("data:text/html,elsewhere")
    browser.navigate.back
    assert_field "Email address", with: ""
    assert_equal [ "", "" ], typed.call
  end

  private
    def open_page(path)
      browser.navigate.to(URI.join(page.server_url, path).to_s)
      assert_loaded
    end

    def assert_loaded = assert_selector("header turbo-cable-stream-source[connected]", visible: :all)

    # Until the page drawn after the save is there.
    def save
      page.execute_script("window.saved = false; addEventListener('turbo:load', () => window.saved = true, { once: true })")
      yield
      page.document.synchronize { raise Capybara::ExpectationNotMet, "nothing was saved" unless page.evaluate_script("window.saved") }
    end

    def set_date(id, date)
      page.execute_script("const field = document.getElementById(arguments[0]); field.value = arguments[1]; field.dispatchEvent(new Event('change', { bubbles: true }))", id, date)
    end

    def values(*fields) = page.evaluate_script("arguments[0].map((field) => document.querySelector(field)).map((field) => field.type === 'checkbox' ? field.checked : field.value)", fields)

    def leave_and_go_back
      browser.navigate.to("data:text/html,elsewhere")
      assert yield, "the change was refused"
      browser.navigate.back
      assert_loaded
      assert_equal "back_forward", page.evaluate_script("performance.getEntriesByType('navigation')[0].type"), "the page was not loaded again"
    end

    def browser = page.driver.browser
end
