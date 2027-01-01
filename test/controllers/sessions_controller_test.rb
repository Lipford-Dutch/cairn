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

  test "the way back also works for an address whose letters arrived uncoded, and leads nowhere else" do
    { search_path => "q=Zo\xC3\xAB", command_palette_path => "q=Zo\xC3\xAB", profile_path => "from=//example.com/\xC3\xAB",
      "//example.com/\xC3\xAB" => "" }.each do |path, query|
      reset!
      get root_path, env: { "PATH_INFO" => path.b, "QUERY_STRING" => query.b }
      next assert_response(:not_found) if path.start_with?("//")

      assert_redirected_to new_session_path, path
      post session_path, params: { email_address: @member.email_address, password: "password123" }
      assert_redirected_to "http://www.example.com#{path}?#{query.b.gsub("\xC3\xAB".b, "%C3%AB")}"
    end
  end

  test "a page asks whether it is still for the member it was made for, and learns only yes or no" do
    ask = ->(member) { get session_path(member: member); assert_empty response.body; response.status }
    assert_equal 403, ask.(@member.id)
    assert_nil session[:return_to_after_authenticating]

    post session_path, params: { email_address: @member.email_address, password: "password123" }
    assert_equal 204, ask.(@member.id)
    assert_equal [ 403 ], [ members(:owner).id, "", nil, 0 ].map(&ask).uniq

    @member.sessions.update_all(updated_at: 31.days.ago)
    assert_equal 403, ask.(@member.id)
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
    # The email address typed is still there to correct the password.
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

  test "a session_id cookie, or one that holds a session's number, asks to sign in again" do
    from_before = @member.sessions.create!
    from_before.update_column(:token, nil)
    %i[ session_id cairn_session_id ].each do |name|
      set_signed_cookie(name, from_before.id)
      get profile_path
      assert_redirected_to new_session_path, name
      cookies.delete(name.to_s)
    end

    post session_path, params: { email_address: @member.email_address, password: "password123" }
    assert_redirected_to profile_url
    get profile_path
    assert_response :success
  end

  test "a cookie that is not text is no session, not an error" do
    get profile_path, headers: { "Cookie" => "cairn_session_id=%FF" }
    assert_redirected_to new_session_path
  end

  test "an ended, unknown or forged session cookie is refused" do
    ended = @member.sessions.create!
    ended.destroy
    set_signed_cookie(:cairn_session_id, ended.token)
    get profile_path
    assert_redirected_to new_session_path

    set_signed_cookie(:cairn_session_id, 0)
    get profile_path
    assert_redirected_to new_session_path

    cookies[:cairn_session_id] = @member.sessions.create!.id.to_s
    get profile_path
    assert_redirected_to new_session_path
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
