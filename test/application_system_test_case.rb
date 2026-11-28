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

# Headless Chrome. CHROME_BIN and CHROMEDRIVER_PATH point at a local Chrome and
# driver when set (scripts/accept.sh sets them for a system Chromium);
# otherwise Selenium finds Chrome itself.
class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  if ENV["CHROMEDRIVER_PATH"].present?
    Selenium::WebDriver::Chrome::Service.driver_path = ENV["CHROMEDRIVER_PATH"]
  end

  driven_by :selenium, using: :headless_chrome, screen_size: [ 1280, 900 ] do |options|
    options.binary = ENV["CHROME_BIN"] if ENV["CHROME_BIN"].present?
    options.add_argument("--no-sandbox")
    options.add_argument("--disable-dev-shm-usage")
  end

  def sign_in(member, password: "password123")
    sign_in_with member.email_address, password
  end

  def sign_in_with(email, password)
    visit new_session_path
    fill_in "Email address", with: email
    fill_in "Password", with: password
    click_on "Sign in"
    assert_button "Sign out"
  end
end
