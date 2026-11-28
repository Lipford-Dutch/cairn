require "application_system_test_case"

# The app works under its Content-Security-Policy: Turbo visits, the board's
# drag and drop, live updates and the editor with an upload, with nothing
# refused along the way; and an image from another site is refused.
class ContentSecurityPolicyTest < ApplicationSystemTestCase
  def csp_refusals
    browser_console_log.map(&:message).grep(/Content Security Policy|Refused to/i)
  end

  test "the board, Turbo and the editor work under the policy" do
    browser_console_log # start from an empty log
    sign_in members(:person)
    click_on "Alpha Build"
    click_on "Build Board"
    find_button("Move Frame the walls").send_keys(:arrow_right)
    assert_selector "[aria-live]", text: "Moved Frame the walls to Doing", visible: :all
    click_on "Pour the footing"
    within(".comment-form") do
      find("trix-editor").send_keys("Under the policy")
      attach_file(file_fixture("photo.png").to_s) { find("trix-toolbar .trix-button--icon-attach").click }
      assert_selector "trix-editor figure[data-trix-attachment*='sgid']", wait: 10
      click_on "Post comment"
    end
    image = find(".comment__body img")
    assert page.evaluate_script("arguments[0].complete && arguments[0].naturalWidth > 0", image)
    assert_equal [], csp_refusals
  end

  test "an image from another site is refused" do
    sign_in members(:person)
    visit project_path(projects(:alpha))
    directive = page.evaluate_async_script(<<~JS)
      const done = arguments[arguments.length - 1]
      document.addEventListener("securitypolicyviolation", event => done(event.effectiveDirective), { once: true })
      const image = new Image()
      image.src = "http://127.0.0.2:9/tracker.png"
      document.body.append(image)
      setTimeout(() => done("not refused"), 3000)
    JS
    assert_equal "img-src", directive
  end
end
