require "application_system_test_case"

# Once someone is signed out, the sign-in page is all that shows, whatever was
# open, and nothing of the old page comes back.
class SignedOutTest < ApplicationSystemTestCase
  setup do
    @project = projects(:alpha)
    @board = boards(:alpha_board)
    @pat = members(:person)
    @walls = cards(:frame_walls)
  end

  teardown { page.driver.browser.execute_cdp("Page.removeScriptToEvaluateOnNewDocument", identifier: @script) if @script }

  {
    "signing out in another tab" => :sign_out_in_another_tab,
    "a session that ran out" => :let_the_session_run_out,
    "being removed" => :remove_pat
  }.each do |how, end_session|
    test "nothing of the board and its open card stays after #{how}" do
      sign_in_counting_sockets
      open_card_with_a_draft
      send(end_session)
      refresh_page unless end_session == :sign_out_in_another_tab # it hears of that by itself
      assert_only_sign_in
      assert_back_and_forward_ask_the_server
    end
  end

  {
    "someone else's change" => -> { @walls.reload.revise(by: members(:owner), title: "Frame the north walls") },
    "a step saved" => -> { find("#new_step_title").send_keys(:enter) },
    "a field saved" => -> { find_field("Priority").select("Low"); page.execute_script("document.activeElement.blur()") },
    "the next card" => -> { find("#card-drawer").send_keys("j") }
  }.each do |what, act|
    test "#{what} brings the sign-in page over an open card" do
      sign_in_counting_sockets
      open_card_with_a_draft
      let_the_session_run_out
      instance_exec(&act)
      assert_only_sign_in
      assert_back_and_forward_ask_the_server
    end
  end

  {
    "the palette" => -> { find("body").send_keys([ :control, "k" ]); assert_selector "dialog.command-palette[open] [role=option]", minimum: 1 },
    "the shortcuts" => -> { find("body").send_keys("?"); assert_selector "#keyboard-shortcuts-dialog[open]" },
    "a question" => -> { open_card_with_a_draft; within("#card-drawer") { open_menu }; click_on "Move to trash"; assert_selector "#confirm-dialog[open]" }
  }.each do |what, open|
    test "#{what} does not stay after signing out" do
      sign_in_counting_sockets
      visit project_board_path(@project, @board)
      assert_real_page
      instance_exec(&open)
      let_the_session_run_out
      refresh_page
      assert_only_sign_in
    end
  end

  test "a new to-do being typed does not stay after signing out" do
    sign_in_counting_sockets
    visit project_todo_list_path(@project, todo_lists(:punch))
    first(".todo-add__input").send_keys("Half a to-do")
    let_the_session_run_out
    refresh_page
    assert_only_sign_in
    assert_back_and_forward_ask_the_server
  end

  test "a comment being typed does not stay after signing out" do
    sign_in_counting_sockets
    visit project_card_path(@project, @walls)
    type_in find("lexxy-editor", match: :first), "Half a comment"
    let_the_session_run_out
    refresh_page
    assert_only_sign_in
    assert_back_and_forward_ask_the_server
  end

  test "a comment being typed on a check-in answer does not stay after signing out" do
    check_in = check_ins(:weekly_alpha)
    answer = check_in.answer(by: members(:owner), body: "Framing the walls")
    sign_in_counting_sockets
    visit project_check_in_path(@project, check_in)
    find("##{ActionView::RecordIdentifier.dom_id(answer, :comments)} summary", text: "Comment").click
    type_in find(".check-in-answer__comment-form lexxy-editor"), "Half a comment"
    let_the_session_run_out
    refresh_page
    assert_only_sign_in
    assert_back_and_forward_ask_the_server
  end

  test "Forward asks the server for the page it left before signing out" do
    sign_in_counting_sockets
    visit project_path(@project)
    visit project_board_path(@project, @board)
    page.go_back
    assert_current_path project_path(@project)
    assert_no_visit_going # the address changes before the page does
    assert_real_page
    let_the_session_run_out
    refresh_page
    assert_only_sign_in
    assert_asks_the_server { page.go_forward }
    assert_only_sign_in
  end

  test "a tab left open goes to sign in at the next click, search and menu" do
    {
      "a link" => -> { click_on "Alpha Build", match: :first },
      "the palette" => -> { find("body").send_keys([ :control, "k" ]) },
      "the inbox" => -> { find("summary[aria-label='Notifications']").click }
    }.each do |what, act|
      sign_in_counting_sockets
      visit project_board_path(@project, @board)
      assert_real_page
      let_the_session_run_out
      instance_exec(&act)
      assert_only_sign_in
      assert_back_and_forward_ask_the_server
    end
  end

  test "someone else who signs in after it sees their own page and hears their own changes" do
    sign_in_counting_sockets
    open_card_with_a_draft
    asked_for = page.current_url
    let_the_session_run_out
    refresh_page
    assert_only_sign_in

    owner = members(:owner)
    fill_in "Email address", with: owner.email_address
    fill_in "Password", with: "password123"
    click_on "Sign in"
    assert_selector "summary[aria-label='Account'][title='#{owner.name}']"
    assert_current_path asked_for, url: true
    assert_selector "#card-drawer h1", text: "Frame the walls"
    assert_field "new_step_title", with: ""
    assert_selector "main turbo-cable-stream-source[connected]", visible: :all
    assert_equal 1, open_sockets
    @walls.reload.revise(by: @pat, title: "Frame the north walls")
    assert_selector "#card_#{@walls.id}", text: "Frame the north walls"
  end

  test "a tab left open shows the next person's own page, without what was typed in it" do
    sign_in_counting_sockets
    open_card_with_a_draft
    in_another_tab do
      sign_out
      sign_in members(:owner)
    end
    assert_selector "summary[aria-label='Account'][title='#{members(:owner).name}']"
    assert_selector "#card-drawer:not([aria-busy]) h1", text: "Frame the walls"
    assert_field "new_step_title", with: ""
    assert_selector "main turbo-cable-stream-source[connected]", visible: :all
    page.document.synchronize { raise Capybara::ExpectationNotMet, "#{open_sockets} live connections" unless open_sockets == 1 }
  end

  # Back pressed the moment the sign-in page is drawn. Every state of the page
  # from then on is looked at, so what shows for an instant counts.
  {
    "a refresh" => -> { refresh_page },
    "a link" => -> { click_on "Alpha Build", match: :first },
    "signing out" => -> { page.execute_script("document.querySelector('form[action=\"/session\"]').requestSubmit()") }
  }.each do |what, leave|
    test "Back at once after #{what} shows nothing of the old pages" do
      sign_in_counting_sockets
      visit project_card_path(@project, @walls)
      visit project_board_path(@project, @board)
      let_the_session_run_out unless what == "signing out"
      page.execute_script(<<~JS)
        window.seen = []
        const look = () => { if (window.drawn && /Frame the walls/.test(document.body.textContent)) window.seen.push(document.title) }
        document.addEventListener("visibilitychange", () => { if (document.visibilityState === "hidden") mark("behind") })
        new MutationObserver(look).observe(document, { childList: true, subtree: true })
        const drawn = () => {
          if (!document.querySelector("form[action='/session'] [name=password]")) return
          document.removeEventListener("turbo:render", drawn)
          window.drawn = true
          history.back()
        }
        document.addEventListener("turbo:render", drawn)
      JS
      instance_exec(&leave)
      page.document.synchronize { raise Capybara::ExpectationNotMet, "sign in was not drawn" unless page.evaluate_script("!!window.drawn") }
      sleep 1 # for what must not come
      assert_empty page.evaluate_script("window.seen")
      assert_only_sign_in
    end
  end

  # Turbo has its own copy to show on Back and Forward, and this tab has not been
  # told anything. The page on screen stays until the server has answered.
  {
    "a session that ran out" => -> { let_the_session_run_out },
    "being removed" => -> { remove_pat },
    "a session ended elsewhere" => -> { @pat.sessions.destroy_all }
  }.each do |what, end_session|
    test "Back within Cairn after #{what} shows nothing and leads to sign in" do
      sign_in_counting_sockets
      page.driver.browser.navigate.to(URI.join(page.server_url, project_card_path(@project, @walls)).to_s)
      assert_selector "header turbo-cable-stream-source[connected]", visible: :all
      visit project_path(@project)
      instance_exec(&end_session)
      hold_the_answer_and_look_for_the_card
      page.go_back
      assert_asked
      assert_selector "main h1", text: @project.name
      assert_only_sign_in
      assert_empty page.evaluate_script("window.seen")
      assert_back_and_forward_ask_the_server
    end
  end

  test "Forward within Cairn after a session that ran out shows nothing and leads to sign in" do
    sign_in_counting_sockets
    visit project_path(@project)
    visit project_card_path(@project, @walls)
    page.go_back
    assert_no_selector "#new_step_title"
    assert_no_visit_going
    let_the_session_run_out
    hold_the_answer_and_look_for_the_card
    page.go_forward
    assert_only_sign_in
    assert_empty page.evaluate_script("window.seen")
  end

  test "Back within Cairn shows the page as it was left while signed in, with no blank moment before it" do
    sign_in_counting_sockets
    page.current_window.resize_to(700, 500)
    visit project_card_path(@project, @walls)
    fill_in "new_step_title", with: "Half a step"
    scroll_to_y 200
    visit project_path(@project)
    hold_the_answer_and_look_for_the_card
    page.execute_script("window.late = 1500")
    page.go_back
    assert_asked
    scroll_to_y 30 # the page still on screen, while the other waits
    assert_empty page.evaluate_script("window.seen")
    assert_field "new_step_title", with: "Half a step"
    assert_match "Frame the walls", page.title
    # Restore the scrollY == 200 position assertion when #295 lands.
    assert_no_visit_going
    assert_equal 0, page.evaluate_script("window.blank")
    assert_equal %w[ restore ], page.evaluate_script("window.visits"), "the page was asked for again"
  end

  test "Back within Cairn stays hidden without an answer, and can ask again" do
    sign_in_counting_sockets
    visit project_card_path(@project, @walls)
    fill_in "new_step_title", with: "Half a step"
    visit project_path(@project)
    hold_the_answer_and_look_for_the_card
    page.execute_script("window.offline = true")
    page.go_back
    assert_selector "dialog[open]", text: "Cairn could not check that you are still signed in."
    assert_equal "Cairn", page.title
    assert_empty page.evaluate_script("window.seen")
    page.execute_script("window.offline = false")
    click_on "Try again"
    assert_no_selector "dialog[open]"
    assert_field "new_step_title", with: "Half a step"
    assert_match "Frame the walls", page.title
  end

  test "a link to a page seen before shows nothing of it once the session has ended elsewhere" do
    sign_in_counting_sockets
    visit project_card_path(@project, @walls)
    visit project_path(@project)
    @pat.sessions.destroy_all
    hold_the_answer_and_look_for_the_card
    page.execute_script("Turbo.visit(arguments[0])", project_card_path(@project, @walls))
    assert_only_sign_in
    assert_empty page.evaluate_script("window.seen")
  end

  {
    "the connection is back" => -> { page.execute_script("window.dispatchEvent(new Event('online')); window.dispatchEvent(new Event('focus'))") },
    "asked again" => -> { click_on "Try again" }
  }.each do |what, act|
    test "Back without an answer lets go once #{what}" do
      sign_in_counting_sockets
      visit project_card_path(@project, @walls)
      visit project_path(@project)
      hold_the_answer_and_look_for_the_card
      page.execute_script("window.offline = true")
      page.go_back
      assert_button "Try again"
      page.execute_script("window.offline = false")
      instance_exec(&act)
      assert_there project_card_path(@project, @walls), "Frame the walls"
      click_on "Build Board", match: :first
      assert_there project_board_path(@project, @board), "Build Board"
    end
  end

  # Turbo draws nothing else while it waits for the answer.
  {
    "a link" => -> { page.execute_script("Turbo.visit(arguments[0])", project_board_path(@project, @board)); [ project_board_path(@project, @board), "Build Board" ] },
    "Back" => -> { page.go_back; [ project_board_path(@project, @board), "Build Board" ] },
    "Forward" => -> { page.go_forward; [ project_path(@project), "Alpha Build" ] }
  }.each do |what, act|
    { "a late answer" => false, "no answer" => true }.each do |answer, silent|
      test "#{what} while Back waits for #{answer} leads to the page asked for last" do
        sign_in_counting_sockets
        visit project_board_path(@project, @board)
        visit project_card_path(@project, @walls)
        visit project_path(@project)
        hold_the_answer_and_look_for_the_card
        page.execute_script("window.silent = arguments[0]", silent)
        page.go_back
        assert_asked
        page.execute_script("window.silent = false")
        path, title = instance_exec(&act)
        assert_there path, title, wait: 8
        find(".site-name").click
        assert_there root_path, "Projects"
      end
    end
  end

  test "a page that arrives while the notice shows is shown, without the notice" do
    sign_in_counting_sockets
    visit project_card_path(@project, @walls)
    visit project_path(@project)
    hold_the_answer_and_look_for_the_card
    page.execute_script("window.offline = true")
    page.go_back
    assert_button "Try again"
    @walls.reload.revise(by: members(:owner), title: "Frame the north walls")
    assert_there project_card_path(@project, @walls), "Frame the north walls"
  end

  # The notice is a modal dialog, opened last, so it is above whatever is open.
  # Nothing under it is closed, and all of it is there again after a yes.
  {
    "nothing" => [ -> { visit project_card_path(@project, @walls) }, "#new_step_title" ],
    "the card drawer" => [ -> { open_card_with_a_draft }, "#card-drawer h1" ],
    "the palette" => [ -> { find("body").send_keys([ :control, "k" ]) }, "dialog.command-palette[open] [role=option]" ],
    "the shortcuts" => [ -> { find("body").send_keys("?") }, "#keyboard-shortcuts-dialog[open]" ],
    "a question over the card drawer" => [ -> { open_card_with_a_draft; within("#card-drawer") { open_menu }; click_on "Move to trash" }, "#confirm-dialog[open]" ],
    "the account menu" => [ -> { find("summary[aria-label='Account']").click }, "details[open] > summary[aria-label='Account']" ],
    "the inbox" => [ -> { find("summary[aria-label='Notifications']").click }, "details[open] > summary[aria-label='Notifications']" ]
  }.each do |what, (open, selector)|
    test "the notice over #{what} is all that can be used, and leaves it open" do
      keys = ->(*all) { page.driver.browser.action.send_keys(*all).perform }
      sign_in_counting_sockets
      visit project_board_path(@project, @board)
      instance_exec(&open)
      assert_selector selector, minimum: 1
      hold_the_answer_and_look_for_the_card
      {
        "a click" => -> { click_on "Try again" },
        "Enter" => -> { keys.(:enter) },
        "Enter after many a Tab" => -> { keys.(:tab); page.driver.browser.action.key_down(:shift).send_keys(:tab).key_up(:shift).perform; 7.times { keys.(:tab) }; keys.(:enter) },
        "a click beside it, then Enter" => -> { page.driver.browser.action.move_to_location(5, 5).click.perform; keys.(:enter) },
        "a click on its words, then the space bar" => -> { find("#kept-page-notice").click; keys.(:space) },
        "focus that is lost, then Enter" => -> { page.execute_script("document.activeElement.blur()"); keys.(:enter) }
      }.each do |how, press|
        page.execute_script("window.offline = true; localStorage.removeItem('cairn-signed-in'); document.dispatchEvent(new Event('visibilitychange'))")
        assert_button "Try again"
        assert_nothing_to_see_or_read except: [ "Cairn could not check that you are still signed in.", "Try again" ]
        page.execute_script("window.offline = false")
        instance_exec(&press)
        assert_no_selector "#kept-page-notice"
        assert_no_selector "html[data-withheld]", visible: :all
        assert_selector selector, minimum: 1, wait: 1
        assert_field "new_step_title", with: "Half a step", visible: :all if what.include?("drawer")
      rescue Minitest::Assertion, Capybara::ElementNotFound => error
        flunk "#{how}: #{error.message}"
      end
    end
  end

  test "a page asked for after a no that does not come leaves a way to ask again" do
    sign_in_counting_sockets
    visit project_card_path(@project, @walls)
    let_the_session_run_out
    page.execute_script(<<~JS)
      window.real = window.fetch
      window.fetch = (url, options) => String(url).startsWith("/session?") ? window.real(url, options) : new Promise(() => {})
      window.dispatchEvent(new PageTransitionEvent("pageshow", { persisted: true }))
    JS
    assert_selector "dialog[open]", text: "Cairn could not check that you are still signed in.", wait: 8
    page.execute_script("window.fetch = window.real")
    click_on "Try again"
    assert_only_sign_in
  end

  # What arrives then may have been asked for before the other person signed in.
  test "a tab that hides while it is behind stays hidden, also when a page arrives, until it is looked at" do
    sign_in_counting_sockets
    open_card_with_a_draft
    hold_the_answer_and_look_for_the_card
    page.execute_script(<<~JS)
      Object.defineProperty(document, "visibilityState", { get: () => window.inFront ? "visible" : "hidden", configurable: true })
      localStorage.setItem("cairn-signed-in", "")
      window.dispatchEvent(new StorageEvent("storage", { key: "cairn-signed-in" }))
    JS
    page.execute_script("document.addEventListener('turbo:load', () => window.arrived = true, { once: true }); Turbo.session.refresh(document.baseURI)")
    page.document.synchronize { raise Capybara::ExpectationNotMet, "no page arrived" unless page.evaluate_script("window.arrived") }
    assert_equal [ "hidden", 0, "Cairn" ], page.evaluate_script("[getComputedStyle(document.querySelector('main')).visibility, window.asked, document.title]")
    page.execute_script("window.inFront = true; document.dispatchEvent(new Event('visibilitychange', { bubbles: true }))")
    assert_page_back
    assert_equal 1, page.evaluate_script("window.asked")
  end

  # Another tab of the same browser, a real one, so this one is really behind.
  {
    "heard while it is behind" => {},
    "not heard until it is looked at" => { deaf: true },
    "with the browser's store full" => { deaf: true, there: <<~JS },
      localStorage.removeItem("cairn-signed-in")
      for (let size = 2 ** 22; size >= 1; size /= 2) try { for (let i = 0; ; i++) localStorage.setItem(`full-${size}-${i}`, "x".repeat(size)) } catch {}
    JS
    "with a store that takes nothing and keeps the old" => { deaf: true, there: "Storage.prototype.setItem = Storage.prototype.removeItem = () => {}" },
    "with a store the other tab may not use" => { deaf: true, there: "Object.defineProperty(window, 'localStorage', { get() { throw new DOMException('no', 'SecurityError') } })" },
    "with a store it may not use itself" => { deaf: true, here: "const store = localStorage; Object.defineProperty(window, 'localStorage', { get() { if (/next_person/.test(document.cookie)) throw new DOMException('no', 'SecurityError'); return store } })" },
    "with what was stored gone" => { deaf: true, after: "localStorage.removeItem('cairn-signed-in')" },
    "with the store cleared" => { after: "localStorage.clear()" }
  }.each do |what, how|
    test "a tab left open never shows its page to the next person, #{what}" do
      let_no_page_hear "storage" if how[:deaf]
      sign_in_counting_sockets
      open_card_with_a_draft
      hold_the_answer_and_look_for_the_card(from: "next_person")
      @restore_store = true
      page.execute_script(how[:here]) if how[:here]
      in_another_tab do
        behind = 5.times.any? do
          marked?("not_in_front", wait: 1) && sleep(0.3) && marked?("not_in_front", wait: 0) || (come_to_front_from_the_other_tab; false)
        end
        assert behind, "Chrome does not put the other tab behind"
        if how[:there]
          page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: how[:there])
          page.execute_script(how[:there])
        end
        let_the_session_run_out
        sign_in members(:owner)
        assert_no_visit_going
        page.execute_script(how[:after]) if how[:after]
        assert marked?("hidden_behind"), "it did not hide while it was behind" unless how[:deaf]
        page.execute_script("document.cookie = 'next_person=1; path=/'")
      end
      assert_asked
      assert_selector "summary[aria-label='Account'][title='#{members(:owner).name}']"
      assert_selector "#card-drawer:not([aria-busy]) h1", text: "Frame the walls"
      assert_field "new_step_title", with: ""
      assert_empty page.evaluate_script("window.seen.filter((what) => what !== 'step: ' && what.startsWith('step: '))")
    end
  end

  test "a tab left open shows a change that came while it was hidden once the same person is signed in again" do
    sign_in_counting_sockets
    open_card_with_a_draft
    let_the_session_run_out
    in_another_tab do
      sign_in @pat
      assert_no_visit_going
      @walls.reload.revise(by: members(:owner), title: "Frame the north walls")
    end
    assert_no_selector "html[data-withheld]", visible: :all
    assert_selector "#card-drawer h1", text: "Frame the north walls"
    assert_field "new_step_title", with: "Half a step"
    assert_no_selector "dialog[open].confirm-dialog"
  end

  test "a tab left open has what was typed in it once the same person is signed in again" do
    sign_in_counting_sockets
    open_card_with_a_draft
    title = page.title
    let_the_session_run_out
    in_another_tab do
      sign_in @pat
      assert_no_visit_going
    end
    assert_page_back
    assert_equal title, page.title
  end

  test "opening Cairn in another tab does not hide a tab left open" do
    sign_in_counting_sockets
    open_card_with_a_draft
    hold_the_answer_and_look_for_the_card
    browser = page.driver.browser
    original = browser.window_handle
    opened_tab = nil
    begin
      browser.switch_to.new_window(:tab)
      opened_tab = browser.window_handle
      assert_not_equal original, opened_tab
      browser.execute_cdp("Page.bringToFront")
      browser.navigate.to(URI.join(page.server_url, "/").to_s)
      assert_real_page
      assert marked?("not_in_front"), "first tab did not move to the background"
    ensure
      if opened_tab && browser.window_handles.include?(opened_tab)
        browser.switch_to.window(opened_tab)
        browser.close
      end
      browser.switch_to.window(original)
      browser.execute_cdp("Page.bringToFront")
    end
    assert_page_back
    assert_equal 0, page.evaluate_script("window.blank")
    assert_operator page.evaluate_script("window.asked"), :<=, 1
  end

  # The browser can keep a page that was left for another site, and brings it back
  # whole. It does not keep every one, so these only tell the page that it did.
  test "a page the browser kept is shown again as it was once the server says it is for the same person" do
    sign_in_counting_sockets
    open_card_with_a_draft
    leave_and_come_back
    page.driver.browser.action.send_keys("j").perform # the next card, were it shown
    assert_nothing_to_see_or_read
    assert_page_back
  end

  test "a page the browser kept leads to sign in once they are signed out" do
    sign_in_counting_sockets
    open_card_with_a_draft
    let_the_session_run_out
    leave_and_come_back
    assert_nothing_to_see_or_read
    assert_only_sign_in
    assert_back_and_forward_ask_the_server
  end

  test "a page the browser kept shows the next person their own" do
    let_no_page_hear "storage", "visibilitychange", "focus", broadcast: false # as while it is kept
    sign_in_counting_sockets
    open_card_with_a_draft
    in_another_tab do
      sign_out
      sign_in members(:owner)
    end
    leave_and_come_back
    assert_nothing_to_see_or_read
    assert_selector "summary[aria-label='Account'][title='#{members(:owner).name}']"
    assert_selector "#card-drawer:not([aria-busy]) h1", text: "Frame the walls"
    assert_field "new_step_title", with: ""
  end

  {
    "there is no connection" => "Promise.reject(new TypeError('Failed to fetch'))",
    "the server fails" => "Promise.resolve(new Response('', { status: 502 }))",
    "something else answers" => "Promise.resolve(new Response('Welcome to the hotel', { status: 200 }))",
    "no answer comes in five seconds" => "new Promise((_, reject) => options.signal.addEventListener('abort', () => reject(options.signal.reason)))"
  }.each do |what, answer|
    test "a page the browser kept stays hidden while #{what}, and can ask again" do
      sign_in_counting_sockets
      open_card_with_a_draft
      answer_the_question_with answer
      leave_and_come_back
      left = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      assert_selector "dialog[open]", text: "Cairn could not check that you are still signed in.", wait: 8
      assert_equal 1, page.evaluate_script("window.standInUsed")
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - left, :>, 4 if what.start_with?("no answer")
      assert_nothing_to_see_or_read except: [ "Cairn could not check that you are still signed in.", "Try again" ]

      2.times { page.driver.browser.action.send_keys(:escape).perform } # does not close it
      page.driver.browser.action.send_keys("j").perform                 # nor does the page behind take a key
      assert_button "Try again"
      assert_nothing_to_see_or_read except: [ "Cairn could not check that you are still signed in.", "Try again" ]

      answer_the_question_with nil
      click_on "Try again"
      assert_no_selector "dialog[open]"
      assert_page_back
    end
  end

  {
    "asking again" => -> { click_on "Try again" },
    "a connection that is back" => -> { page.execute_script("window.dispatchEvent(new Event('online'))") }
  }.each do |what, ask|
    test "#{what} leads from a page the browser kept to sign in once they are signed out" do
      sign_in_counting_sockets
      open_card_with_a_draft
      answer_the_question_with "Promise.reject(new TypeError('Failed to fetch'))"
      leave_and_come_back
      assert_button "Try again"
      let_the_session_run_out
      answer_the_question_with nil
      instance_exec(&ask)
      assert_only_sign_in
    end
  end

  # Or the browser loads the page from its own files, without asking the server.
  # The page only knows that it was loaded by Back, or in a tab opened again.
  test "a page loaded by Back is hidden until the server says it is for the same person" do
    sign_in_counting_sockets
    load_as_by_back(project_card_path(@project, @walls), hold: true)
    assert_nothing_to_see_or_read
    assert_no_selector "html[data-withheld]", visible: :all
    assert_selector "main h1", text: "Frame the walls"
  end

  test "a page loaded by Back leads to sign in once they are signed out" do
    sign_in_counting_sockets
    load_as_by_back(project_card_path(@project, @walls), hold: true)
    let_the_session_run_out
    assert_nothing_to_see_or_read
    assert_only_sign_in
  end

  # Chrome, for one, puts back what was typed in the fields of a page it loads again.
  test "what was typed does not come back with a page loaded again for the next person" do
    sign_in_counting_sockets
    page.driver.browser.navigate.to(URI.join(page.server_url, project_card_path(@project, @walls)).to_s)
    assert_selector "header turbo-cable-stream-source[connected]", visible: :all
    fill_in "new_step_title", with: "Half a step"
    page.driver.browser.navigate.to("data:text/html,elsewhere")
    @pat.sessions.update_all(member_id: members(:owner).id) # someone else signed in on this browser
    page.driver.browser.navigate.back
    assert_selector "summary[aria-label='Account'][title='#{members(:owner).name}']"
    assert_no_selector "html[data-withheld]", visible: :all
    assert_field "new_step_title", with: ""
  end

  test "a page loaded by Back whose scripts do not start is asked for again" do
    sign_in_counting_sockets
    page.driver.browser.execute_cdp("Network.enable")
    page.driver.browser.execute_cdp("Network.setBlockedURLs", urls: [ "*kept_page*" ])
    load_as_by_back(project_card_path(@project, @walls))
    assert_equal "hidden", page.evaluate_script("getComputedStyle(document.querySelector('main')).visibility")
    let_the_session_run_out
    assert_current_path new_session_path, wait: 8
    assert_text "Email address"
  ensure
    page.driver.browser.execute_cdp("Network.setBlockedURLs", urls: [])
  end

  test "a late positive check after sign-out while withheld does not reveal the page or write a stale marker" do
    sign_in_counting_sockets
    open_card_with_a_draft
    @restore_store = true
    pat_id = @pat.id.to_s
    page.execute_script(<<~JS)
      window.seen = []
      window.writtenMarkers = []
      const origSetItem = Storage.prototype.setItem
      Storage.prototype.setItem = function(key, value) {
        if (key === "cairn-signed-in") window.writtenMarkers.push(String(value))
        return origSetItem.call(this, key, value)
      }
      const look = () => {
        if (!window.afterSignOut) return
        const step = document.querySelector("#new_step_title")
        if (step && getComputedStyle(step).visibility !== "hidden") window.seen.push(`step: ${step.value}`)
      }
      new MutationObserver(look).observe(document, { childList: true, subtree: true, attributes: true })
      const frame = () => { look(); requestAnimationFrame(frame) }
      requestAnimationFrame(frame)

      const real = window.fetch
      let first = true
      window.fetch = async (url, options) => {
        if (!String(url).startsWith("/session?")) return real(url, options)
        if (!first) return real(url, options)
        first = false
        const response = await real(url, { cache: "no-store", redirect: "manual" })
        window.firstCheckCompleted = response.status
        await new Promise((resolve) => { window.deliverFirstCheck = resolve })
        return response
      }
      window.dispatchEvent(new PageTransitionEvent("pageshow", { persisted: true }))
    JS
    page.document.synchronize { raise Capybara::ExpectationNotMet unless page.evaluate_script("window.firstCheckCompleted") == 204 }
    let_the_session_run_out
    page.execute_script(<<~JS)
      window.afterSignOut = true
      window.writtenMarkers.length = 0
      window.dispatchEvent(new StorageEvent("storage", { key: "cairn-signed-in", newValue: "" }))
      window.deliverFirstCheck()
    JS
    assert_only_sign_in
    assert_empty page.evaluate_script("window.seen")
    assert_not_includes page.evaluate_script("window.writtenMarkers"), pat_id
    assert_not_equal pat_id, page.evaluate_script("localStorage.getItem('cairn-signed-in')")
    assert_back_and_forward_ask_the_server
  end

  test "a late positive stored-render check after identity change does not reveal the page or strand Turbo" do
    sign_in_counting_sockets
    visit project_card_path(@project, @walls)
    fill_in "new_step_title", with: "Half a step"
    visit project_path(@project)
    @restore_store = true
    pat_id = @pat.id.to_s
    owner = members(:owner)
    page.execute_script(<<~JS)
      window.seen = []
      window.writtenMarkers = []
      const origSetItem = Storage.prototype.setItem
      Storage.prototype.setItem = function(key, value) {
        if (key === "cairn-signed-in") window.writtenMarkers.push(String(value))
        return origSetItem.call(this, key, value)
      }
      const look = () => {
        if (!window.afterSwitch) return
        const step = document.querySelector("#new_step_title")
        if (step && getComputedStyle(step).visibility !== "hidden" && step.value === "Half a step") window.seen.push(step.value)
      }
      new MutationObserver(look).observe(document, { childList: true, subtree: true, attributes: true })
      const frame = () => { look(); requestAnimationFrame(frame) }
      requestAnimationFrame(frame)

      const real = window.fetch
      let first = true
      window.fetch = async (url, options) => {
        if (!String(url).startsWith("/session?")) return real(url, options)
        if (!first) return real(url, options)
        first = false
        const response = await real(url, { cache: "no-store", redirect: "manual" })
        window.storedCheckCompleted = response.status
        await new Promise((resolve) => { window.deliverStoredCheck = resolve })
        return response
      }
    JS
    page.go_back
    page.document.synchronize { raise Capybara::ExpectationNotMet unless page.evaluate_script("window.storedCheckCompleted") == 204 }
    @pat.sessions.update_all(member_id: owner.id)
    page.execute_script(<<~JS, owner.id.to_s)
      window.afterSwitch = true
      window.writtenMarkers.length = 0
      window.dispatchEvent(new StorageEvent("storage", { key: "cairn-signed-in", newValue: arguments[0] }))
      window.deliverStoredCheck()
    JS
    assert_selector "summary[aria-label='Account'][title='#{owner.name}']"
    assert_no_selector "html[data-withheld]", visible: :all
    assert_field "new_step_title", with: ""
    assert_no_visit_going
    assert_empty page.evaluate_script("window.seen")
    assert_not_includes page.evaluate_script("window.writtenMarkers"), pat_id
    assert_equal owner.id.to_s, page.evaluate_script("localStorage.getItem('cairn-signed-in')")
    page.document.synchronize { raise Capybara::ExpectationNotMet unless open_sockets == 1 && page.evaluate_script("window.sockets.length >= 2") }
    click_on "Alpha Build", match: :first
    assert_there project_path(@project), @project.name
  end

  test "a delayed HTML refresh arriving during or after a newer check stays hidden and recovers for the same member" do
    sign_in_counting_sockets
    open_card_with_a_draft
    @restore_store = true
    pat_id = @pat.id.to_s
    page.execute_script(<<~JS)
      const real = window.fetch
      window.staleHtmlReady = false
      window.staleRenderDone = false
      window.holdNextHtml = true
      window.holdNextCheck = true
      window.fetch = async (url, options) => {
        if (String(url).startsWith("/session?")) {
          if (window.holdNextCheck) {
            window.holdNextCheck = false
            await new Promise((resolve) => { window.releaseCheck = resolve })
          }
          return real(url, options)
        }
        if (window.holdNextHtml) {
          window.holdNextHtml = false
          const raw = await real(url, { headers: options?.headers })
          const html = await raw.text()
          const response = new Response(html, { status: raw.status, headers: raw.headers })
          window.staleHtmlReady = true
          await new Promise((resolve) => { window.deliverStaleHtml = resolve })
          return response
        }
        return real(url, options)
      }
      document.addEventListener("turbo:load", () => { window.staleRenderDone = true }, { once: true })
      Turbo.session.refresh(document.baseURI)
    JS
    page.document.synchronize { raise Capybara::ExpectationNotMet unless page.evaluate_script("window.staleHtmlReady") }
    page.execute_script("window.dispatchEvent(new PageTransitionEvent('pageshow', { persisted: true })); window.deliverStaleHtml()")
    page.document.synchronize { raise Capybara::ExpectationNotMet unless page.evaluate_script("window.staleRenderDone") }
    assert_equal [ "hidden", "Cairn", true ], page.evaluate_script("[getComputedStyle(document.querySelector('main')).visibility, document.title, 'withheld' in document.documentElement.dataset]")
    page.execute_script("window.releaseCheck()")
    assert_page_back

    # When the session has ended, stale HTML arriving after sign-in has settled
    # cannot overwrite sign-in, publish a stale marker, or leave Turbo busy.
    page.execute_script(<<~JS)
      window.staleHtmlReady = false
      window.staleVisitHandled = false
      window.staleGuardReached = false
      window.unexpectedRenders = 0
      window.holdNextHtml = true
      window.holdNextCheck = true
      Turbo.session.refresh(document.baseURI)
    JS
    page.document.synchronize { raise Capybara::ExpectationNotMet unless page.evaluate_script("window.staleHtmlReady") }
    assert page.evaluate_script(<<~JS)
      (() => {
        const visit = Turbo.session.navigator.currentVisit
        if (!visit || visit.location.pathname !== location.pathname) return false
        const origRecord = visit.recordResponse.bind(visit)
        visit.recordResponse = (...args) => {
          window.staleGuardReached = true
          return origRecord(...args)
        }
        const origSucceeded = visit.requestSucceededWithResponse.bind(visit)
        visit.requestSucceededWithResponse = async (...args) => {
          try {
            return await origSucceeded(...args)
          } finally {
            window.staleVisitHandled = true
          }
        }
        return true
      })()
    JS
    let_the_session_run_out
    page.execute_script("window.dispatchEvent(new PageTransitionEvent('pageshow', { persisted: true })); window.releaseCheck()")
    assert_only_sign_in
    page.execute_script(<<~JS)
      document.addEventListener("turbo:before-render", () => { window.unexpectedRenders++ })
      window.deliverStaleHtml()
    JS
    page.document.synchronize { raise Capybara::ExpectationNotMet unless page.evaluate_script("window.staleVisitHandled") }
    page.execute_script("window.afterPaint = false; requestAnimationFrame(() => requestAnimationFrame(() => { window.afterPaint = true }))")
    page.document.synchronize { raise Capybara::ExpectationNotMet unless page.evaluate_script("window.afterPaint") }
    assert_equal true, page.evaluate_script("window.staleGuardReached")
    assert_equal 0, page.evaluate_script("window.unexpectedRenders")
    assert_no_visit_going
    assert_no_selector "html[aria-busy]", visible: :all
    assert_only_sign_in
    assert_match(/Sign in/, page.title)
    assert_not_equal pat_id, page.evaluate_script("localStorage.getItem('cairn-signed-in')")

    # A subsequent normal sign-in and visit still work cleanly.
    fill_in "Email address", with: @pat.email_address
    fill_in "Password", with: "password123"
    click_on "Sign in"
    assert_selector "summary[aria-label='Account'][title='#{@pat.name}']"
    assert_no_visit_going
  end

  test "hovering a link before sign-out does not reuse an earlier response" do
    sign_in_counting_sockets
    visit project_path(@project)
    page.execute_script(<<~JS, @walls.id)
      const cardId = arguments[0]
      window.seen = []
      const look = () => {
        if (window.afterExpiry && (document.querySelector(".board-columns") || document.getElementById(`card_${cardId}`))) {
          window.seen.push(document.title)
        }
      }
      new MutationObserver(look).observe(document, { childList: true, subtree: true })
    JS
    board_link = find("a", text: "Build Board", match: :first)
    board_link.hover
    sleep 0.25 # past Turbo's 100 ms hover prefetch delay
    let_the_session_run_out
    page.execute_script("window.afterExpiry = true")
    board_link.click
    assert_only_sign_in
    assert_empty page.evaluate_script("window.seen")
  end

  test "a simultaneously visible window with blocked storage signs out before regaining focus" do
    block_storage = "Object.defineProperty(window, 'localStorage', { get() { throw new DOMException('no', 'SecurityError') }, configurable: true })"
    first_block = page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: block_storage)["identifier"]
    let_no_page_hear "storage", "visibilitychange", "focus"
    sign_in_counting_sockets
    open_card_with_a_draft
    @restore_store = true
    first_window = page.current_window
    second_window = nil
    page.execute_script(<<~JS)
      document.addEventListener("turbo:load", () => {
        if (!("withheld" in document.documentElement.dataset) && document.querySelector("form[action='/session'] [name=password]")) {
          document.cookie = "first_window_signed_out=1; path=/"
        }
      })
      const tick = () => {
        if (document.visibilityState === "visible") document.cookie = "first_window_visible=1; path=/"
        requestAnimationFrame(tick)
      }
      requestAnimationFrame(tick)
    JS

    second_window = open_new_window(:window)
    within_window(second_window) do
      page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: block_storage)
      page.driver.browser.execute_cdp("Page.bringToFront")
      page.driver.browser.navigate.to(URI.join(page.server_url, "/").to_s)
      assert page.evaluate_script("(() => { try { localStorage.getItem('x'); return false } catch { return true } })()")
      page.execute_script("document.cookie = 'first_window_visible=; max-age=0; path=/'")
      assert marked?("first_window_visible"), "first window did not remain naturally visible with live frames"
      sign_out
      assert_current_path new_session_path
      assert page.evaluate_script("(() => { try { localStorage.getItem('x'); return false } catch { return true } })()")
      assert marked?("first_window_signed_out"), "first window did not sign out before focus returned"
    end

    within_window(first_window) do
      assert_only_sign_in
    end
    assert_not_includes @walls.reload.steps.pluck(:title), "Half a step"
  ensure
    second_window.close if second_window && page.driver.browser.window_handles.include?(second_window.handle)
    page.driver.browser.switch_to.window(first_window.handle) if first_window
    page.driver.browser.execute_cdp("Page.removeScriptToEvaluateOnNewDocument", identifier: first_block) if first_block
    page.execute_script("document.cookie = 'first_window_visible=; max-age=0; path=/'; document.cookie = 'first_window_signed_out=; max-age=0; path=/'")
  end

  test "a simultaneously visible window with blocked storage switches member before regaining focus" do
    block_storage = "Object.defineProperty(window, 'localStorage', { get() { throw new DOMException('no', 'SecurityError') }, configurable: true })"
    first_block = page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: block_storage)["identifier"]
    let_no_page_hear "storage", "visibilitychange", "focus"
    sign_in_counting_sockets
    open_card_with_a_draft
    @restore_store = true
    owner = members(:owner)
    first_window = page.current_window
    second_window = nil
    page.execute_script(<<~JS, @pat.name)
      const initialName = arguments[0]
      document.addEventListener("turbo:load", () => {
        const account = document.querySelector("summary[aria-label='Account']")?.title
        if (!("withheld" in document.documentElement.dataset) && account && account !== initialName) {
          document.cookie = "first_window_updated=1; path=/"
        }
      })
      const tick = () => {
        if (document.visibilityState === "visible") document.cookie = "first_window_visible=1; path=/"
        requestAnimationFrame(tick)
      }
      requestAnimationFrame(tick)
    JS

    @pat.sessions.update_all(member_id: owner.id)
    second_window = open_new_window(:window)
    within_window(second_window) do
      page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: block_storage)
      page.driver.browser.execute_cdp("Page.bringToFront")
      page.driver.browser.navigate.to(URI.join(page.server_url, "/").to_s)
      assert_selector "summary[aria-label='Account'][title='#{owner.name}']"
      assert page.evaluate_script("(() => { try { localStorage.getItem('x'); return false } catch { return true } })()")
      page.execute_script("document.cookie = 'first_window_visible=; max-age=0; path=/'")
      assert marked?("first_window_visible"), "first window did not remain naturally visible with live frames"
      assert marked?("first_window_updated"), "first window did not switch member before focus returned"
    end

    within_window(first_window) do
      assert_selector "summary[aria-label='Account'][title='#{owner.name}']"
      assert_selector "#card-drawer:not([aria-busy]) h1", text: "Frame the walls"
      assert_field "new_step_title", with: ""
      assert_no_selector "html[data-withheld]", visible: :all
      page.document.synchronize { raise Capybara::ExpectationNotMet unless open_sockets == 1 && page.evaluate_script("window.sockets.length >= 2") }
    end
    assert_not_includes @walls.reload.steps.pluck(:title), "Half a step"
  ensure
    second_window.close if second_window && page.driver.browser.window_handles.include?(second_window.handle)
    page.driver.browser.switch_to.window(first_window.handle) if first_window
    page.driver.browser.execute_cdp("Page.removeScriptToEvaluateOnNewDocument", identifier: first_block) if first_block
    page.execute_script("document.cookie = 'first_window_visible=; max-age=0; path=/'; document.cookie = 'first_window_updated=; max-age=0; path=/'")
  end

  test "focus revalidates when storage and broadcast are unavailable" do
    let_no_page_hear "storage", broadcast: false
    sign_in_counting_sockets
    open_card_with_a_draft
    @restore_store = true
    page.execute_script("Object.defineProperty(window, 'localStorage', { get() { throw new DOMException('no', 'SecurityError') }, configurable: true })")
    let_the_session_run_out
    page.execute_script("window.dispatchEvent(new Event('blur')); window.dispatchEvent(new Event('focus'))")
    assert_only_sign_in
  end

  test "focus catches an immediately expired session despite an unchanged marker without blanking while signed in" do
    sign_in_counting_sockets
    open_card_with_a_draft
    @restore_store = true
    page.execute_script(<<~JS)
      window.completedPositive = 0
      window.withheldDuringQuietCheck = false
      const real = window.fetch
      window.fetch = async (url, options) => {
        if (String(url).startsWith("/session?")) {
          if ("withheld" in document.documentElement.dataset) window.withheldDuringQuietCheck = true
          const response = await real(url, options)
          if (response.status === 204) window.completedPositive++
          return response
        }
        return real(url, options)
      }
      window.dispatchEvent(new Event("blur"))
      window.dispatchEvent(new Event("focus"))
    JS
    page.document.synchronize { raise Capybara::ExpectationNotMet unless page.evaluate_script("window.completedPositive") == 1 }
    assert_equal false, page.evaluate_script("window.withheldDuringQuietCheck")
    assert_page_back

    let_the_session_run_out
    page.execute_script("window.dispatchEvent(new Event('blur')); window.dispatchEvent(new Event('focus'))")
    assert_only_sign_in
  end

  test "a matching Turbo frame response for another member replaces the whole page" do
    sign_in_counting_sockets
    open_card_with_a_draft
    owner = members(:owner)
    @pat.sessions.update_all(member_id: owner.id)
    find("#card-drawer").send_keys("j")
    assert_selector "summary[aria-label='Account'][title='#{owner.name}']"
    assert_equal owner.id.to_s, page.evaluate_script("document.body.dataset.signedIn")
    assert_selector "#card-drawer:not([aria-busy]) h1", text: cards(:hang_doors).title
    assert_field "new_step_title", with: ""
    page.document.synchronize { raise Capybara::ExpectationNotMet unless open_sockets == 1 && page.evaluate_script("window.sockets.length >= 2") }
  end

  test "a manual drawer refresh for another member replaces the whole page" do
    sign_in_counting_sockets
    open_card_with_a_draft
    owner = members(:owner)
    @pat.sessions.update_all(member_id: owner.id)
    page.execute_script("document.dispatchEvent(new CustomEvent('turbo:morph'))")
    assert_selector "summary[aria-label='Account'][title='#{owner.name}']"
    assert_equal owner.id.to_s, page.evaluate_script("document.body.dataset.signedIn")
    assert_selector "#card-drawer:not([aria-busy]) h1", text: "Frame the walls"
    assert_field "new_step_title", with: ""
    page.document.synchronize { raise Capybara::ExpectationNotMet unless open_sockets == 1 && page.evaluate_script("window.sockets.length >= 2") }
  end

  test "a non-morph replace across members does not carry over permanent drawer state and allows later navigation" do
    sign_in_counting_sockets
    open_card_with_a_draft
    owner = members(:owner)
    @pat.sessions.update_all(member_id: owner.id)
    page.execute_script("Turbo.visit(arguments[0], { action: 'replace' })", project_board_path(@project, @board, card: @walls.id))
    assert_selector "summary[aria-label='Account'][title='#{owner.name}']"
    assert_selector "#card-drawer:not([aria-busy]) h1", text: "Frame the walls"
    assert_field "new_step_title", with: ""
    assert_no_visit_going
    page.document.synchronize { raise Capybara::ExpectationNotMet unless open_sockets == 1 && page.evaluate_script("window.sockets.length >= 2") }
    find("#card-drawer").send_keys("j")
    assert_selector "#card-drawer:not([aria-busy]) h1", text: cards(:hang_doors).title
    find("#card-drawer").send_keys(:escape)
    assert_no_selector "#card-drawer:not([hidden])"
    click_on "Alpha Build", match: :first
    assert_there project_path(@project), @project.name
  end

  test "a second identity change during replacement supersedes the first replacement" do
    sign_in_counting_sockets
    open_card_with_a_draft
    @restore_store = true
    owner = members(:owner)
    @pat.sessions.update_all(member_id: owner.id)
    page.execute_script(<<~JS, owner.id.to_s)
      const ownerId = arguments[0]
      const real = window.fetch
      let heldReplacement = false
      window.replacementReady = false
      window.fetch = async (url, options) => {
        if (!heldReplacement && !String(url).startsWith("/session?")) {
          heldReplacement = true
          const raw = await real(url, { headers: options?.headers })
          const html = await raw.text()
          const response = new Response(html, { status: raw.status, headers: raw.headers })
          window.replacementReady = true
          await new Promise((resolve) => { window.deliverFirstReplacement = resolve })
          return response
        }
        return real(url, options)
      }
      window.dispatchEvent(new StorageEvent("storage", { key: "cairn-signed-in", newValue: ownerId }))
    JS
    page.document.synchronize { raise Capybara::ExpectationNotMet unless page.evaluate_script("window.replacementReady") }
    owner.sessions.update_all(updated_at: 31.days.ago)
    page.execute_script(<<~JS)
      window.dispatchEvent(new StorageEvent("storage", { key: "cairn-signed-in", newValue: "" }))
      window.deliverFirstReplacement()
    JS
    assert_only_sign_in
    assert_no_visit_going
    assert_not_equal owner.id.to_s, page.evaluate_script("localStorage.getItem('cairn-signed-in')")
  end

  def before_teardown
    super
  ensure
    if @restore_store
      page.driver.browser.navigate.refresh # with its own store again
      page.execute_script("localStorage.clear()")
    end
  end

  teardown do
    page.driver.browser.execute_cdp("Page.removeScriptToEvaluateOnNewDocument", identifier: @deaf) if @deaf
  end

  private
    # The answer comes 450 ms late. Until then, and after, every state of the page
    # is looked at, and once more before every repaint; or from when another tab
    # has left the mark given. Marks are cookies, which all tabs of a browser read.
    def hold_the_answer_and_look_for_the_card(from: nil)
      page.execute_script(<<~JS, from)
        const from = arguments[0], begun = () => !from || document.cookie.includes(`${from}=1`)
        const root = document.documentElement
        new MutationObserver(() => {
          if (document.visibilityState === "hidden" && "withheld" in root.dataset) document.cookie = "hidden_behind=1; path=/"
        }).observe(root, { attributes: true })
        const real = window.fetch
        window.asked = 0
        window.fetch = async (url, options) => {
          if (!String(url).startsWith("/session?")) return real(url, options)
          window.asked++
          if (window.offline) throw new TypeError("Failed to fetch")
          if (window.silent) return new Promise((_, reject) => options.signal.addEventListener("abort", () => reject(options.signal.reason)))
          await new Promise((resolve) => setTimeout(resolve, window.late ?? 450))
          return real(url, options)
        }
        window.seen = []
        window.blank = 0
        window.visits = []
        document.addEventListener("turbo:visit", (event) => window.visits.push(event.detail.action))
        const look = () => {
          const step = document.querySelector("#new_step_title"), main = document.querySelector("main")
          if (!main || getComputedStyle(main).visibility === "hidden") window.blank++
          if (document.visibilityState === "hidden" || !begun()) return
          if (step && getComputedStyle(step).visibility !== "hidden") window.seen.push(`step: ${step.value}`)
        }
        document.addEventListener("visibilitychange", () => { document.cookie = `not_in_front=${document.visibilityState === "hidden" ? 1 : 0}; path=/` })
        new MutationObserver(look).observe(document, { childList: true, subtree: true })
        const frame = () => {
          look()
          if (/Frame the walls/.test(document.title)) window.seen.push(document.title)
          requestAnimationFrame(frame)
        }
        requestAnimationFrame(frame)
      JS
    end

    # Turbo hears of a scroll by its event only.
    def scroll_to_y(y)
      page.execute_script("addEventListener('scroll', () => window.scrolledTo = scrollY, { once: true }); scrollTo(0, arguments[0])", y)
      page.document.synchronize { raise Capybara::ExpectationNotMet, "it did not scroll" unless page.evaluate_script("window.scrolledTo") == y }
    end

    def let_no_page_hear(*events, broadcast: true)
      source = +"#{events}.forEach((name) => window.addEventListener(name, (event) => event.stopImmediatePropagation(), true))"
      source << "; window.BroadcastChannel = undefined" unless broadcast
      @deaf = page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: source)["identifier"]
    end

    def marked?(name, wait: 5)
      page.document.synchronize(wait) { page.evaluate_script("document.cookie").include?("#{name}=1") || raise(Capybara::ExpectationNotMet) }
    rescue Capybara::ExpectationNotMet
      false
    end

    # The page asked for is on screen, at its address, and Turbo waits for nothing.
    def assert_there(path, title, wait: 5)
      assert_current_path path, wait: wait
      assert_selector "main h1", text: title, wait: wait
      assert_no_selector "html[aria-busy], html[data-withheld]", visible: :all, wait: wait
      assert_no_selector "dialog[open]"
      assert_no_visit_going
      assert_match title, page.title
    end

    def assert_asked
      page.document.synchronize { raise Capybara::ExpectationNotMet, "the server was not asked" unless page.evaluate_script("window.asked").positive? }
    end

    # The server's answer is held until the page has been looked at.
    def leave_and_come_back
      page.execute_script(<<~JS)
        window.answered = new Promise((resolve) => window.letItAnswer = resolve)
        window.realFetch ??= window.fetch
        window.fetch = async (url, options) => {
          if (!String(url).startsWith("/session?")) return window.realFetch(url, options)
          if (window.standIn) return window.standIn(options)
          await window.answered
          return window.realFetch(url, options)
        }
        window.dispatchEvent(new PageTransitionEvent("pagehide", { persisted: true }))
        window.leftHidden = getComputedStyle(document.querySelector("main")).visibility
        window.dispatchEvent(new PageTransitionEvent("pageshow", { persisted: true }))
      JS
      assert_equal "hidden", page.evaluate_script("window.leftHidden"), "it is still shown as it is left"
    end

    # A full load that says it was made by Back, once.
    def load_as_by_back(path, hold: false)
      script = page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: <<~JS)["identifier"]
        const entries = performance.getEntriesByType.bind(performance)
        performance.getEntriesByType = (type) => type === "navigation" ? [ { type: "back_forward" } ] : entries(type)
        if (#{hold}) {
          const real = window.fetch, answered = new Promise((resolve) => window.letItAnswer = resolve)
          window.fetch = async (url, options) => { if (String(url).startsWith("/session?")) await answered; return real(url, options) }
        }
      JS
      page.driver.browser.navigate.to(URI.join(page.server_url, path).to_s)
    ensure
      page.driver.browser.execute_cdp("Page.removeScriptToEvaluateOnNewDocument", identifier: script) if script
    end

    # Written into the script, since a page's own scripts may not make code from text.
    def answer_the_question_with(answer)
      page.execute_script("window.standInUsed = 0; window.standIn = #{answer ? "(options) => { window.standInUsed++; return #{answer} }" : "null"}; window.letItAnswer?.()")
    end

    # Not to the eye, and not to a screen reader, which reads the browser's own
    # tree of the page. Then the server may answer.
    def assert_nothing_to_see_or_read(except: [])
      assert_empty page.evaluate_script(<<~JS)
        Array.from(document.body.querySelectorAll("*")).filter((part) => getComputedStyle(part).visibility !== "hidden").map((part) => part.outerHTML.slice(0, 80))
      JS
      nodes = page.driver.browser.execute_cdp("Accessibility.getFullAXTree")["nodes"].reject { |node| node["ignored"] }
      read = nodes.flat_map { |node| [ node.dig("name", "value"), node.dig("value", "value") ] }.map(&:to_s).reject(&:empty?).uniq
      assert_equal [ "Cairn", *except ].sort, read.sort
      page.execute_script("window.letItAnswer?.()")
    end

    def assert_page_back
      assert_no_selector "html[data-withheld]", visible: :all
      assert_selector "#card-drawer h1", text: "Frame the walls"
      assert_field "new_step_title", with: "Half a step"
      assert_not_equal "Cairn", page.title
    end

    # Signs in with the page's live connections counted. From here on Turbo
    # changes pages without a new document.
    def sign_in_counting_sockets
      @script ||= page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: <<~JS)["identifier"]
        window.sockets = []
        window.WebSocket = class extends WebSocket { constructor(...args) { super(...args); window.sockets.push(this) } }
      JS
      page.driver.browser.navigate.to(URI.join(page.server_url, new_session_path).to_s) if page.current_path != new_session_path || !@counting
      @counting = true
      fill_in "Email address", with: @pat.email_address
      fill_in "Password", with: "password123"
      click_on "Sign in"
      assert_selector "header turbo-cable-stream-source[connected]", visible: :all
      assert_equal 1, open_sockets
    end

    # Through Turbo, so the document stays.
    def visit(path)
      return super unless has_selector?("body[data-signed-in]", wait: 0) || page.current_path == new_session_path
      page.execute_script("Turbo.visit(arguments[0])", path)
      assert_current_path path
      assert_no_visit_going
      assert_real_page
    end

    def open_card_with_a_draft
      visit project_board_path(@project, @board) unless page.current_path == project_board_path(@project, @board)
      click_on "Frame the walls"
      assert_selector "#card-drawer:not([aria-busy]) h1", text: "Frame the walls"
      fill_in "new_step_title", with: "Half a step"
    end

    def in_another_tab
      tab = open_new_window
      within_window(tab) do
        page.driver.browser.execute_cdp("Page.bringToFront")
        page.driver.browser.navigate.to(URI.join(page.server_url, "/").to_s)
        yield
      end
      tab.close
      page.driver.browser.execute_cdp("Page.bringToFront")
    end

    # Chrome without a screen does not always say that the tab behind is behind.
    def come_to_front_from_the_other_tab
      here = page.driver.browser.window_handle
      [ (page.driver.browser.window_handles - [ here ]).sole, here ].each do |tab|
        page.driver.browser.switch_to.window(tab)
        page.driver.browser.execute_cdp("Page.bringToFront")
      end
    end

    def sign_out_in_another_tab
      in_another_tab do
        sign_out
        assert_current_path new_session_path
      end
    end

    def let_the_session_run_out = @pat.sessions.update_all(updated_at: 31.days.ago)
    def remove_pat = @pat.remove!(by: members(:owner))

    # Turbo takes no refresh while it is still busy with the page before.
    def refresh_page
      assert_no_visit_going
      page.execute_script("Turbo.session.refresh(document.baseURI)")
    end

    def assert_no_visit_going
      page.document.synchronize { raise Capybara::ExpectationNotMet, "a visit is still going" if page.evaluate_script("!!Turbo.session.navigator.currentVisit") }
    end

    def open_sockets = page.evaluate_script("window.sockets.filter((socket) => socket.readyState <= 1).length")

    # Nothing else is on the page, seen or hidden, and it can be used.
    def assert_only_sign_in
      assert_current_path new_session_path
      assert_no_selector "html[aria-busy]", visible: :all
      assert_equal [ "Skip to content", "cairn", "Sign in" ], page.evaluate_script("Array.from(document.querySelectorAll('body a, main h1'), (part) => part.textContent.trim())").first(3)
      assert_no_selector "[data-turbo-permanent], dialog, turbo-cable-stream-source, turbo-frame", visible: :all
      assert_no_text "Frame the"
      page.document.synchronize { raise Capybara::ExpectationNotMet, "#{open_sockets} live connections" unless open_sockets.zero? }
      click_on "Sign in" # free to press: the browser asks for the email address
      assert_selector "#email_address:focus"
    end

    def assert_asks_the_server
      asked = []
      listener = ActiveSupport::Notifications.subscribe("process_action.action_controller") { |event| asked << event.payload[:path] }
      yield
      page.document.synchronize { raise Capybara::ExpectationNotMet, "the server was not asked" if asked.empty? }
    ensure
      ActiveSupport::Notifications.unsubscribe(listener)
    end

    def assert_back_and_forward_ask_the_server
      assert_asks_the_server { page.go_back }
      assert_only_sign_in
      page.go_forward # to the sign-in page itself
      assert_only_sign_in
    end
end
