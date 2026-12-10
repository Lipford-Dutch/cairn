require "test_helper"

class PasswordResetsControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  def with_smtp_configured
    previous = ENV["CAIRN_SMTP_HOST"]
    ENV["CAIRN_SMTP_HOST"] = "smtp.example.test"
    yield
  ensure
    previous.nil? ? ENV.delete("CAIRN_SMTP_HOST") : ENV["CAIRN_SMTP_HOST"] = previous
  end

  test "sign-in page shows Forgot password link only when SMTP is configured" do
    previous = ENV.delete("CAIRN_SMTP_HOST")
    begin
      get new_session_path
      assert_response :success
      assert_select "a[href='#{new_password_reset_path}']", count: 0

      get new_password_reset_path
      assert_redirected_to new_session_path
    ensure
      ENV["CAIRN_SMTP_HOST"] = previous if previous
    end

    with_smtp_configured do
      get new_session_path
      assert_response :success
      assert_select "a[href='#{new_password_reset_path}']", text: "Forgot password?"
    end
  end

  test "requesting a reset enqueues email for active people and never reveals whether an email exists" do
    with_smtp_configured do
      assert_enqueued_emails 1 do
        post password_resets_path, params: { email_address: members(:person).email_address }
      end
      assert_redirected_to new_session_path
      known_notice = flash[:notice]

      assert_enqueued_emails 0 do
        post password_resets_path, params: { email_address: "nobody@example.com" }
      end
      assert_redirected_to new_session_path
      assert_equal known_notice, flash[:notice]

      assert_enqueued_emails 0 do
        post password_resets_path, params: { email_address: members(:removed).email_address }
      end
      assert_redirected_to new_session_path
    end
  end

  test "valid token resets password, clears sessions, and cannot be reused" do
    member = members(:person)
    member.sessions.create!
    token = member.generate_token_for(:password_reset)

    get edit_password_reset_path(token)
    assert_response :success
    assert_select "input[name='member[password]']"

    patch password_reset_path(token), params: { member: { password: "new-strong-pass", password_confirmation: "new-strong-pass" } }
    assert_redirected_to new_session_path
    assert member.reload.authenticate("new-strong-pass")
    assert_empty member.sessions

    # Token is invalidated after password change.
    get edit_password_reset_path(token)
    assert_redirected_to new_password_reset_path
  end

  test "expired or invalid token is rejected" do
    token = members(:person).generate_token_for(:password_reset)
    travel 16.minutes do
      get edit_password_reset_path(token)
      assert_redirected_to new_password_reset_path
    end

    get edit_password_reset_path("not-a-valid-token")
    assert_redirected_to new_password_reset_path
  end

  test "blank or mismatched password renders errors" do
    token = members(:person).generate_token_for(:password_reset)
    patch password_reset_path(token), params: { member: { password: "", password_confirmation: "" } }
    assert_response :unprocessable_entity

    patch password_reset_path(token), params: { member: { password: "new-strong-pass", password_confirmation: "other" } }
    assert_response :unprocessable_entity
  end
end
