require "test_helper"

# There is no open sign-up: the only way in for a new person is an invite link.
class NoSignUpTest < ActionDispatch::IntegrationTest
  test "no route creates a member without an invite or setup" do
    [ "/sign_up", "/signup", "/register", "/members/new", "/users/new" ].each do |path|
      assert_not routable?(:get, path), "GET #{path} should not be routed"
    end
    assert_not routable?(:post, "/members"), "POST /members should not be routed"
  end

  test "the sign-in page offers no sign-up" do
    get new_session_path
    assert_select "a", text: /sign.?up|register|create.+account/i, count: 0
    assert_select "a[href*='join'], a[href*='setup']", count: 0
  end

  test "pages a signed-in member sees offer no sign-up" do
    sign_in_as members(:owner)
    [ root_path, profile_path, members_path ].each do |path|
      get path
      assert_select "a", text: /sign.?up|register/i, count: 0
    end
  end

  private
    def routable?(verb, path)
      Rails.application.routes.recognize_path(path, method: verb)
      true
    rescue ActionController::RoutingError
      false
    end
end
