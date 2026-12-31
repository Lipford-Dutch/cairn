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
      refresh_page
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
      sign_out_in_another_tab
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
    refresh_page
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

  private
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
        page.driver.browser.navigate.to(URI.join(page.server_url, "/").to_s)
        yield
      end
      tab.close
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
