require "test_helper"

class HomeControllerTest < ActionDispatch::IntegrationTest
  test "home page renders inside the layout for a signed-in member" do
    sign_in_as members(:person)
    get root_path
    assert_response :success
    assert_select "a.skip-link[href='#main']"
    assert_select "main#main h1", "Welcome to pmb"
    assert_select ".site-nav a", text: "Members", count: 0
  end

  test "the owner's nav links to members" do
    sign_in_as members(:owner)
    get root_path
    assert_select ".site-nav a[href='#{members_path}']", "Members"
  end

  test "home page needs a session" do
    get root_path
    assert_redirected_to new_session_path
  end

  test "health check returns 200" do
    get rails_health_check_path
    assert_response :success
  end
end
