require "test_helper"

class HomeControllerTest < ActionDispatch::IntegrationTest
  test "home page renders inside the layout" do
    get root_path
    assert_response :success
    assert_select "a.skip-link[href='#main']"
    assert_select "main#main h1", "Welcome to pmb"
  end

  test "health check returns 200" do
    get rails_health_check_path
    assert_response :success
  end
end
