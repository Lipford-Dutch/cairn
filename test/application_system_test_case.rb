require "test_helper"

# Capybara 3.40 (the latest) resets a Chrome session with
# Storage.clearDataForOrigin(origin: "*"), which current Chrome rejects as "not
# a valid URL", failing every system test. Clear the test server's origin
# instead, which is the only origin system tests visit. Drop this once a
# Capybara release fixes it.
module ClearStorageForTestServer
  def execute_cdp(cmd, params = {})
    if cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"
      server = Capybara.current_session.server
      return unless server

      params = params.merge(origin: "http://#{server.host}:#{server.port}")
    end
    super
  end
end
Capybara::Selenium::Driver::ChromeDriver.prepend(ClearStorageForTestServer)

# Seen on Chrome 159.0.8154.58 with selenium-webdriver 4.54.0 and capybara
# 3.40.0: when a document is replaced mid-query (seen in both
# Bridge#element_displayed? and Bridge#element_text), Chrome can return CDP
# error -32000 ("Node with given id does not belong to the document") wrapped
# as UnknownError instead of StaleElementReferenceError. Convert only that
# exact message to StaleElementReferenceError so Capybara retries across
# synchronize, selector filters, and element lookups. Drop once Chrome/Selenium
# reports it as StaleElementReferenceError directly.
module StaleChromeInspectorError
  MESSAGE = "Node with given id does not belong to the document"

  def error
    ex = super
    if ex.is_a?(Selenium::WebDriver::Error::UnknownError) && ex.message.include?(MESSAGE)
      Selenium::WebDriver::Error::StaleElementReferenceError.new(ex.message)
    else
      ex
    end
  end
end
raise "Selenium::WebDriver::Remote::Response#error is missing" unless Selenium::WebDriver::Remote::Response.method_defined?(:error)
Selenium::WebDriver::Remote::Response.prepend(StaleChromeInspectorError)

# On macOS a Chrome window, even headless, is never narrower than 500, so a
# phone-width test would check a wider page than it says. Where the window
# stays too wide, set the page's own size instead.
module RealWindowSize
  def resize_to(width, height)
    @bridge.send_command(cmd: "Emulation.clearDeviceMetricsOverride", params: {})
    super.tap do
      next if page_width <= width

      @bridge.send_command(cmd: "Emulation.setDeviceMetricsOverride", params: { width: width, height: height, deviceScaleFactor: 0, mobile: false })
      # The page takes the size a moment later.
      Selenium::WebDriver::Wait.new(timeout: 10, interval: 0.02, message: "The page did not become #{width} wide").until { page_width == width }
    end
  end

  private
    def page_width = @bridge.execute_script("return window.innerWidth")
end
Selenium::WebDriver::Window.prepend(RealWindowSize)

# Every signed-in page holds an Action Cable socket for the inbox's unread
# count (v0.2), so a test process ends with Action Cable's event loop and
# worker pool still running, and Ruby's exit can wait on them for good (a
# parallel worker sat in "stopping" with scripts/accept.sh never finishing).
# Close the connections and stop both before each test process exits.
module CableShutdown
  def self.call
    ActionCable.server.restart
    ActionCable.server.event_loop.stop
  end
end
ActiveSupport::TestCase.parallelize_teardown { CableShutdown.call }
Minitest.after_run { CableShutdown.call }

# Capybara's own 2 seconds is short for a page fetched and morphed on a busy
# machine, and a CI runner can take several to answer one request. An
# assertion that holds sooner does not wait.
Capybara.default_max_wait_time = ENV["CI"].present? ? 15 : 5

# Headless Chrome. CHROME_BIN and CHROMEDRIVER_PATH point at a local Chrome and
# driver when set (scripts/accept.sh sets them for a system Chromium);
# otherwise Selenium finds Chrome itself.
class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  if ENV["CHROMEDRIVER_PATH"].present?
    Selenium::WebDriver::Chrome::Service.driver_path = ENV["CHROMEDRIVER_PATH"]
  end

  SCREEN_SIZE = [ 1280, 900 ]

  driven_by :selenium, using: :headless_chrome, screen_size: SCREEN_SIZE do |options|
    options.binary = ENV["CHROME_BIN"] if ENV["CHROME_BIN"].present?
    options.add_argument("--no-sandbox")
    options.add_argument("--disable-dev-shm-usage")
    options.add_option("goog:loggingPrefs", { browser: "ALL" })
    # Chrome 158 warns that the fixture password is in a data breach after the
    # first sign-in of a run, and that warning takes the keyboard: typing on
    # the next page goes nowhere. The tests do not need a password manager.
    options.add_preference("credentials_enable_service", false)
    options.add_preference("profile.password_manager_enabled", false)
    options.add_preference("profile.password_manager_leak_detection", false)
  end

  # The browser is shared between tests, so a test that resizes the window
  # (the phone-width check) would leave it small for whichever runs next.
  setup { page.current_window.resize_to(*SCREEN_SIZE) }

  # On a failure, print what the browser saw, so a failure on CI explains itself.
  # The screenshot is saved to tmp/screenshots, which CI keeps as an artifact.
  def before_teardown
    print_browser_diagnostics unless passed? || skipped?
    super
  end

  def print_browser_diagnostics
    puts "\n--- browser diagnostics for #{name}"
    puts "url: #{page.current_url}"
    puts "focus: #{page.evaluate_script("[document.hasFocus(), document.visibilityState]").inspect}"
    puts "user agent: #{page.evaluate_script("navigator.userAgent")}"
    browser_console_log.each { |entry| puts "console #{entry.level}: #{entry.message}" }
    puts "forms: #{page.evaluate_script("Array.from(document.forms, f => f.outerHTML).join('\\n')").to_s.first(4000)}"
  rescue => e
    puts "diagnostics failed: #{e.class}: #{e.message}"
  end

  # Chrome keeps its log across resets. Drain it even when Capybara raises
  # a server error, and let that error reach the test runner. Read it on the
  # test's own page first: what that page logged late is not the next test's.
  def after_teardown
    entries = []
    begin
      entries += browser_console_log
    ensure
      begin
        super
      ensure
        entries += browser_console_log
      end
    end
    errors = entries.select { |entry| entry.message.include?("Uncaught") }
    flunk errors.map(&:message).join("\n") if passed? && errors.any?
  end

  # Everything the page has logged so far, and empties the log. Lines reach it
  # a little after the page writes them, and an unhandled rejection is written
  # after the code that caused it, so this writes a line of its own and reads
  # until that one is there. Not every driver keeps the log.
  def browser_console_log
    entries = []
    last = "end of the log #{SecureRandom.hex(8)}"
    browser = page.driver.browser
    browser.execute_async_script(<<~JS, last)
      const [ last, done ] = arguments
      setTimeout(() => setTimeout(() => { console.debug(last); done() }))
    JS
    give_up = Process.clock_gettime(Process::CLOCK_MONOTONIC) + Capybara.default_max_wait_time
    loop do
      entries.concat(browser.logs.get(:browser))
      break if entries.reject! { |entry| entry.message.include?(last) }
      flunk "the browser's log did not reach its end" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > give_up
      sleep 0.02
    end
    entries
  rescue StandardError
    entries
  end

  # Turbo shows its cached copy of a page seen before while it fetches the
  # page again. An assertion can pass on that copy, and a menu opened on it
  # is thrown away, closed, when the real page arrives (a stale element, or
  # a menu item never found). Wait until the page shown is the real one.
  def assert_real_page
    assert_no_selector "html[data-turbo-preview]", visible: :all
  end

  # The page is as a person sees it: its styles and fonts are in, and each
  # editor's toolbar is built and folded to the width it has. The toolbar is
  # folded in the frame after it is built, before anything is drawn, so a
  # script that measures between the two finds all its buttons in one long row.
  def assert_settled
    assert_real_page
    assert_no_selector "lexxy-editor:not(:has(lexxy-toolbar[connected]))", visible: :all
    page.evaluate_async_script(<<~JS)
      const done = arguments[0]
      const loaded = document.readyState === "complete" ? Promise.resolve() : new Promise((resolve) => addEventListener("load", resolve, { once: true }))
      loaded.then(() => document.fonts.ready).then(() => requestAnimationFrame(() => requestAnimationFrame(() => done(true))))
    JS
  end

  # The page is no wider than the window. If it is, says what sticks out, in
  # what state the page was, and keeps a picture of it: the one Rails takes at
  # the end can be of a window resized since.
  def assert_no_sideways_scroll(what = page.current_path)
    assert_settled
    found = page.evaluate_script(<<~JS)
      (() => {
        const page = document.documentElement
        const right = page.clientWidth
        // What scrolls or is cut off inside something else does not widen the page.
        const contained = (element) => {
          for (let e = element.parentElement; e && e !== document.body; e = e.parentElement) if (getComputedStyle(e).overflowX !== "visible") return true
        }
        const beyond = Array.from(document.querySelectorAll("body *"), (element) => [ element, element.getBoundingClientRect() ])
          .filter(([ element, box ]) => box.width > 0 && box.right > right + 0.5 && !contained(element))
          .sort(([ , a ], [ , b ]) => b.right - a.right).slice(0, 8)
          .map(([ element, box ]) => `${element.tagName.toLowerCase()}.${element.getAttribute("class") || ""} from ${Math.round(box.left)}, ${Math.round(box.width)} wide`)
        return { page: page.scrollWidth, room: right, window: window.innerWidth, beyond, state: document.readyState, fonts: document.fonts.status,
                 stylesheets: Array.from(document.querySelectorAll("link[rel=stylesheet]"), (link) => `${link.href.split("/").pop()} ${link.sheet ? "loaded" : "missing"}`) }
      })()
    JS
    return assert(true) if found["page"] <= found["room"]

    picture = Rails.root.join("tmp/screenshots/too-wide-#{name.parameterize.first(80)}.png")
    page.save_screenshot(picture)
    flunk <<~TEXT
      #{what} scrolls sideways: the page is #{found["page"]} wide in #{found["room"]} (window #{found["window"]}).
      Past the right edge: #{found["beyond"].join("; ").presence || "no element, by its own box"}
      Page #{found["state"]}, fonts #{found["fonts"]}, stylesheets: #{found["stylesheets"].join(", ")}
      Picture: #{picture}
    TEXT
  end

  # Opens the project's Tools menu, on the real page.
  def open_tools_menu
    assert_real_page
    find("#project-tools-menu > summary").click unless has_selector?("#project-tools-menu[open]", wait: 0)
    assert_selector "#project-tools-menu[open]"
  end

  # Opens a ••• menu (a <details>) so the actions inside it can be clicked.
  # A live page can morph right after a click and close it again, so this
  # checks that it stayed open and clicks again if not.
  def open_menu(label = "More actions")
    assert_real_page
    open = "details[open] > summary[aria-label='#{label}']"
    3.times do
      find("summary[aria-label='#{label}']").click unless has_selector?(open, wait: 0)
      return if has_selector?(open, wait: 1)
    end
    assert_selector open
  end

  def sign_in(member, password: "password123")
    sign_in_with member.email_address, password
  end

  def sign_in_with(email, password)
    visit new_session_path
    fill_in "Email address", with: email
    fill_in "Password", with: password
    click_on "Sign in"
    assert_selector "summary[aria-label='Account']"
  end

  # Formatted text is a Lexxy editor (<lexxy-editor>). This replaces Action
  # Text's Trix-only helper: it finds the editor by its label and sets its HTML.
  def fill_in_rich_textarea(locator, with:)
    id = find("label", text: locator, exact_text: true)[:for]
    find("lexxy-editor##{id}").execute_script("this.value = arguments[0]", "<p>#{ERB::Util.html_escape(with)}</p>")
  end

  # Types into an editor the way a person does, keys and all.
  def type_in(editor, *keys)
    ready_content(editor).send_keys(*keys)
  end

  # Wait for the requested card's markup and for Lexxy to accept input.
  # The drawer may still be finishing its load, but it leaves focus in
  # the editor once someone starts typing.
  def ready_content(editor = find("lexxy-editor"))
    page.document.assert_no_selector "#card-drawer[aria-busy]"
    editor.find(".lexxy-editor__content[data-lexical-editor]")
  end

  # The HTML an editor will submit.
  def editor_value(editor)
    editor.evaluate_script("this.value")
  end

  # Waits until an editor holds this many uploaded files (an attachment gets
  # its sgid once the server has the file) and lets its form be sent, which is
  # a frame later.
  def assert_uploaded(count = 1, editor: find("lexxy-editor"))
    page.document.synchronize(10) do
      found = editor_value(editor).scan(/<action-text-attachment[^>]*\bsgid=/).size
      raise Capybara::ExpectationNotMet, "#{found} of #{count} files uploaded" unless found == count
      raise Capybara::ExpectationNotMet, "the editor holds its form back" unless editor.evaluate_script("this.validity.valid")
    end
  end

  # Chooses a file with the editor's upload button.
  def attach_with_picker(name)
    attach_file(file_fixture(name).to_s) { find("lexxy-toolbar button[name='file']").click }
  end

  # Presses what asks first, checks the whole question, and says yes.
  def accept_question(question, &press)
    answer_question(question, "button[data-confirm-yes]:enabled", &press)
  end

  # The same, but says no.
  def dismiss_question(question, &press)
    answer_question(question, "button:not([data-confirm-yes])", &press)
  end

  def answer_question(question, button)
    yield
    # The yes button takes no press for a moment, and Cancel no click.
    page.document.assert_selector "dialog.confirm-dialog button[data-confirm-yes]:enabled"
    page.document.assert_selector ".confirm-dialog__question", exact_text: question, count: 1
    page.document.find(".confirm-dialog #{button}").click
    page.document.assert_no_selector "dialog.confirm-dialog"
    assert_question_over
  end

  # The page takes no press for a moment after an answer.
  def assert_question_over
    page.document.assert_no_selector "html[data-confirm-settling]", visible: :all
  end

  # Sign out from the account menu in the header.
  def sign_out
    open_menu "Account"
    click_on "Sign out"
  end
end
