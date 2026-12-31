require "application_system_test_case"

class StaleChromeInspectorErrorTest < ActiveSupport::TestCase
  test "converts Chrome's stale-node inspector UnknownError into StaleElementReferenceError" do
    message = 'unknown error: unhandled inspector error: {"code":-32000,"message":"Node with given id does not belong to the document"}'
    error = assert_raises(Selenium::WebDriver::Error::StaleElementReferenceError) do
      Selenium::WebDriver::Remote::Response.new(500, "value" => { "error" => "unknown error", "message" => message })
    end
    assert_includes error.message, StaleChromeInspectorError::MESSAGE
  end

  test "leaves other UnknownErrors unchanged" do
    message = "unknown error: something else went wrong"
    error = assert_raises(Selenium::WebDriver::Error::UnknownError) do
      Selenium::WebDriver::Remote::Response.new(500, "value" => { "error" => "unknown error", "message" => message })
    end
    assert_includes error.message, message
  end
end
