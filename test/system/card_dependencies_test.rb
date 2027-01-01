require "application_system_test_case"

class CardDependenciesTest < ApplicationSystemTestCase
  setup do
    @project = projects(:alpha)
    @board = boards(:alpha_board)
    @pat = members(:person)
    @walls = cards(:frame_walls)
    @doors = cards(:hang_doors)
  end

  test "a delayed drawer save follows Back to the restored board" do
    open_drawer_with_slow_saves(send_after: 1500)
    within("#card-drawer") { select "High", from: "Priority" }
    page.go_back
    assert_no_selector "#card-drawer"
    assert_selector "#card_#{@doors.id} .priority-meta", text: "High"
  end

  test "a cut off drawer save follows Back to the restored board" do
    open_drawer_with_slow_saves(send_after: 2000, only_first: true)
    within("#card-drawer") do
      select "High", from: "Priority"
      select "Done", from: "Column"
    end
    assert_selector "#column_#{columns(:alpha_done).id} #card_#{@doors.id}"
    page.go_back
    assert_no_selector "#card-drawer"
    assert_selector "#card_#{@doors.id} .priority-meta", text: "High"
  end

  test "offline Back leaves the open drawer and its draft in place" do
    open_drawer_with_slow_saves
    find("#new_step_title").send_keys("Half a step")
    page.execute_script(<<~JS)
      Object.defineProperty(navigator, "onLine", { get: () => false })
      window.fetch = () => Promise.reject(new TypeError("Failed to fetch"))
      window.addEventListener("popstate", () => window.wentBack = true, { once: true })
    JS
    page.go_back
    assert_selector "#card-drawer #new_step_title" do |input|
      input.value == "Half a step" && page.evaluate_script("window.wentBack")
    end
    assert_current_path project_board_path(@project, @board, card: @doors.id)
    assert_no_selector "html[aria-busy]", visible: :all
  end

  test "Back keeps a drawer draft when the network fails before the browser reports it offline" do
    open_drawer_with_slow_saves
    find("#new_step_title").send_keys("Half a step")
    hold_board_request
    page.go_back
    assert_no_selector "#card-drawer"
    page.execute_script("window.failBack()")
    assert_selector "body[data-back=done] #card-drawer #new_step_title" do |input|
      input.value == "Half a step"
    end
    assert_current_path project_board_path(@project, @board, card: @doors.id)
    assert_no_selector "html[aria-busy]", visible: :all
    assert_failed_fetches 1
  end

  test "offline Back after closing the drawer keeps the board on screen" do
    open_drawer_with_slow_saves
    page.execute_script(<<~JS)
      Object.defineProperty(navigator, "onLine", { get: () => false })
      // The drawer closes over a card's link, which Turbo may fetch ahead as the pointer is on it.
      window.fetch = (input) => (input.url || input).includes("/cards/") ? new Promise(() => {}) : Promise.reject(new TypeError("Failed to fetch"))
      document.addEventListener("turbo:load", () => document.body.dataset.back = "done", { once: true })
    JS
    find("#card-drawer").send_keys(:escape)
    assert_no_selector "#card-drawer"
    page.go_back
    assert_selector "body[data-back=done] #card_#{@doors.id}"
    assert_no_selector "#card-drawer"
    assert_current_path project_board_path(@project, @board)
    assert_no_selector "html[aria-busy]", visible: :all
    assert_failed_fetches 1
  end

  test "a save landing during a failed Back keeps the page and draft through a failed refresh" do
    open_drawer_with_slow_saves
    page.execute_script(<<~JS)
      Object.defineProperty(navigator, "onLine", { get: () => true })
      const send = window.fetch
      document.addEventListener("cairn:drawer-saved", () => document.body.dataset.saved = "yes")
      document.addEventListener("turbo:load", () => document.body.dataset.loads = Number(document.body.dataset.loads || 0) + 1)
      const refresh = Turbo.session.refresh.bind(Turbo.session)
      window.refreshes = 0
      Turbo.session.refresh = (...args) => { window.refreshes++; refresh(...args) }
      window.fetch = async (input, options) => {
        if (/post|patch/i.test(options?.method)) {
          await new Promise(done => window.finishSave = done)
        } else if (new URL(input.url || input, location.href).pathname === location.pathname) {
          if (!window.failBack) return new Promise((resolve, reject) => {
            window.failBack = () => reject(new TypeError("Failed to fetch"))
          })
          throw new TypeError("Failed to fetch")
        }
        return send(input, options)
      }
      window.reconnect = () => { window.fetch = send; window.dispatchEvent(new Event("online")) }
    JS
    within("#card-drawer") { select "High", from: "Priority" }
    find("#new_step_title").send_keys("Half a step")
    page.go_back
    assert_no_selector "#card-drawer"
    page.execute_script("window.finishSave()")
    assert_selector "body[data-saved=yes]"
    page.execute_script("window.failBack()")
    assert_selector "body[data-loads='1'] #card-drawer #new_step_title" do |input|
      input.value == "Half a step"
    end
    # Let the load handler run its queued work before checking for a retry.
    assert_equal 0, page.evaluate_async_script("const done = arguments[0]; setTimeout(() => done(window.refreshes))")
    page.execute_script("window.dispatchEvent(new Event('online'))")
    assert_selector "body[data-loads='2'] #card-drawer #new_step_title" do |input|
      input.value == "Half a step"
    end
    assert_equal 1, page.evaluate_async_script("const done = arguments[0]; setTimeout(() => done(window.refreshes))")
    page.execute_script("window.reconnect()")
    assert_selector "#card_#{@doors.id} .priority-meta", text: "High"
    assert_field "new_step_title", with: "Half a step"
    assert_failed_fetches 2
  end

  test "offline Back from a refreshed Table keeps the address of the displayed view" do
    sign_in @pat
    visit project_board_path(@project, @board)
    within(".board-views") { click_on "Table" }
    assert_selector "#row_card_#{@doors.id}"
    assert_selector "main turbo-cable-stream-source[connected]", visible: :all
    @doors.revise(by: members(:owner), title: "Hang the porch door")
    assert_selector "#row_card_#{@doors.id}", text: "Hang the porch door"
    page.execute_script(<<~JS)
      Object.defineProperty(navigator, "onLine", { configurable: true, get: () => false })
      window.send = window.fetch
      window.fetch = () => Promise.reject(new TypeError("Failed to fetch"))
      document.addEventListener("turbo:load", () => document.body.dataset.back = "done", { once: true })
    JS
    page.go_back
    assert_selector "body[data-back=done] #row_card_#{@doors.id}"
    assert_current_path project_board_path(@project, @board, view: "table")
    page.execute_script(<<~JS)
      delete navigator.onLine
      window.fetch = window.send
      document.addEventListener("turbo:morph", () => document.body.dataset.synced = "yes", { once: true })
      window.dispatchEvent(new Event("online"))
    JS
    assert_selector "body[data-synced=yes] #row_card_#{@doors.id}"
    assert_current_path project_board_path(@project, @board, view: "table")
    assert_failed_fetches 1
  end

  test "failed Back catches up without an online event and keeps the draft" do
    open_drawer_with_slow_saves
    find("#new_step_title").send_keys("Half a step")
    # Change a different card without broadcasting another refresh.
    @walls.update_columns(title: "Frame the north walls")
    hold_board_request
    page.go_back
    assert_no_selector "#card-drawer"
    page.execute_script("window.failBack()")
    assert_selector "body[data-back=done] #card-drawer"
    assert_selector "#card_#{@walls.id}", text: "Frame the north walls"
    assert_field "new_step_title", with: "Half a step"
    assert_failed_fetches 1
  end

  test "a server error on Back keeps the drawer draft until the board catches up" do
    open_drawer_with_slow_saves
    find("#new_step_title").send_keys("Half a step")
    @walls.update_columns(title: "Frame the north walls")
    answer_board_requests_with 503
    page.go_back
    assert_selector "body[data-board-errors='1'] #card-drawer"
    assert_selector "#card_#{@walls.id}", text: "Frame the north walls"
    assert_field "new_step_title", with: "Half a step"
    assert_current_path project_board_path(@project, @board, card: @doors.id)
    assert_no_selector "html[aria-busy]", visible: :all
  end

  test "two bad gateway replies during retries keep the draft and the board catches up" do
    open_drawer_with_slow_saves
    find("#new_step_title").send_keys("Half a step")
    @walls.update_columns(title: "Frame the north walls")
    hold_board_request
    page.go_back
    assert_selector "body[data-board-request=waiting]"
    answer_board_requests_with 502, 502
    page.execute_script("window.failBack()")
    assert_selector "body[data-back=done] #card-drawer"
    assert_selector "body[data-board-errors='2'] #card-drawer"
    assert_field "new_step_title", with: "Half a step"
    assert_selector "#card_#{@walls.id}", text: "Frame the north walls"
    assert_field "new_step_title", with: "Half a step"
    assert_no_selector "html[aria-busy]", visible: :all
    assert_failed_fetches 1
  end

  test "a failed live refresh without a drawer catches up without an online event" do
    sign_in @pat
    visit project_board_path(@project, @board)
    @walls.update_columns(title: "Frame the north walls")
    hold_board_request
    page.execute_script("Turbo.session.refresh(document.baseURI)")
    assert_selector "body[data-board-request=waiting]"
    page.execute_script("window.failBack()")
    assert_selector "body[data-back=done]"
    assert_selector "#card_#{@walls.id}", text: "Frame the north walls"
    assert_no_selector "#card-drawer"
    assert_failed_fetches 1
  end

  [ "", "Fit a latch" ].each do |draft|
    test "a step saved while Back waits leaves #{draft.empty? ? 'an empty field' : 'the next step draft'}" do
      open_drawer_with_slow_saves
      hold_drawer_save
      find("#new_step_title").send_keys("Fit a handle")
      find("#new_step_due_on").set(Date.new(2027, 1, 5))
      find("#new_step_title").send_keys(:enter)
      assert_selector "body[data-save=waiting]"
      fill_in "New step", with: draft if draft.present?
      hold_board_request
      page.go_back
      assert_no_selector "#card-drawer"
      page.execute_script("window.finishSave()")
      assert_selector "body[data-save=done]"
      page.execute_script("window.failBack()")
      assert_selector "body[data-back=done] #card-drawer"
      assert_field "new_step_title", with: draft
      assert_selector "#card-drawer .step__title", text: "Fit a handle", count: 1
      assert_field "new_step_title", with: draft
      assert_field "new_step_due_on", with: draft.empty? ? "" : "2027-01-05", visible: :all
      assert_equal 1, @doors.steps.where(title: "Fit a handle").count
      assert_failed_fetches 1
    end
  end

  test "a save arriving after failed Back keeps the next draft" do
    open_drawer_with_slow_saves
    hold_drawer_save
    within("#card-drawer") { select "High", from: "Priority" }
    assert_selector "body[data-save=waiting]"
    find("#new_step_title").send_keys("Half a step")
    hold_board_request
    page.go_back
    assert_no_selector "#card-drawer"
    page.execute_script("window.failBack()")
    assert_selector "body[data-back=done] #card-drawer"
    page.execute_script("window.finishSave()")
    assert_selector "body[data-save=done]"
    assert_selector "#card_#{@doors.id} .priority-meta", text: "High"
    assert_field "new_step_title", with: "Half a step"
    assert_failed_fetches 1
  end

  test "the drawer finishing loading leaves the cursor in a field already in use" do
    sign_in @pat
    visit project_board_path(@project, @board)
    page.execute_script(<<~JS)
      const frame = document.getElementById("card_drawer")
      frame.addEventListener("turbo:frame-render", () => frame.querySelector("#new_step_title").focus(), { once: true })
    JS
    open_and_load "Hang the doors"
    assert_selector "#new_step_title:focus"
  end

  # Turbo cancels the card before when another is asked for, unless it was asked
  # for while the drawer was still being drawn, as is easy on a slow computer.
  test "an earlier card's late answer leaves the card moved on to, and what is typed in it" do
    footing = cards(:pour_footing)
    footing.update!(column: columns(:alpha_todo), position: 2)
    sign_in @pat
    [ "a card", "an error page", "a page without a card" ].product([ true, false ]).each do |answer, drawing|
      visit project_board_path(@project, @board)
      hold_drawing_and_card @doors, answer
      if drawing
        page.execute_script("window.holdDrawing()")
        click_on "Frame the walls"
        within("#card-drawer") { assert_selector "h1", text: "Frame the walls" }
      else
        open_and_load "Frame the walls"
      end
      find("#card-drawer").send_keys("j")
      assert_selector "body[data-card=waiting]"
      if drawing
        page.execute_script("window.finishDrawing()")
        assert_selector "body[data-drawing=done]"
      end
      find("#card-drawer").send_keys("j")
      assert_selector "#card-drawer:not([aria-busy]) h1", text: "Pour the footing"
      assert_equal !drawing, page.evaluate_script("window.cardCancelled()"), "whether the card before was cancelled"
      find("#new_step_title").send_keys("Half a")

      page.execute_script("window.sendCard()")
      assert_selector "body[data-card=answered]" if drawing
      sleep 0.2
      find("#new_step_title:focus").send_keys(" step")
      assert_field "new_step_title", with: "Half a step"
      assert_selector "#card-drawer:not([aria-busy]) h1", text: "Pour the footing"
      assert_current_path project_board_path(@project, @board, card: footing.id)

      # The drawer still follows changes to the card it shows.
      title = "Pour the footing #{answer} #{drawing}"
      footing.revise(by: members(:owner), title: title)
      assert_selector "#card-drawer h1", text: title
      assert_field "new_step_title", with: "Half a step"
      footing.revise(by: members(:owner), title: "Pour the footing")
      assert_selector "#card-drawer h1", exact_text: "Pour the footing"
      assert_empty browser_console_log.map(&:message).grep(/Uncaught/)
    end
  end

  test "the drawer waits for the card moved on to when an earlier one answers first" do
    footing = cards(:pour_footing)
    footing.update!(column: columns(:alpha_todo), position: 2)
    sign_in @pat
    visit project_board_path(@project, @board)
    hold_drawing_and_card @doors, "a card"
    page.execute_script("window.holdDrawing()")
    click_on "Frame the walls"
    within("#card-drawer") { assert_selector "h1", text: "Frame the walls" }
    find("#card-drawer").send_keys("j")
    assert_selector "body[data-card=waiting]"
    page.execute_script("window.finishDrawing()")
    assert_selector "body[data-drawing=done]"
    page.execute_script(<<~JS, project_card_path(@project, footing))
      const path = arguments[0], send = window.fetch
      window.fetch = async (input, options) => {
        if (new URL(input.url || input, location.href).pathname === path) await new Promise((done) => window.sendNext = done)
        return send(input, options)
      }
    JS
    find("#card-drawer").send_keys("j")
    page.execute_script("window.sendCard()")
    assert_selector "body[data-card=answered]"
    assert_selector "#card-drawer[aria-busy] h1", text: "Frame the walls"
    page.execute_script("window.sendNext()")
    assert_selector "#card-drawer:not([aria-busy]) h1", text: "Pour the footing"
  end

  test "a slow save's answer leaves the card moved on to" do
    open_drawer_with_slow_saves(answer_after: 1000)
    within("#card-drawer") { select "High", from: "Priority" }
    page.execute_script("document.activeElement.blur()")
    find("#card-drawer").send_keys("k")
    assert_selector "#card-drawer:not([aria-busy]) h1", text: "Frame the walls"
    find("#new_step_title").send_keys("Half a step")
    assert_selector "#card_#{@doors.id} .priority-meta", text: "High", visible: :all
    sleep 1.5
    assert_selector "#card-drawer h1", text: "Frame the walls"
    assert_field "new_step_title", with: "Half a step"
  end

  test "Forward during a pending Back keeps the draft when the restore fails" do
    sign_in @pat
    visit project_board_path(@project, @board)
    click_on "Hang the doors"
    find("#new_step_title").send_keys("Half a step")
    hold_board_request
    page.go_back
    assert_selector "body[data-board-request=waiting]"
    assert_no_selector "#card-drawer"
    assert_field "new_step_title", with: "Half a step", visible: :all
    @walls.update_columns(title: "Frame the north walls")

    # Fail the real Forward request. The next board retry should succeed.
    browser = page.driver.browser
    browser.execute_cdp("Network.enable")
    begin
      browser.execute_cdp("Network.setBlockedURLs", urls: [ "*#{project_board_path(@project, @board, card: @doors.id)}" ])
      page.go_forward
      assert_field "new_step_title", with: "Half a step"
      assert_selector "#card_#{@walls.id}", text: "Frame the walls"
    ensure
      browser.execute_cdp("Network.setBlockedURLs", urls: [])
      browser.execute_cdp("Network.disable")
    end
    assert_current_path project_board_path(@project, @board, card: @doors.id)
    assert_selector "#card_#{@walls.id}", text: "Frame the north walls"
    assert_field "new_step_title", with: "Half a step"
  end

  test "Forward during a pending Back keeps a draft typed before the drawer finishes loading" do
    sign_in @pat
    visit project_board_path(@project, @board)
    hold_board_request
    # The form is usable before Turbo fires frame-load. Type and go Back
    # as soon as it appears, while the board restore will still be pending.
    page.execute_script(<<~JS)
      const frame = document.getElementById("card_drawer")
      new MutationObserver((changes, observer) => {
        const input = frame.querySelector("#new_step_title")
        if (!input) return
        observer.disconnect()
        input.focus()
        input.value = "Half a step"
        history.back()
      }).observe(frame, { childList: true })
    JS
    click_on "Hang the doors"
    assert_selector "body[data-board-request=waiting]"
    assert_no_selector "#card-drawer"
    assert_field "new_step_title", with: "Half a step", visible: :all
    page.go_forward
    assert_current_path project_board_path(@project, @board, card: @doors.id)
    assert_field "new_step_title", with: "Half a step"
  end

  # As on a slow computer: Turbo waits for the page to be drawn twice more after
  # the card is in, and Forward has shown the board and the card by then.
  test "Back and Forward before the card's load is over keeps the draft, and the card still follows changes" do
    sign_in @pat
    visit project_board_path(@project, @board)
    hold_board_request
    page.execute_script(<<~JS)
      const frame = document.getElementById("card_drawer")
      const draw = window.requestAnimationFrame.bind(window)
      let loading = 0
      const loads = (change) => document.body.dataset.loading = loading += change
      let held = null
      window.requestAnimationFrame = (done) => held ? held.push(done) : draw(done)
      frame.addEventListener("turbo:before-fetch-request", () => loads(1))
      frame.addEventListener("turbo:frame-load", () => loads(-1))
      frame.addEventListener("turbo:before-frame-render", ({ detail }) => { // from the draw itself, before Turbo waits for a repaint
        const render = detail.render
        detail.render = (...page) => {
          held = []
          return render(...page)
        }
      }, { once: true })
      new MutationObserver((changes, observer) => {
        const input = frame.querySelector("#new_step_title")
        if (!input) return
        observer.disconnect()
        input.focus()
        input.value = "Half a step"
        history.back()
      }).observe(frame, { childList: true })
      window.drawAgain = () => {
        const card = held
        held = null
        return () => card.forEach(draw)
      }
    JS
    click_on "Hang the doors"
    assert_selector "body[data-board-request=waiting]"
    assert_no_selector "#card-drawer"
    @doors.update_columns(title: "Hang the front doors")
    page.execute_script(<<~JS)
      const finishCard = window.drawAgain()
      document.addEventListener("turbo:load", () => {
        document.body.dataset.forward = "shown"
        finishCard()
      }, { once: true })
      history.forward()
    JS
    assert_selector "body[data-forward=shown][data-loading='0'] #card-drawer h1", text: "Hang the front doors"
    assert_field "new_step_title", with: "Half a step"

    assert_selector "main turbo-cable-stream-source[connected]", visible: :all
    @doors.reload.revise(by: members(:owner), title: "Hang the porch doors")
    assert_selector "#card-drawer h1", text: "Hang the porch doors"
    assert_field "new_step_title", with: "Half a step"
  end

  # Turbo writes a refresh's address when its answer is drawn. Someone may have
  # gone on to another card since it was asked for.
  { "a save" => true, "someone else's change" => false }.each do |cause, own|
    test "a refresh after #{cause} leaves the address of what was opened or closed meanwhile" do
      columns(:alpha_todo).add_card(by: @pat, title: "Trim the attic")
      sign_in @pat
      close = -> { find("#card-drawer").send_keys(:escape) || assert_no_selector("#card-drawer") }
      {
        "j" => [ "Trim the attic", nil, -> { find("#card-drawer").send_keys("j") } ],
        "k" => [ "Frame the walls", nil, -> { find("#card-drawer").send_keys("k") } ],
        "closed" => [ nil, nil, close ],
        "another one clicked" => [ "Trim the attic", nil, -> { close.call; click_on "Trim the attic" } ],
        "filtered" => [ nil, "doors", -> { close.call; find("input[aria-label='Filter cards']").set("doors") } ]
      }.to_a.product([ true, false ]).each do |(way, (shown, filter, go)), during|
        visit project_board_path(@project, @board)
        assert_selector "main turbo-cable-stream-source[connected]", visible: :all
        open_and_load "Hang the doors"
        hold_board_request
        if own
          find_field("Priority").select(cards(:hang_doors).reload.priority == "high" ? "Low" : "High")
          page.execute_script("document.activeElement.blur()")
        else
          @walls.reload.revise(by: members(:owner), description: "<p>#{way} #{during}</p>")
        end
        assert_selector "body[data-board-request=waiting]"
        finish = -> { page.execute_script("window.finishBack()") || assert_selector("body[data-back=done]") }
        finish.call unless during
        instance_exec(&go)
        address = project_board_path(@project, @board, { q: filter, card: shown && Card.find_by!(title: shown).id }.compact)
        assert_current_path address
        assert_selector "#card-drawer:not([aria-busy]) h1", text: shown if shown
        finish.call if during
        assert_no_selector "html[aria-busy]", visible: :all

        [ -> { }, -> { page.refresh } ].each do |again|
          again.call
          assert_selector ".page-heading h1", text: "Build Board"
          shown ? assert_selector("#card-drawer h1", text: shown) : assert_no_selector("#card-drawer")
          assert_current_path address
        end
      end
    end
  end

  # What Turbo keeps for Back is the board as it was drawn, under the address it had by then.
  test "Back from another page brings the board as it was, whatever changed more than once during a refresh" do
    columns(:alpha_todo).add_card(by: @pat, title: "Trim the doors")
    sign_in @pat
    press = ->(key) { find("#card-drawer").send_keys(key) }
    filter = -> { find("input[aria-label='Filter cards']").set("doors") }
    {
      "closed" => [ nil, nil, -> { press.call(:escape) } ],
      "closed and filtered" => [ nil, "doors", -> { press.call(:escape); assert_no_selector("#card-drawer"); filter.call } ],
      "j, j" => [ "Trim the doors", nil, -> { press.call("j"); assert_selector("#card-drawer h1", text: "Hang the doors"); press.call("j") } ],
      "j, closed" => [ nil, nil, -> { press.call("j"); assert_selector("#card-drawer h1", text: "Hang the doors"); press.call(:escape) } ],
      "filtered, another one, j" => [ "Trim the doors", "doors", -> { press.call(:escape); assert_no_selector("#card-drawer"); filter.call; click_on("Hang the doors"); assert_selector("#card-drawer h1", text: "Hang the doors"); press.call("j") } ]
    }.each do |way, (shown, filtered, go)|
      visit project_board_path(@project, @board)
      open_and_load "Frame the walls"
      hold_board_request
      page.execute_script("Turbo.session.refresh(document.baseURI)")
      assert_selector "body[data-board-request=waiting]"
      instance_exec(&go)
      as_left = lambda do
        shown ? assert_selector("#card-drawer:not([aria-busy]) h1", text: shown) : assert_no_selector("#card-drawer")
        assert_equal filtered.to_s, find("input[aria-label='Filter cards']", visible: :all).value, way
        address = URI(page.current_url)
        assert_equal project_board_path(@project, @board), address.path, way
        assert_equal({ "q" => filtered, "card" => shown && Card.find_by!(title: shown).id.to_s }.compact, Rack::Utils.parse_query(address.query), way)
        assert_selector ".card-tile", count: filtered ? 2 : 4
      end
      as_left.call
      page.execute_script("window.finishBack()")
      assert_selector "body[data-back=done]"
      as_left.call
      page.execute_script("Turbo.visit(arguments[0])", project_card_path(@project, @walls))
      assert_current_path project_card_path(@project, @walls)
      page.go_back
      assert_selector ".page-heading h1", text: "Build Board"
      assert_no_selector "html[aria-busy]", visible: :all
      as_left.call
    end
  end

  test "a refresh that fails after the card was changed keeps the card on screen and its address, and catches up" do
    sign_in @pat
    visit project_board_path(@project, @board)
    open_and_load "Frame the walls"
    page.execute_script(<<~JS)
      const send = window.fetch
      window.fetch = async (input, options) => {
        const url = new URL(input.url || input, location.href)
        if (url.pathname !== location.pathname) return send(input, options)
        window.fetch = send
        document.body.dataset.boardRequest = "waiting"
        await new Promise((done) => window.fail = done)
        const page = new Response("<html><body><h1>Bad gateway</h1></body></html>", { status: 502, headers: { "Content-Type": "text/html" } })
        return Object.defineProperty(page, "url", { value: url.href })
      }
      Turbo.session.refresh(document.baseURI)
    JS
    assert_selector "body[data-board-request=waiting]"
    find("#card-drawer").send_keys("j")
    assert_selector "#card-drawer:not([aria-busy]) h1", text: "Hang the doors"
    @walls.update_columns(title: "Frame the north walls")
    page.execute_script("window.fail()")
    assert_selector "#card_#{@walls.id}", text: "Frame the north walls", wait: 15
    assert_selector "#card-drawer h1", text: "Hang the doors"
    assert_current_path project_board_path(@project, @board, card: @doors.id)
  end

  test "the board's address still follows a visit, a form and a refresh that is sent on elsewhere" do
    sign_in @pat
    visit project_board_path(@project, @board, q: "doors")
    open_and_load "Hang the doors"
    page.execute_script("Turbo.visit(arguments[0], { action: 'replace' })", project_board_path(@project, @board, q: "walls"))
    assert_current_path project_board_path(@project, @board, q: "walls")
    assert_no_selector "html[aria-busy]", visible: :all

    page.execute_script("Turbo.visit(location.href + '#main', { action: 'replace' })")
    assert_no_selector "html[aria-busy]", visible: :all
    assert_equal "#main", page.evaluate_script("location.hash")
    visit project_board_path(@project, @board, q: "doors")
    find("summary[aria-label='Column actions for To do'], summary[aria-label*='To do']", match: :first).click
    fill_in "Name", with: "Up next", match: :first
    click_on "Rename column", match: :first
    assert_selector ".board-column h2", text: "Up next"
    assert_current_path project_board_path(@project, @board)

    open_and_load "Hang the doors"
    hold_board_request
    @pat.sessions.destroy_all
    page.execute_script("Turbo.session.refresh(document.baseURI)")
    assert_selector "body[data-board-request=waiting]"
    find("#card-drawer").send_keys(:escape)
    page.execute_script("window.finishBack()")
    assert_current_path new_session_path
  end

  test "the board comes back as it was left after a refresh, with the card moved on to, the scroll and the draft" do
    12.times { |n| columns(:alpha_todo).add_card(by: @pat, title: "Room #{n}") }
    sign_in @pat
    page.current_window.resize_to(700, 600) # where the page scrolls, not its columns
    visit project_board_path(@project, @board)
    open_and_load "Frame the walls"
    page.execute_script("window.scrollTo(0, 100)")
    hold_board_request
    page.execute_script("Turbo.session.refresh(document.baseURI)")
    assert_selector "body[data-board-request=waiting]"
    find("#card-drawer").send_keys("j")
    assert_selector "#card-drawer:not([aria-busy]) h1", text: "Hang the doors"
    page.execute_script("window.finishBack()")
    assert_selector "body[data-back=done]"
    assert_equal 100, page.evaluate_script("window.scrollY")

    page.execute_script("document.querySelector('#new_step_title').value = 'Half a step'")
    page.go_back
    assert_no_selector "#card-drawer"
    page.go_forward
    assert_current_path project_board_path(@project, @board, card: @doors.id)
    assert_field "new_step_title", with: "Half a step"

    page.execute_script("window.scrollTo(0, 100)")
    page.execute_script("Turbo.visit(arguments[0])", project_card_path(@project, @walls))
    assert_current_path project_card_path(@project, @walls)
    page.go_back
    assert_selector "#card-drawer h1", text: "Hang the doors"
    assert_current_path project_board_path(@project, @board, card: @doors.id)
    assert_equal 100, page.evaluate_script("window.scrollY")
  end

  test "a late scroll event during Back does not overwrite the board's saved scroll" do
    12.times { |n| columns(:alpha_todo).add_card(by: @pat, title: "Room #{n}") }
    sign_in @pat
    page.current_window.resize_to(700, 600)
    visit project_board_path(@project, @board)
    assert_selector "h1", text: @board.name
    assert_real_page
    page.execute_script("window.scrollTo(0, 100)")
    assert_equal 100, page.evaluate_script("window.scrollY")

    complete_turbo_navigation(project_card_path(@project, @walls)) do
      page.execute_script("Turbo.visit(arguments[0])", project_card_path(@project, @walls))
    end
    assert_selector "h1", text: @walls.title
    # Deliver the departing page's scroll event (y = 0) in the gap between
    # turbo:visit (restore) and turbo:render, when history has switched back.
    page.execute_script(<<~JS)
      document.addEventListener("turbo:visit", (event) => {
        if (event.detail.action === "restore") {
          // Unrelated fetch errors (frame, prefetch link, stream, form) in the
          // restore gap must not release the guard for the restore visit.
          for (const tag of ["turbo-frame", "a", "turbo-stream", "form"]) {
            const el = document.createElement(tag)
            if (tag === "turbo-stream") el.setAttribute("action", "refresh")
            document.body.appendChild(el)
            el.dispatchEvent(new CustomEvent("turbo:fetch-request-error", { bubbles: true, detail: { error: new Error(`${tag} failed`) } }))
          }
          window.dispatchEvent(new Event("scroll"))
        }
      }, { once: true })
      // A late scroll event arriving at turbo:render (before Turbo's performScroll)
      // must also be ignored until turbo:load.
      document.addEventListener("turbo:render", () => {
        window.dispatchEvent(new Event("scroll"))
      }, { once: true })
    JS
    complete_turbo_navigation(project_board_path(@project, @board)) { page.go_back }
    assert_selector "h1", text: @board.name
    assert_equal 100, page.evaluate_script("window.scrollY")
  end

  test "the board keeps its scroll after a refresh when leaving without scrolling again" do
    12.times { |n| columns(:alpha_todo).add_card(by: @pat, title: "Room #{n}") }
    sign_in @pat
    page.current_window.resize_to(700, 600)
    visit project_board_path(@project, @board)
    assert_selector "h1", text: @board.name
    assert_real_page
    page.execute_script("window.scrollTo(0, 100)")
    assert_equal 100, page.evaluate_script("window.scrollY")

    page.execute_script(<<~JS)
      window.__refresh = {
        beforeUrl: location.href,
        beforeId: Turbo.session.history.restorationIdentifier,
        renderMethod: null,
        loadUrl: null,
        afterId: null,
        done: false
      }
      document.addEventListener("turbo:render", (event) => {
        window.__refresh.renderMethod = event.detail.renderMethod
      }, { once: true })
      document.addEventListener("turbo:load", (event) => {
        window.__refresh.loadUrl = event.detail.url
        window.__refresh.afterId = Turbo.session.history.restorationIdentifier
        window.__refresh.done = true
      }, { once: true })
      Turbo.session.refresh(document.baseURI)
    JS
    page.document.synchronize { raise Capybara::ExpectationNotMet, "not refreshed" unless page.evaluate_script("window.__refresh.done") }
    refresh = page.evaluate_script("window.__refresh")
    assert_equal "morph", refresh["renderMethod"]
    assert_equal refresh["beforeUrl"], refresh["loadUrl"]
    refute_equal refresh["beforeId"], refresh["afterId"]
    assert_equal 100, page.evaluate_script("window.scrollY")

    complete_turbo_navigation(project_card_path(@project, @walls)) do
      page.execute_script("Turbo.visit(arguments[0])", project_card_path(@project, @walls))
    end
    assert_selector "h1", text: @walls.title
    complete_turbo_navigation(project_board_path(@project, @board)) { page.go_back }
    assert_selector "h1", text: @board.name
    assert_equal 100, page.evaluate_script("window.scrollY")

    # Forward also keeps its scroll.
    complete_turbo_navigation(project_card_path(@project, @walls)) { page.go_forward }
    assert_selector "h1", text: @walls.title
    page.execute_script("window.scrollTo(0, 120)")
    assert_equal 120, page.evaluate_script("window.scrollY")
    complete_turbo_navigation(project_board_path(@project, @board)) { page.go_back }
    assert_selector "h1", text: @board.name
    assert_equal 100, page.evaluate_script("window.scrollY")
    complete_turbo_navigation(project_card_path(@project, @walls)) { page.go_forward }
    assert_selector "h1", text: @walls.title
    assert_equal 120, page.evaluate_script("window.scrollY")

    # An error page (404 rendered via renderError) followed by Back returns cleanly
    # and leaves scroll recording working for a subsequent round-trip.
    complete_turbo_navigation(project_board_path(@project, @board)) { page.go_back }
    assert_selector "h1", text: @board.name
    assert_equal 100, page.evaluate_script("window.scrollY")
    page.execute_script(<<~JS, project_card_path(@project, 999_999_999))
      window.__errorRendered = false
      document.addEventListener("turbo:render", () => { window.__errorRendered = true }, { once: true })
      Turbo.visit(arguments[0])
    JS
    page.document.synchronize { raise Capybara::ExpectationNotMet, "error page not rendered" unless page.evaluate_script("window.__errorRendered") }
    assert_current_path project_card_path(@project, 999_999_999)
    page.go_back
    assert_selector "h1", text: @board.name
    assert_current_path project_board_path(@project, @board)
    assert_real_page

    page.execute_script("window.scrollTo(0, 110)")
    assert_equal 110, page.evaluate_script("window.scrollY")
    complete_turbo_navigation(project_card_path(@project, @walls)) do
      page.execute_script("Turbo.visit(arguments[0])", project_card_path(@project, @walls))
    end
    assert_selector "h1", text: @walls.title
    complete_turbo_navigation(project_board_path(@project, @board)) { page.go_back }
    assert_selector "h1", text: @board.name
    assert_equal 110, page.evaluate_script("window.scrollY")

    # Back to a board that has become genuinely shorter clamps cleanly to min(savedY, maxY).
    normal_max_y = page.evaluate_script("Math.max(0, document.documentElement.scrollHeight - window.innerHeight)")
    assert_operator normal_max_y, :>, 0
    page.execute_script(<<~JS)
      const spacer = document.createElement("div")
      spacer.id = "test-clamp-spacer"
      spacer.style.height = "600px"
      document.body.appendChild(spacer)
    JS
    tall_max_y = page.evaluate_script("Math.max(0, document.documentElement.scrollHeight - window.innerHeight)")
    page.execute_script("window.scrollTo(0, arguments[0])", tall_max_y)
    saved_y = page.evaluate_script("window.scrollY")
    assert_operator saved_y, :>, normal_max_y

    complete_turbo_navigation(project_card_path(@project, @walls)) do
      page.execute_script("Turbo.visit(arguments[0])", project_card_path(@project, @walls))
    end
    assert_selector "h1", text: @walls.title
    page.execute_script("Turbo.cache.clear()")
    complete_turbo_navigation(project_board_path(@project, @board)) { page.go_back }
    assert_selector "h1", text: @board.name
    assert_no_selector "#test-clamp-spacer", visible: :all
    short_max_y = page.evaluate_script("Math.max(0, document.documentElement.scrollHeight - window.innerHeight)")
    assert_operator short_max_y, :>, 0
    assert_operator short_max_y, :<, saved_y
    assert_equal [ saved_y, short_max_y ].min, page.evaluate_script("window.scrollY")
  end

  test "a cancelled restore and a second Back in the gap do not lock scroll recording" do
    12.times { |n| columns(:alpha_todo).add_card(by: @pat, title: "Room #{n}") }
    sign_in @pat
    page.current_window.resize_to(700, 600)
    visit project_board_path(@project, @board)
    assert_selector "h1", text: @board.name
    assert_real_page

    # Verify Turbo still exposes the scroll-history internals our guard relies on,
    # and cancel a restore visit before it finishes so real scrolls afterward still record.
    assert_equal "string", page.evaluate_script("typeof Turbo.session.history.restorationIdentifier")
    complete_turbo_navigation(project_card_path(@project, @walls)) do
      page.execute_script("Turbo.visit(arguments[0])", project_card_path(@project, @walls))
    end
    assert_selector "h1", text: @walls.title
    page.execute_script(<<~JS)
      window.visitStates = []
      window.__restoreCanceled = false
      document.addEventListener("turbo:visit", (event) => {
        if (event.detail.action === "restore") {
          const visit = Turbo.session.navigator.currentVisit
          window.visitStates.push(visit?.state, visit?.action)
          visit?.cancel()
          window.visitStates.push(visit?.state)
          window.__restoreCanceled = true
        }
      }, { once: true })
      history.back()
    JS
    page.document.synchronize do
      ready = page.evaluate_script("window.__restoreCanceled && Turbo.session.navigator.currentVisit?.state !== 'started'")
      raise Capybara::ExpectationNotMet, "restore not canceled" unless ready
    end
    assert_equal %w[ started restore canceled ], page.evaluate_script("window.visitStates")
    page.execute_script("document.body.style.minHeight = '2000px'; window.scrollTo(0, 60); window.dispatchEvent(new Event('scroll'))")
    assert_equal 60, page.evaluate_script("Turbo.session.history.restorationData[Turbo.session.history.restorationIdentifier]?.scrollPosition?.y")

    # A second Back in the restore gap also leaves scroll recording unlocked once both restores settle on the board.
    visit project_board_path(@project, @board)
    assert_selector "h1", text: @board.name
    assert_real_page
    complete_turbo_navigation(project_card_path(@project, @walls)) do
      page.execute_script("Turbo.visit(arguments[0])", project_card_path(@project, @walls))
    end
    assert_selector "h1", text: @walls.title
    complete_turbo_navigation(project_card_path(@project, @doors)) do
      page.execute_script("Turbo.visit(arguments[0])", project_card_path(@project, @doors))
    end
    assert_selector "h1", text: @doors.title
    page.execute_script(<<~JS)
      window.__doubleBack = { restores: 0, loaded: false }
      const onVisit = (event) => {
        if (event.detail.action !== "restore") return
        window.__doubleBack.restores += 1
        if (window.__doubleBack.restores === 1) {
          history.back()
        } else {
          document.removeEventListener("turbo:visit", onVisit)
          document.addEventListener("turbo:load", () => { window.__doubleBack.loaded = true }, { once: true })
        }
      }
      document.addEventListener("turbo:visit", onVisit)
      history.back()
    JS
    page.document.synchronize do
      state = page.evaluate_script("window.__doubleBack")
      raise Capybara::ExpectationNotMet, "double back not finished: #{state.inspect}" unless state["restores"] == 2 && state["loaded"]
    end
    assert_real_page
    assert_selector "h1", text: @board.name
    assert_current_path project_board_path(@project, @board)
    page.execute_script("document.body.style.minHeight = '2000px'; window.scrollTo(0, 80); window.dispatchEvent(new Event('scroll'))")
    assert_equal 80, page.evaluate_script("Turbo.session.history.restorationData[Turbo.session.history.restorationIdentifier]?.scrollPosition?.y")
  end

  test "a visit superseding a pending Back does not overwrite the board's saved scroll" do
    12.times { |n| columns(:alpha_todo).add_card(by: @pat, title: "Room #{n}") }
    sign_in @pat
    page.current_window.resize_to(700, 600)
    visit project_board_path(@project, @board)
    assert_selector "h1", text: @board.name
    assert_real_page
    page.execute_script("window.scrollTo(0, 104)")
    assert_equal 104, page.evaluate_script("window.scrollY")

    # Board (104) -> Card A (92) -> clear cache + hold board -> Back -> supersede with Card B -> Back.
    complete_turbo_navigation(project_card_path(@project, @walls)) do
      page.execute_script("Turbo.visit(arguments[0])", project_card_path(@project, @walls))
    end
    assert_selector "h1", text: @walls.title
    page.execute_script("document.body.style.minHeight = '2000px'; window.scrollTo(0, 92)")
    assert_equal 92, page.evaluate_script("window.scrollY")

    start_held_restore(project_board_path(@project, @board))
    complete_turbo_navigation(project_card_path(@project, @doors)) do
      page.execute_script("Turbo.visit(arguments[0])", project_card_path(@project, @doors))
    end
    assert_held_fetch(started: true, aborted: true)
    assert_selector "h1", text: @doors.title
    complete_turbo_navigation(project_board_path(@project, @board)) { page.go_back }
    assert_selector "h1", text: @board.name
    assert_equal 104, page.evaluate_script("window.scrollY")

    # Real-click version: board (104) -> card (20) -> Back while board is held -> click Edit -> Back -> 104.
    complete_turbo_navigation(project_card_path(@project, @walls)) do
      page.execute_script("Turbo.visit(arguments[0])", project_card_path(@project, @walls))
    end
    assert_selector "h1", text: @walls.title
    page.execute_script("document.body.style.minHeight = '2000px'; window.scrollTo(0, 20)")
    assert_equal 20, page.evaluate_script("window.scrollY")

    start_held_restore(project_board_path(@project, @board))
    complete_turbo_navigation { click_on "Edit" }
    assert_held_fetch(started: true, aborted: true)
    assert_selector "h1", text: "Edit card"
    complete_turbo_navigation(project_board_path(@project, @board)) { page.go_back }
    assert_selector "h1", text: @board.name
    assert_equal 104, page.evaluate_script("window.scrollY")

    # Scrolling a cached preview and going Back (superseded immediately inside turbo:visit)
    # leaves the board's 104 intact because displayedEntryId updates on turbo:render.
    hold_next_fetch(project_card_path(@project, @walls))
    page.execute_script("Turbo.visit(arguments[0])", project_card_path(@project, @walls))
    assert_selector "html[data-turbo-preview]"
    assert_selector "h1", text: @walls.title
    page.document.synchronize do
      raise Capybara::ExpectationNotMet, "preview fetch not started" unless page.evaluate_script("window.__heldFetch.started")
    end
    page.execute_script("document.body.style.minHeight = '2000px'; window.scrollTo(0, 88)")
    assert_equal 88, page.evaluate_script("window.scrollY")
    complete_turbo_navigation(project_card_path(@project, @doors)) do
      page.execute_script(<<~JS, project_card_path(@project, @doors))
        const cardBPath = arguments[0]
        document.addEventListener("turbo:visit", (event) => {
          if (event.detail.action === "restore") Turbo.visit(cardBPath)
        }, { once: true })
        history.back()
      JS
    end
    assert_held_fetch(started: true, aborted: true)
    assert_selector "h1", text: @doors.title
    complete_turbo_navigation(project_board_path(@project, @board)) { page.go_back }
    assert_selector "h1", text: @board.name
    assert_equal 104, page.evaluate_script("window.scrollY")

    # A replace visit to a different card started while a restore is in flight
    # does not copy the leaving card's scroll onto the board's entry.
    complete_turbo_navigation(project_card_path(@project, @walls)) do
      page.execute_script("Turbo.visit(arguments[0])", project_card_path(@project, @walls))
    end
    assert_selector "h1", text: @walls.title
    page.execute_script("document.body.style.minHeight = '2000px'; window.scrollTo(0, 77)")
    assert_equal 77, page.evaluate_script("window.scrollY")

    start_held_restore(project_board_path(@project, @board))
    board_id = page.evaluate_script("Turbo.session.history.restorationIdentifier")
    complete_turbo_navigation(project_card_path(@project, @doors)) do
      page.execute_script("Turbo.visit(arguments[0], { action: 'replace' })", project_card_path(@project, @doors))
    end
    assert_held_fetch(started: true, aborted: true)
    assert_selector "h1", text: @doors.title
    assert_equal 104, page.evaluate_script("Turbo.session.history.restorationData[arguments[0]]?.scrollPosition?.y", board_id)
  end

  test "failed Back keeps the filter in the board address after closing a card" do
    open_drawer_with_slow_saves
    find("#card-drawer").send_keys(:escape)
    find("input[aria-label='Filter cards']").set("doors")
    assert_current_path project_board_path(@project, @board, q: "doors")
    hold_board_request
    page.go_back
    page.execute_script("window.failBack()")
    assert_selector "body[data-back=done]"
    assert_equal "doors", find("input[aria-label='Filter cards']").value
    assert_current_path project_board_path(@project, @board, q: "doors")
    assert_failed_fetches 1
  end

  test "a failed Back leaves focus in a new card started while waiting" do
    start_card_during_failed_back
    @walls.revise(by: members(:owner), title: "Frame the north walls")
    assert_selector "#card_#{@walls.id}", text: "Frame the north walls"
    click_on "Hang the doors"
    assert_field "new_step_title", with: "Half a step"
    assert_failed_fetches 1
  end

  %w[before after].each do |when_forward|
    test "Forward reopens the hidden draft #{when_forward} the board catches up" do
      start_card_during_failed_back
      @walls.update_columns(title: "Frame the north walls")
      expected = when_forward == "after" ? "Frame the north walls" : "Frame the walls"
      assert_selector "#card_#{@walls.id}", text: expected
      page.go_forward
      assert_current_path project_board_path(@project, @board, card: @doors.id)
      assert_selector "#card_#{@walls.id}", text: "Frame the north walls"
      assert_selector "#card-drawer h1", text: "Hang the doors"
      assert_field "new_step_title", with: "Half a step"
      assert_failed_fetches 1
    end
  end

  test "failed Back while the drawer is loading leaves the board usable" do
    sign_in @pat
    visit project_board_path(@project, @board)
    page.execute_script(<<~JS)
      const send = window.fetch
      let failed = false
      window.fetch = (input, options) => {
        const path = new URL(input.url || input, location.href).pathname
        if (path === location.pathname && !failed) {
          failed = true
          return Promise.reject(new TypeError("Failed to fetch"))
        }
        // The board tries again after a second; one failure is what is tested.
        if (path === location.pathname || path.includes("/cards/")) return new Promise(() => {})
        return send(input, options)
      }
      document.addEventListener("turbo:load", () => document.body.dataset.back = "done", { once: true })
    JS
    click_on "Hang the doors"
    assert_selector "#card-drawer .card-drawer__loading"
    page.go_back
    assert_selector "body[data-back=done] #card_#{@doors.id}"
    assert_no_selector "#card-drawer"
    assert_current_path project_board_path(@project, @board)
    assert_failed_fetches 1
  end

  test "offline Back after a board morph restores the previous page" do
    sign_in @pat
    visit project_path(@project)
    page.execute_script("document.body.dataset.beforeBoard = true")
    page.execute_script("window.Turbo.visit(arguments[0])", project_board_path(@project, @board))
    assert_selector "#card_#{@doors.id}"
    page.execute_script(<<~JS)
      document.addEventListener("turbo:morph", () => document.body.dataset.refreshed = "yes", { once: true })
      window.Turbo.session.refresh(document.baseURI)
    JS
    assert_selector "body[data-refreshed=yes]"
    page.execute_script(<<~JS)
      Object.defineProperty(navigator, "onLine", { get: () => false })
      window.fetch = () => Promise.reject(new TypeError("Failed to fetch"))
    JS
    page.go_back
    assert_selector "body[data-before-board] .page-heading h1", text: @project.name
  end

  test "pick a blocker by typing, see Blocked on the board and table, and finishing the blocker clears it" do
    sign_in @pat

    # Invisible on a card with none, but for the picker.
    visit project_card_path(@project, @doors)
    assert_no_selector "#card-blocking"
    assert_no_selector ".blocked-note"

    within("#card-blocked-by") do
      find("summary", text: "+ Blocked by").click
      fill_in "Find a card in this project", with: "fram"
      click_on "Frame the walls"
    end
    within("#card-blocked-by") do
      assert_link "Frame the walls"
      assert_selector ".blocked-note", text: "Blocked"
    end
    assert_equal [ @walls ], @doors.reload.blockers.to_a

    # Its mirror on the blocker.
    click_on "Frame the walls"
    within("#card-blocking") { assert_link "Hang the doors" }

    # The quiet mark on the tile and in Table view.
    visit project_board_path(@project, @board)
    within("#card_#{@doors.id}") { assert_selector ".blocked-note", text: "Blocked" }
    within("#card_#{@walls.id}") { assert_no_selector ".blocked-note" }
    visit project_board_path(@project, @board, view: "table")
    within("#row_card_#{@doors.id}") { assert_selector ".blocked-note", text: "Blocked" }

    # Finishing the blocker clears it.
    visit project_card_path(@project, @walls)
    select "Done", from: "Column"
    assert_select "Column", selected: "Done"
    visit project_board_path(@project, @board)
    assert_selector "#card_#{@doors.id}"
    within("#card_#{@doors.id}") { assert_no_selector ".blocked-note" }
    visit project_card_path(@project, @doors)
    within("#card-blocked-by") do
      assert_no_selector ".blocked-note"
      assert_text "Finished"
    end
  end

  test "in the drawer: add a blocker by search, then remove it" do
    sign_in @pat
    visit project_board_path(@project, @board)
    click_on "Hang the doors"

    within("#card-drawer") do
      assert_selector "h1", text: "Hang the doors"
      find("#card-blocked-by summary", text: "+ Blocked by").click
      fill_in "Find a card in this project", with: "pour"
      click_on "Pour the footing"
      assert_selector "#card-blocked-by a", text: "Pour the footing"
      assert_selector "h1", text: "Hang the doors"
    end
    # The board behind shows the mark while the drawer is open.
    within("#card_#{@doors.id}") { assert_selector ".blocked-note" }

    within("#card-drawer") do
      find("button[aria-label='Remove Pour the footing from blocked by']").click
      assert_no_selector "#card-blocked-by a", text: "Pour the footing"
    end
    within("#card_#{@doors.id}") { assert_no_selector ".blocked-note" }
    assert_empty @doors.reload.blockers
  end

  test "the board shows a save whose form left the drawer before it was done" do
    sign_in @pat
    visit project_board_path(@project, @board)
    page.execute_script(<<~JS)
      document.addEventListener("turbo:submit-start", (event) => {
        if (event.target.method === "post") setTimeout(() => event.target.remove())
      })
      const fetchNow = window.fetch
      window.fetch = async (input, options) => {
        if (/post/i.test(options?.method)) await new Promise((done) => setTimeout(done, 300))
        return fetchNow(input, options)
      }
    JS
    click_on "Hang the doors"
    within("#card-drawer") do
      find("#card-blocked-by summary", text: "+ Blocked by").click
      fill_in "Find a card in this project", with: "pour"
      click_on "Pour the footing"
      assert_selector "#card-blocked-by a", text: "Pour the footing"
    end
    within("#card_#{@doors.id}") { assert_selector ".blocked-note" }
    assert_no_selector ".flash", text: "Blocked by", visible: :all
  end

  test "the live refresh a save causes does not swallow one asked for just before it" do
    sign_in @pat
    visit project_board_path(@project, @board)
    # Both come within Turbo's debounce, the page's own last.
    page.execute_script(<<~JS)
      document.addEventListener("turbo:submit-end", (event) => {
        const own = Array.from(window.Turbo.session.recentRequests).at(-1)
        if (event.target.method === "post") setTimeout(() => window.Turbo.renderStreamMessage(`<turbo-stream action="refresh" request-id="${own}"></turbo-stream>`), 50)
      })
    JS
    click_on "Hang the doors"
    within("#card-drawer") do
      find("#card-blocked-by summary", text: "+ Blocked by").click
      fill_in "Find a card in this project", with: "pour"
      click_on "Pour the footing"
      assert_selector "#card-blocked-by a", text: "Pour the footing"
    end
    within("#card_#{@doors.id}") { assert_selector ".blocked-note" }
  end

  test "the board shows a save that a search in the drawer cut off" do
    open_drawer_with_slow_saves(answer_after: 500)
    within("#card-drawer") do
      find("#card-blocked-by summary", text: "+ Blocked by").click
      select "High", from: "Priority"
      fill_in "Find a card in this project", with: "pour"
    end
    within("#card_#{@doors.id}") { assert_selector ".priority-meta", text: "High" }
  end

  test "the board shows a save that a quicker one cut off before the server had it" do
    open_drawer_with_slow_saves(send_after: 1500, only_first: true)
    within("#card-drawer") do
      select "High", from: "Priority"
      select "Done", from: "Column"
    end
    within("#card_#{@doors.id}") { assert_selector ".priority-meta", text: "High" }
    assert_selector "#column_#{columns(:alpha_done).id} #card_#{@doors.id}"
  end

  test "the board shows a save made while it was being refreshed, with the drawer closed meanwhile" do
    open_drawer_with_slow_saves
    page.execute_script(<<~JS)
      const send = window.fetch
      window.fetch = async (input, options) => {
        const answer = await send(input, options)
        if (new URL(input.url || input, location.href).pathname === location.pathname) await new Promise((done) => setTimeout(done, 1500))
        return answer
      }
      window.Turbo.session.refresh(document.baseURI)
      document.addEventListener("turbo:submit-end", () => document.querySelector("[data-action*='card-drawer#close']").click(), { once: true })
    JS
    sleep 0.4 # Turbo starts it after 150 ms
    within("#card-drawer") { select "High", from: "Priority" }
    assert_no_selector "#card-drawer"
    within("#card_#{@doors.id}") { assert_selector ".priority-meta", text: "High" }
  end

  test "a save cut off as the connection drops keeps the page, and the board catches up once back online" do
    open_drawer_with_slow_saves(send_after: 1500, only_first: true)
    page.execute_script(<<~JS)
      Object.defineProperty(navigator, "onLine", { configurable: true, get: () => window.connected ?? true })
      const send = window.fetch
      window.fetch = (...request) => navigator.onLine ? send(...request) : Promise.reject(new TypeError("Failed to fetch"))
      window.refreshes = 0
      document.addEventListener("turbo:visit", () => window.refreshes++)
    JS
    within("#card-drawer") do
      find("#card-blocked-by summary", text: "+ Blocked by").click
      select "High", from: "Priority"
      page.execute_script("window.connected = false")
      fill_in "Find a card in this project", with: "pour"
    end
    sleep 2
    assert_equal 0, page.evaluate_script("window.refreshes")
    page.execute_script("window.connected = true; window.dispatchEvent(new Event('online'))")
    within("#card_#{@doors.id}") { assert_selector ".priority-meta", text: "High" }
    assert_failed_fetches 4
  end

  test "with no network, the board of a Cairn on this machine still shows a save" do
    open_drawer_with_slow_saves
    page.execute_script("Object.defineProperty(navigator, 'onLine', { get: () => false })")
    within("#card-drawer") { select "High", from: "Priority" }
    within("#card_#{@doors.id}") { assert_selector ".priority-meta", text: "High" }
  end

  test "a step draft keeps its original card even if a morph changes the form action" do
    sign_in @pat
    visit project_board_path(@project, @board)
    click_on "Hang the doors"
    find("#new_step_title").send_keys("Half a step")
    # Bypass the drawer's own checks to exercise the last line of defence.
    page.execute_script(<<~JS, project_card_path(@project, @walls))
      const frame = document.getElementById("card_drawer")
      fetch(arguments[0], { headers: { "Turbo-Frame": frame.id } })
        .then(response => response.text())
        .then(html => Turbo.morphTurboFrameElements(frame, new DOMParser().parseFromString(html, "text/html").getElementById(frame.id)))
    JS
    assert_selector "#card-drawer h1", text: "Frame the walls"
    assert_field "new_step_title", with: "Half a step"
    find("#new_step_title").send_keys(:enter)
    assert_selector ".step-add [data-save-error]", text: "This step belongs to another card."
    assert_not Step.exists?(title: "Half a step")
  end

  test "a lost keyboard switch while Back restores the board cannot move a draft to another card" do
    sign_in @pat
    visit project_board_path(@project, @board)
    open_and_load "Hang the doors"
    hold_board_request
    page.go_back
    assert_selector "body[data-board-request=waiting]"
    open_and_load "Hang the doors"
    find("#new_step_title").send_keys("Half a step")
    page.execute_script(<<~JS, project_card_path(@project, @walls))
      const walls = arguments[0], send = window.fetch
      const lost = new Promise((resolve, reject) => {
        window.loseSwitch = () => {
          window.fetch = send
          reject(new DOMException("Lost", "AbortError"))
        }
      })
      window.fetch = (input, options) => {
        if (new URL(input.url || input, location.href).pathname !== walls) return send(input, options)
        document.body.dataset.switch = "waiting"
        return lost
      }
    JS
    find("#card-drawer h1").click
    page.send_keys("k")
    assert_selector "body[data-switch=waiting] #card-drawer[aria-busy]"
    page.execute_script("window.finishBack()")
    assert_selector "body[data-back=done] #card-drawer h1", text: "Hang the doors"

    assert_field "new_step_title", with: "Half a step"
    @walls.update_columns(title: "Frame the north walls")
    # Wait for the live refresh, including any request it makes for the open card.
    page.execute_script(<<~JS)
      window.loseSwitch()
      const drawer = Stimulus.getControllerForElementAndIdentifier(document.querySelector(".board-page"), "card-drawer")
      const refresh = drawer.refreshCard.bind(drawer)
      drawer.refreshCard = async () => {
        await refresh()
        document.body.dataset.refreshed = "yes"
      }
      Turbo.session.refresh(document.baseURI)
    JS
    assert_selector "body[data-refreshed=yes] #card_#{@walls.id}", text: "Frame the north walls"
    assert_field "new_step_title", with: "Half a step"
    find("#new_step_title").send_keys(:enter)
    assert_selector "#card-drawer .step__title", text: "Half a step"
    assert_equal @doors.id, Step.find_by!(title: "Half a step").card_id
  end

  test "a card opened while Back brings the board keeps what is typed in it" do
    sign_in @pat
    visit project_board_path(@project, @board)
    click_on "Hang the doors"
    within("#card-drawer") { assert_selector "h1", text: "Hang the doors" }
    page.execute_script(<<~JS)
      window.Turbo.cache.clear()
      const send = window.fetch
      window.fetch = async (input, options) => {
        const answer = await send(input, options)
        if (new URL(input.url || input, location.href).pathname === location.pathname) await new Promise((done) => setTimeout(done, 1500))
        return answer
      }
      document.addEventListener("turbo:render", () => window.cameBack = true)
    JS
    page.go_back
    assert_no_selector "#card-drawer"
    click_on "Hang the doors"
    within("#card-drawer") do
      assert_selector "a:focus", text: "Open full page" # where the drawer puts it first
      find("#new_step_title").send_keys("Half a step")
    end
    page.document.synchronize(5) { raise Capybara::ExpectationNotMet, "not back yet" unless page.evaluate_script("window.cameBack") }
    sleep 0.5
    within("#card-drawer") { assert_equal "Half a step", find("#new_step_title").value }
  end

  test "Back to close the drawer keeps what the board has shown since" do
    sign_in @pat
    visit project_board_path(@project, @board)
    # The copy Back shows must not say it is connected before it is.
    page.execute_script(<<~JS)
      document.addEventListener("turbo:before-cache", () => document.querySelectorAll("turbo-cable-stream-source").forEach((source) => source.removeAttribute("connected")))
    JS
    within(".breadcrumb") { click_on @project.name }
    assert_selector ".page-heading h1", text: @project.name
    page.go_back
    assert_selector "#card_#{@doors.id}"
    assert_selector "turbo-cable-stream-source[connected]", visible: :all
    @doors.revise(by: members(:teammate), priority: "high")
    within("#card_#{@doors.id}") { assert_selector ".priority-meta", text: "High" }
    click_on "Hang the doors"
    within("#card-drawer") { assert_selector "h1", text: "Hang the doors" }
    page.go_back
    assert_no_selector "#card-drawer"
    sleep 0.5
    within("#card_#{@doors.id}") { assert_selector ".priority-meta", text: "High" }
  end

  test "a card opens in the drawer again after pointing at Open full page" do
    sign_in @pat
    visit project_board_path(@project, @board)
    click_on "Hang the doors"
    within("#card-drawer") { find("a", text: "Open full page").hover }
    sleep 0.5 # longer than Turbo waits before it fetches a link ahead
    page.execute_script("document.querySelector('#card-drawer [data-action*=\"card-drawer#close\"]').click()")
    assert_no_selector "#card-drawer"
    page.execute_script("document.querySelector('#card_#{@doors.id} a').click()")
    within("#card-drawer") { assert_selector "h1", text: "Hang the doors" }
  end

  test "Back comes back to the board after a card was opened in the drawer" do
    sign_in @pat
    visit project_board_path(@project, @board)
    click_on "Hang the doors"
    within("#card-drawer") { assert_selector "h1", text: "Hang the doors" }
    find("#card-drawer").send_keys(:escape)
    assert_no_selector "#card-drawer"
    within(".breadcrumb") { click_on @project.name }
    assert_selector ".page-heading h1", text: @project.name
    page.go_back
    assert_selector "h1", text: @board.name
    assert_selector "#card_#{@doors.id}"

    click_on "Hang the doors"
    within("#card-drawer") do
      assert_selector "h1", text: "Hang the doors"
      click_on "Open full page"
    end
    assert_current_path project_card_path(@project, @doors)
    page.go_back
    within("#card-drawer") { assert_selector "h1", text: "Hang the doors" }
    assert_selector "#card_#{@doors.id}"
    page.go_back
    assert_no_selector "#card-drawer"
    assert_selector "h1", text: @board.name
    page.go_forward
    within("#card-drawer") do
      assert_selector "h1", text: "Hang the doors"
      select "High", from: "Priority"
    end
    within("#card_#{@doors.id}") { assert_selector ".priority-meta", text: "High" }
  end

  test "the search offers no card that would close a loop, and the move form warns about links" do
    @doors.add_blocker(@walls, by: @pat)
    sign_in @pat
    visit project_card_path(@project, @walls)

    within("#card-blocked-by") do
      find("summary", text: "+ Blocked by").click
      fill_in "Find a card in this project", with: "hang"
      assert_text "No card matches."
    end

    visit new_project_card_transfer_path(@project, @doors)
    assert_selector "#transfer-dependencies-note", text: "no longer blocked by or blocking"
  end

  test "trashing and restoring a blocker on another board changes the Blocked mark on this one" do
    far = Board.start(project: @project, by: @pat, name: "Second").columns.first.add_card(by: @pat, title: "Order the hinges")
    @doors.add_blocker(far, by: @pat)
    sign_in @pat
    visit project_board_path(@project, @board)
    assert_selector "#card_#{@doors.id} .blocked-note"
    assert_selector "turbo-cable-stream-source[connected]", visible: :all

    far.trash!(by: @pat)
    assert_no_selector "#card_#{@doors.id} .blocked-note", wait: 10
    far.restore_from_trash!(by: @pat)
    assert_selector "#card_#{@doors.id} .blocked-note", wait: 10
  end

  test "a client sees a blocking card shown to them, without controls, and nothing of the others" do
    client = Member.create!(kind: "person", name: "Cleo Client", email_address: "cleo@example.com", password: "password123")
    @project.memberships.create!(member: client, role: "client")
    [ @doors, @walls ].each { |card| card.update!(visible_to_clients: true) }
    @doors.add_blocker(@walls, by: @pat)
    @walls.add_blocker(cards(:pour_footing), by: @pat)

    sign_in client
    visit project_card_path(@project, @doors)
    within("#card-blocked-by") do
      assert_selector ".blocked-note", text: "Blocked"
      assert_no_text "+ Blocked by"
      click_on "Frame the walls"
    end
    within("#card-blocking") { assert_link "Hang the doors" }
    assert_no_selector "#card-blocked-by"
    assert_no_text "Pour the footing"
  end

  private
    # The page logs an uncaught error for each request the test makes fail, also
    # where the app deals with it. Waits until there are this many, so that none
    # is left for the next test, and lets no other uncaught error pass.
    def assert_failed_fetches(count)
      uncaught = []
      give_up = Process.clock_gettime(Process::CLOCK_MONOTONIC) + Capybara.default_max_wait_time
      loop do
        uncaught += browser_console_log.map(&:message).grep(/Uncaught/)
        break if uncaught.size >= count || Process.clock_gettime(Process::CLOCK_MONOTONIC) > give_up
        sleep 0.05
      end
      failed, others = uncaught.partition { |message| message.end_with?("TypeError: Failed to fetch") }
      assert_empty others
      assert_equal count, failed.size, "requests that failed"
    end

    # Opens a card and waits until Turbo has ended its load. The frame's complete
    # mark does not say so: the drawer sets it as soon as the card is in it.
    def open_and_load(title)
      page.execute_script(<<~JS)
        delete document.body.dataset.load
        document.getElementById("card_drawer").addEventListener("turbo:frame-load", () => document.body.dataset.load = "over", { once: true })
      JS
      click_on title
      assert_selector "body[data-load=over] #card-drawer h1", text: title
    end

    # Holds the request for one card, and the drawing of the page on demand.
    def hold_drawing_and_card(card, answer)
      page.execute_script(<<~JS, project_card_path(@project, card), answer)
        const [ path, answer ] = arguments
        const frame = document.getElementById("card_drawer")
        const draw = window.requestAnimationFrame.bind(window)
        const send = window.fetch
        let held = null
        window.requestAnimationFrame = (done) => held ? held.push(done) : draw(done)
        // Turbo waits for the page to be drawn twice more after the card is in.
        window.holdDrawing = () => new MutationObserver((changes, observer) => {
          if (!frame.querySelector("[data-drawer-card-id]")) return
          observer.disconnect()
          held = []
        }).observe(frame, { childList: true })
        window.finishDrawing = () => {
          frame.addEventListener("turbo:frame-load", () => document.body.dataset.drawing = "done", { once: true })
          const waiting = held
          held = null
          waiting.forEach(draw)
        }
        window.fetch = async (input, options) => {
          const url = new URL(input.url || input, location.href)
          if (url.pathname !== path) return send(input, options)
          document.body.dataset.card = "waiting"
          window.cardCancelled = () => options.signal.aborted
          await new Promise((done) => window.sendCard = done)
          const response = await send(input, options)
          setTimeout(() => document.body.dataset.card = "answered", 300)
          if (answer === "a card") return response
          const page = new Response("<html><body>Bad gateway</body></html>", { status: answer === "an error page" ? 502 : 200, headers: { "Content-Type": "text/html" } })
          return Object.defineProperty(page, "url", { value: url.href })
        }
      JS
    end

    def start_card_during_failed_back
      open_drawer_with_slow_saves
      find("#new_step_title").send_keys("Half a step")
      hold_board_request
      page.go_back
      assert_no_selector "#card-drawer"
      first(".column-add__trigger").click
      find_field("New card in To do").send_keys("Still typing")
      page.execute_script("window.failBack()")
      assert_selector "body[data-back=done] .column-add input:focus" do |input|
        input.value == "Still typing"
      end
      assert_no_selector "html[aria-busy]", visible: :all
      assert_no_selector "#card-drawer"
    end

    def answer_board_requests_with(*statuses)
      page.execute_script(<<~JS, statuses)
        const statuses = arguments[0], send = window.fetch
        let count = 0
        window.fetch = async (input, options) => {
          if (new URL(input.url || input, location.href).pathname !== location.pathname || !statuses.length) {
            return send(input, options)
          }
          document.body.dataset.boardErrors = ++count
          return new Response("<html><body>Bad gateway</body></html>", {
            status: statuses.shift(), headers: { "Content-Type": "text/html" }
          })
        }
      JS
    end

    def hold_drawer_save
      page.execute_script(<<~JS)
        const send = window.fetch
        window.fetch = async (input, options) => {
          if (/post|patch/i.test(options?.method)) {
            document.body.dataset.save = "waiting"
            await new Promise(done => window.finishSave = done)
          }
          return send(input, options)
        }
        document.addEventListener("cairn:drawer-saved", () => document.body.dataset.save = "done", { once: true })
      JS
    end

    # A card link under the pointer can prefetch after Back hides the drawer.
    # Only hold the board restore, so that prefetch cannot replace failBack.
    def hold_board_request
      page.execute_script(<<~JS)
        Object.defineProperty(navigator, "onLine", { get: () => true })
        const send = window.fetch
        window.fetch = (input, options) => {
          const url = new URL(input.url || input, location.href)
          if (url.pathname !== location.pathname) return send(input, options)
          window.fetch = send
          document.body.dataset.boardRequest = "waiting"
          return new Promise((resolve, reject) => {
            window.finishBack = () => resolve(send(input, options))
            window.failBack = () => reject(new TypeError("Failed to fetch"))
          })
        }
        document.addEventListener("turbo:load", () => document.body.dataset.back = "done", { once: true })
      JS
    end

    # Saves reach the server send_after ms late and answer answer_after ms late,
    # and one the page gives up on is saved all the same, as on a slow network.
    def open_drawer_with_slow_saves(send_after: 0, answer_after: 0, only_first: false)
      sign_in @pat
      visit project_board_path(@project, @board)
      page.execute_script(<<~JS)
        const fetchNow = window.fetch
        const wait = (ms) => new Promise((done) => setTimeout(done, ms))
        let saves = 0
        window.fetch = (input, options) => {
          if (!/post|patch/i.test(options?.method) || (#{only_first} && saves++)) return fetchNow(input, options)
          return new Promise((answer, fail) => {
            options.signal?.addEventListener("abort", () => fail(new DOMException("Cut off", "AbortError")))
            wait(#{send_after}).then(() => fetchNow(input, { ...options, signal: undefined }))
              .then(async (response) => { await wait(#{answer_after}); answer(response) })
          })
        }
      JS
      click_on "Hang the doors"
      within("#card-drawer") { assert_selector "h1", text: "Hang the doors" }
    end

    def complete_turbo_navigation(expected_path = nil)
      token = SecureRandom.hex(6)
      page.execute_script(<<~JS, token)
        const token = arguments[0]
        window.__navDone = window.__navDone || {}
        window.__navDone[token] = false
        document.addEventListener("turbo:load", () => { window.__navDone[token] = true }, { once: true })
      JS
      yield
      page.document.synchronize do
        raise Capybara::ExpectationNotMet, "navigation did not finish turbo:load" unless page.evaluate_script("window.__navDone?.[arguments[0]] === true", token)
      end
      assert_real_page
      assert_current_path expected_path if expected_path
    end

    def hold_next_fetch(path)
      page.execute_script(<<~JS, path)
        const targetPath = arguments[0]
        window.__heldFetch = { started: false, aborted: false }
        const origFetch = window.fetch
        window.fetch = function(input, init) {
          const url = new URL(typeof input === "string" ? input : input.url, location.href)
          if (url.pathname === targetPath && !window.__heldFetch.started) {
            window.__heldFetch.started = true
            window.fetch = origFetch
            return new Promise((_resolve, reject) => {
              const signal = init?.signal
              const abort = () => {
                window.__heldFetch.aborted = true
                reject(signal?.reason || new DOMException("Aborted", "AbortError"))
              }
              if (signal?.aborted) return abort()
              signal?.addEventListener("abort", abort, { once: true })
            })
          }
          return origFetch.call(this, input, init)
        }
      JS
    end

    def start_held_restore(path)
      page.execute_script("Turbo.cache.clear()")
      hold_next_fetch(path)
      page.execute_script(<<~JS)
        window.__restoreStarted = false
        document.addEventListener("turbo:visit", (event) => {
          if (event.detail.action === "restore") window.__restoreStarted = true
        }, { once: true })
        history.back()
      JS
      page.document.synchronize do
        raise Capybara::ExpectationNotMet, "restore not started" unless page.evaluate_script("window.__restoreStarted && window.__heldFetch.started")
      end
    end

    def assert_held_fetch(started: true, aborted: true)
      page.document.synchronize do
        state = page.evaluate_script("window.__heldFetch")
        raise Capybara::ExpectationNotMet, "held fetch state #{state.inspect}" unless state["started"] == started && state["aborted"] == aborted
      end
    end
end
