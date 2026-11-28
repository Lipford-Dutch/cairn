require "test_helper"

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
end
