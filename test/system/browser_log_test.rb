require "application_system_test_case"

class BrowserLogTest < Minitest::Test
  # Run these cases ourselves so we can inspect the expected failure and
  # the following result in order, regardless of the suite's random seed.
  class Probe < ApplicationSystemTestCase
    def clean
      visit new_session_path
      assert_selector "form"
    end

    def browser_error
      clean
      page.execute_script(<<~JS)
        window.addEventListener("probe", () => { throw new Error("browser probe") }, { once: true })
        window.dispatchEvent(new Event("probe"))
      JS
    end

    def both_errors
      browser_error
      # Capybara raises the pending server error when it resets the session.
      @server = page.server
      @server.define_singleton_method(:error) { RuntimeError.new("server probe") }
    end

    def after_teardown
      super
    ensure
      @server.singleton_class.remove_method(:error) if @server
    end
  end

  def test_a_browser_error_fails_its_own_test
    result = Probe.new("browser_error").run
    assert_instance_of Minitest::Assertion, result.failure
    assert_includes result.failure.message, "browser probe"
  end

  def test_a_server_error_does_not_leave_a_browser_error_for_the_next_test
    first = Probe.new("both_errors").run
    assert_instance_of Minitest::UnexpectedError, first.failure
    assert_equal "server probe", first.failure.error.message

    second = Probe.new("clean").run
    assert second.passed?, second.to_s
  end
end
