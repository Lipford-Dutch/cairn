require "application_system_test_case"

class TodoListsTest < ApplicationSystemTestCase
  setup do
    @alpha = projects(:alpha)
    @punch = todo_lists(:punch)
    @later = todo_lists(:later)
  end

  # Drags by a handle to just inside the top edge of another item, in steps,
  # using points in the window so scrolling cannot move the target away.
  # SortableJS, in its mouse-event fallback mode, checks where the pointer is
  # every 50ms, so the pointer rests a little at each step.
  def drag(handle, onto)
    execute_script("arguments[0].scrollIntoView({ block: 'center' })", handle)
    from = window_rect(handle)
    to = window_rect(onto)
    start_x, start_y = from["x"] + from["width"] / 2, from["y"] + from["height"] / 2
    end_x, end_y = to["x"] + 12, to["y"] + 4
    steps = ((end_y - start_y).abs / 20.0).ceil.clamp(4, 12)

    action = page.driver.browser.action.move_to_location(start_x.round, start_y.round).pointer_down(:left)
    1.upto(steps) do |step|
      x = start_x + (end_x - start_x) * step / steps
      y = start_y + (end_y - start_y) * step / steps
      action.move_to_location(x.round, y.round).pause(duration: 0.06)
    end
    action.pause(duration: 0.2).release.perform
  end

  def window_rect(element)
    evaluate_script("arguments[0].getBoundingClientRect().toJSON()", element)
  end

  # Waits for something the browser saved to reach the database.
  def assert_eventually(message = nil)
    deadline = Capybara.default_max_wait_time.seconds.from_now
    sleep 0.05 until yield || Time.current > deadline
    assert yield, message
  end

  def todos_of(list)
    "#todos_todo_list_#{list.id}"
  end

  def todo_handle(todo)
    find("##{ActionView::RecordIdentifier.dom_id(todo)} [data-todo-handle]")
  end

  def open_titles(list)
    all("#{todos_of(list)} > li .todo__title").map(&:text)
  end

  test "start a list, add to-dos one after another, complete and reopen them" do
    sign_in members(:person)
    click_on "Alpha Build"
    within("#project-todo_lists") { click_on "New list" }
    fill_in "Name", with: "Framing"
    click_on "Create list"
    assert_selector "h1", text: "Framing"

    fill_in "Add a to-do", with: "Stud walls"
    find_field("Add a to-do").send_keys(:enter)
    assert_selector "li", text: "Stud walls"
    field = find_field("Add a to-do")
    assert_equal "", field.value
    assert_equal field[:id], evaluate_script("document.activeElement.id")
    field.send_keys("Headers", :enter)
    assert_selector "li", text: "Headers"
    assert_text "0 of 2 done"

    within("li", text: "Stud walls") { click_on "Mark done" }
    assert_text "1 of 2 done"
    find("summary", text: "1 completed to-do").click
    within("details li", text: "Stud walls") { click_on "Reopen" }
    assert_text "0 of 2 done"
    assert_no_selector "details.todos-completed"
    list = TodoList.find_by!(name: "Framing")
    assert_selector "#{todos_of(list)} > li:last-child", text: "Stud walls"

    click_on "Rename"
    fill_in "Name", with: "Framing, level 1"
    click_on "Save"
    assert_selector "h1", text: "Framing, level 1"
  end

  %w[network http].each do |failure|
    test "restore to-do order after a #{failure} save failure" do
      sign_in members(:person)
      visit project_todo_list_path(@alpha, @punch)
      original = open_titles(@punch)
      execute_script(<<~JS, failure)
        const failure = arguments[0]
        const fetch = window.fetch
        window.fetch = (url, options) => {
          if (options?.method !== "PATCH") return fetch(url, options)
          window.fetch = fetch
          if (failure === "network") return Promise.reject(new TypeError("Failed to fetch"))
          return Promise.resolve(new Response(null, { status: 422 }))
        }
      JS

      drag(todo_handle(todos(:trim)), find("##{ActionView::RecordIdentifier.dom_id(todos(:nails))}"))
      assert_selector "[role=alert]", text: "Could not save the new order."
      assert_equal original, open_titles(@punch)
      assert_empty browser_console_log.select { |entry| entry.message.include?("Uncaught") }
    end
  end

  test "reorder to-dos by drag, and the order is saved" do
    sign_in members(:person)
    visit project_todo_list_path(@alpha, @punch)
    drag(todo_handle(todos(:trim)), find("##{ActionView::RecordIdentifier.dom_id(todos(:nails))}"))
    assert_selector "#{todos_of(@punch)} > li:first-child", text: "Fit the trim"
    assert_eventually { @punch.reload.open_todos.map(&:title) == [ "Fit the trim", "Buy nails", "Paint the door" ] }

    visit project_todo_list_path(@alpha, @punch)
    assert_equal [ "Fit the trim", "Buy nails", "Paint the door" ], open_titles(@punch)
  end

  test "move a to-do to another list, by drag and from its page" do
    sign_in members(:person)
    visit project_todo_lists_path(@alpha)
    drag(todo_handle(todos(:nails)), find("##{ActionView::RecordIdentifier.dom_id(todos(:someday))}"))
    assert_selector "#{todos_of(@later)} li", text: "Buy nails"
    assert_no_selector "#{todos_of(@punch)} li", text: "Buy nails"
    assert_eventually { todos(:nails).reload.todo_list == @later }

    click_on "Paint the door"
    select "Later", from: "Move to another list"
    click_on "Move"
    assert_text "Moved to Later."
    click_on "Later"
    assert_selector "#{todos_of(@later)} li", text: "Paint the door"
    assert_equal @later, todos(:paint).reload.todo_list
  end

  test "edit a to-do's notes, due date and assignees" do
    sign_in members(:person)
    visit project_todo_path(@alpha, todos(:nails))
    click_on "Edit"
    fill_in "Title", with: "Buy galvanised nails"
    type_in find("lexxy-editor"), "Three-inch, a full box"
    fill_in "Due date", with: Date.new(2026, 12, 4)
    check "Pat Person"
    click_on "Save"
    assert_text "To-do saved.", wait: 10 # the save renders a new page; slow on a loaded machine
    assert_selector "h1", text: "Buy galvanised nails"
    assert_text "Three-inch, a full box"
    assert_text "Pat Person"
    assert_text "2026-12-04"
  end

  test "reorder lists by drag, archive one and restore it" do
    sign_in members(:person)
    visit project_todo_lists_path(@alpha)
    drag(find("##{ActionView::RecordIdentifier.dom_id(@later)} [data-list-handle]"), find("##{ActionView::RecordIdentifier.dom_id(@punch)} header"))
    assert_selector "#todo-lists > article:first-child h3", text: "Later"
    assert_eventually { TodoList.where(project: @alpha).active.ordered.map(&:name) == [ "Later", "Punch list" ] }

    click_on "Punch list"
    open_menu
    accept_question("Archive Punch list? It becomes read-only and leaves the project's lists.") { click_on "Archive list" }
    assert_text "Punch list archived."
    assert_no_selector "#todo-lists h3", text: "Punch list"
    click_on "Archived lists"
    click_on "Punch list"
    assert_selector "#archived-list-notice"
    assert_no_button "Mark done"
    click_on "Restore list"
    assert_text "List restored."
    open_menu
    assert_button "Archive list"
  end

  test "a completion in one session appears in another without reloading" do
    sign_in members(:person)
    visit project_todo_list_path(@alpha, @punch)

    using_session(:owner) do
      sign_in members(:owner)
      visit project_todo_list_path(@alpha, @punch)
      assert_text "1 of 4 done"
    end

    within("#{todos_of(@punch)} li", text: "Buy nails") { click_on "Mark done" }
    assert_text "2 of 4 done"

    using_session(:owner) do
      assert_text "2 of 4 done"
      assert_no_selector "#{todos_of(@punch)} li", text: "Buy nails"
      assert_selector "details", text: "2 completed to-dos"
    end
  end

  test "to-do rail due date saves after typing with one Tab, on picker change, with one activity entry, and when cleared" do
    sign_in members(:person)
    todo = todos(:nails)
    todo.update!(due_on: nil)
    visit project_todo_path(@alpha, todo)

    # (a) & (c) Type 12/24/2026 quickly and press Tab once (no blur click).
    before_events = Event.where(eventable: todo, action: "updated").count
    input = find("#rail_todo_due_on")
    input.send_keys("12242026", :tab)
    assert_text "2026-12-24", wait: 10
    assert_equal Date.new(2026, 12, 24), todo.reload.due_on
    assert_equal before_events + 1, Event.where(eventable: todo, action: "updated").count

    # (b) Picker sets value and dispatches change without blurring.
    execute_script(<<~JS)
      const el = document.getElementById("rail_todo_due_on")
      el.value = "2026-12-30"
      el.dispatchEvent(new Event("change", { bubbles: true }))
    JS
    assert_text "2026-12-30", wait: 10
    assert_equal Date.new(2026, 12, 30), todo.reload.due_on

    # (d) Clearing the field saves the empty date.
    execute_script(<<~JS)
      const el = document.getElementById("rail_todo_due_on")
      el.value = ""
      el.dispatchEvent(new Event("change", { bubbles: true }))
    JS
    assert_no_text "2026-12-30", wait: 10
    assert_nil todo.reload.due_on
  end

  test "to-do and list drag handles have no button chrome and do not overlap the checkbox at 390px" do
    sign_in members(:person)
    page.driver.browser.manage.window.resize_to(390, 844)
    visit project_todo_lists_path(@alpha)

    check = evaluate_script(<<~JS)
      (() => {
        const todoHandle = document.querySelector(".todo .drag-handle")
        const listHandle = document.querySelector(".todo-list__header .drag-handle")
        const checkbox = document.querySelector(".todo .todo__check")
        const style = getComputedStyle(todoHandle)
        const listStyle = getComputedStyle(listHandle)
        const hRect = todoHandle.getBoundingClientRect()
        const cRect = checkbox.getBoundingClientRect()
        return {
          bg: style.backgroundColor,
          border: style.borderTopWidth,
          padding: style.paddingTop,
          listBg: listStyle.backgroundColor,
          listBorder: listStyle.borderTopWidth,
          handleRight: hRect.right,
          checkLeft: cRect.left,
          overflow: document.documentElement.scrollWidth - window.innerWidth
        }
      })()
    JS
    assert_equal "rgba(0, 0, 0, 0)", check["bg"]
    assert_equal "0px", check["border"]
    assert_equal "0px", check["padding"]
    assert_equal "rgba(0, 0, 0, 0)", check["listBg"]
    assert_equal "0px", check["listBorder"]
    assert_operator check["handleRight"], :<=, check["checkLeft"] + 1
    assert_operator check["overflow"], :<=, 1
  ensure
    page.driver.browser.manage.window.resize_to(1400, 1400)
  end

  test "bulk Clear due date asks before clearing selected to-dos" do
    sign_in members(:person)
    todo = todos(:nails)
    todo.update!(due_on: Date.new(2026, 12, 24))
    visit project_todo_list_path(@alpha, @punch)

    click_on "Select"
    within("##{ActionView::RecordIdentifier.dom_id(todo)}") { find("input.bulk-select__box").check }

    dismiss_question("Clear the due date on the selected to-dos?") { click_on "Clear due date" }
    assert_equal Date.new(2026, 12, 24), todo.reload.due_on

    accept_question("Clear the due date on the selected to-dos?") { click_on "Clear due date" }
    assert_text "1 to-do updated."
    assert_nil todo.reload.due_on
  end
end
