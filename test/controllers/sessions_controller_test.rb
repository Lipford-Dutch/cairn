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
    assert cookies[:cairn_session_id].present?
  end

  test "the session cookie expires with the session, and moves on with use" do
    post session_path, params: { email_address: @member.email_address, password: "password123" }
    assert_match(/expires=#{Regexp.escape(30.days.from_now.utc.strftime("%a, %d %b %Y"))}/i, response.headers["Set-Cookie"].to_s)

    travel 20.days
    get profile_path
    assert_response :success
    assert_match(/cairn_session_id=.*expires=#{Regexp.escape(30.days.from_now.utc.strftime("%a, %d %b %Y"))}/i, response.headers["Set-Cookie"].to_s)

    travel 31.days
    get profile_path
    assert_redirected_to new_session_path
  end

  test "wrong password does not sign in" do
    post session_path, params: { email_address: @member.email_address, password: "wrong" }

    assert_response :unprocessable_entity
    assert_nil cookies[:cairn_session_id]
    assert_select ".flash--alert", /do not match/
    # B44: the email address typed is still there to correct the password.
    assert_select "input[name=email_address][value=?]", @member.email_address
  end

  test "a removed member cannot sign in" do
    post session_path, params: { email_address: "rory@example.com", password: "password123" }
    assert_response :unprocessable_entity
    assert_nil cookies[:cairn_session_id]
  end

  test "sign-in attempts are rate limited" do
    10.times { post session_path, params: { email_address: @member.email_address, password: "wrong" } }

    post session_path, params: { email_address: @member.email_address, password: "password123" }
    assert_redirected_to new_session_path
    assert_nil cookies[:cairn_session_id]
    follow_redirect!
    assert_select ".flash--alert", /Too many attempts/

    travel 4.minutes do
      post session_path, params: { email_address: @member.email_address, password: "password123" }
      assert_redirected_to root_url
    end
  end

  test "sign-in attempts at one account are limited however many addresses they come from" do
    from = ->(n) { { "REMOTE_ADDR" => "203.0.113.#{n}" } }
    30.times do |n|
      typed = n.even? ? @member.email_address : " #{@member.email_address.upcase} "
      post session_path, params: { email_address: typed, password: "wrong" }, env: from.(n)
      assert_response :unprocessable_entity
    end
    post session_path, params: { email_address: @member.email_address, password: "password123" }, env: from.(100)
    assert_redirected_to new_session_path
    assert_nil cookies[:cairn_session_id]

    post session_path, params: { email_address: members(:teammate).email_address, password: "password123" }, env: from.(101)
    assert_redirected_to root_url, "another account is not held up"
  end

  test "an account held up from several addresses opens again after three minutes, and no other is held up meanwhile" do
    freeze_time
    3.times { |n| 10.times { post session_path, params: { email_address: @member.email_address, password: "wrong" }, env: { "REMOTE_ADDR" => "203.0.113.#{n}" } } }
    sign_in = ->(member, n) { post session_path, params: { email_address: member.email_address, password: "password123" }, env: { "REMOTE_ADDR" => "198.51.100.#{n}" } }

    travel 179.seconds
    sign_in.(@member, 1)
    assert_redirected_to new_session_path
    sign_in.(members(:teammate), 2)
    assert_redirected_to root_url
    delete session_path

    travel 2.seconds
    sign_in.(@member, 3)
    assert_redirected_to root_url
  end

  test "attempts that name no account are limited by address alone" do
    30.times { |n| post session_path, params: { password: "x" }, env: { "REMOTE_ADDR" => "203.0.113.#{n}" } }
    post session_path, params: { password: "x" }, env: { "REMOTE_ADDR" => "203.0.113.200" }
    assert_response :unprocessable_entity
  end

  test "sign out" do
    sign_in_as(@member)

    delete session_path

    assert_redirected_to new_session_path
    assert_empty cookies[:cairn_session_id]
    get root_path
    assert_redirected_to new_session_path
  end

  test "signing in writes cairn_session_id and not session_id" do
    post session_path, params: { email_address: @member.email_address, password: "password123" }
    assert cookies[:cairn_session_id].present?
    assert_nil cookies[:session_id]
    assert_match(/cairn_session_id=[^;]+;.*httponly/i, response.headers["Set-Cookie"].to_s)
  end

  test "an old session_id cookie still signs in, for one release, and is swapped for cairn_session_id" do
    sign_in_with_legacy_cookie_as(@member)
    get profile_path
    assert_response :success
    assert cookies[:cairn_session_id].present?
    assert_empty cookies[:session_id]

    get profile_path
    assert_response :success, "the new cookie carries on"
  end

  test "cairn_session_id comes first: an ended one is not rescued by an old session_id" do
    sign_in_with_legacy_cookie_as(members(:other))
    newer = @member.sessions.create!
    set_signed_cookie(:cairn_session_id, newer.cookie_value)
    get profile_path
    assert_response :success
    assert_select "body", /#{Regexp.escape(@member.name)}/

    newer.destroy
    get profile_path
    assert_redirected_to new_session_path
  end

  test "a cookie that is not text is no session, not an error" do
    get profile_path, headers: { "Cookie" => "cairn_session_id=%FF" }
    assert_redirected_to new_session_path
    get profile_path, headers: { "Cookie" => "session_id=%FF" }
    assert_redirected_to new_session_path
  end

  test "an ended, unknown or forged session cookie is refused" do
    ended = @member.sessions.create!
    ended.destroy
    set_signed_cookie(:cairn_session_id, ended.cookie_value)
    get profile_path
    assert_redirected_to new_session_path

    set_signed_cookie(:cairn_session_id, 0)
    get profile_path
    assert_redirected_to new_session_path

    cookies[:cairn_session_id] = @member.sessions.create!.id.to_s
    get profile_path
    assert_redirected_to new_session_path

    cookies.delete("cairn_session_id")
    ended = @member.sessions.create!
    ended.destroy
    set_signed_cookie(:session_id, ended.cookie_value)
    get profile_path
    assert_redirected_to new_session_path
  end

  test "signing out clears both cookies" do
    sign_in_with_legacy_cookie_as(@member)
    session_id = Current.session.id
    set_signed_cookie(:cairn_session_id, session_id)

    delete session_path
    assert_redirected_to new_session_path
    assert_empty cookies[:cairn_session_id]
    assert_empty cookies[:session_id]
    assert_not Session.exists?(session_id)
  end

  test "another app's session_id cookie on the same host is left alone" do
    cookies[:session_id] = "another-apps-session"
    post session_path, params: { email_address: @member.email_address, password: "password123" }
    assert_equal "another-apps-session", cookies[:session_id]

    delete session_path
    assert_equal "another-apps-session", cookies[:session_id]
    assert_empty cookies[:cairn_session_id]
  end
end
