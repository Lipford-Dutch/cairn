require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  setup { @member = members(:person) }

  test "sign-in page" do
    get new_session_path
    assert_response :success
    assert_select "form[action='#{session_path}'] input[name='password']"
  end

  test "a signed-in page redirects to sign-in, then back after signing in" do
    get profile_path
    assert_redirected_to new_session_path

    post session_path, params: { email_address: @member.email_address, password: "password123" }
    assert_redirected_to profile_url
    assert cookies[:session_id].present?
  end

  test "the session cookie expires with the session, and moves on with use" do
    post session_path, params: { email_address: @member.email_address, password: "password123" }
    assert_match(/expires=#{Regexp.escape(30.days.from_now.utc.strftime("%a, %d %b %Y"))}/i, response.headers["Set-Cookie"].to_s)

    travel 20.days
    get profile_path
    assert_response :success
    assert_match(/session_id=.*expires=#{Regexp.escape(30.days.from_now.utc.strftime("%a, %d %b %Y"))}/i, response.headers["Set-Cookie"].to_s)

    travel 31.days
    get profile_path
    assert_redirected_to new_session_path
  end

  test "wrong password does not sign in" do
    post session_path, params: { email_address: @member.email_address, password: "wrong" }

    assert_redirected_to new_session_path
    assert_nil cookies[:session_id]
    follow_redirect!
    assert_select ".flash--alert", /do not match/
  end

  test "a removed member cannot sign in" do
    post session_path, params: { email_address: "rory@example.com", password: "password123" }
    assert_redirected_to new_session_path
    assert_nil cookies[:session_id]
  end

  test "sign-in attempts are rate limited" do
    10.times { post session_path, params: { email_address: @member.email_address, password: "wrong" } }

    post session_path, params: { email_address: @member.email_address, password: "password123" }
    assert_redirected_to new_session_path
    assert_nil cookies[:session_id]
    follow_redirect!
    assert_select ".flash--alert", /Too many attempts/

    travel 4.minutes do
      post session_path, params: { email_address: @member.email_address, password: "password123" }
      assert_redirected_to root_url
    end
  end

  test "sign out" do
    sign_in_as(@member)

    delete session_path

    assert_redirected_to new_session_path
    assert_empty cookies[:session_id]
    get root_path
    assert_redirected_to new_session_path
  end
end
