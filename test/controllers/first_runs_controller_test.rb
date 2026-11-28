require "test_helper"

class FirstRunsControllerTest < ActionDispatch::IntegrationTest
  def empty_install
    Session.delete_all
    Invitation.delete_all
    Member.delete_all
  end

  def owner_params
    { member: { name: "First Person", email_address: "first@example.com", password: "firstpass", password_confirmation: "firstpass" } }
  end

  test "the first visit to a new install leads to setup, which creates the owner" do
    empty_install

    get root_path
    assert_redirected_to new_first_run_path
    get new_session_path
    assert_redirected_to new_first_run_path

    get new_first_run_path
    assert_response :success

    post first_run_path, params: owner_params
    assert_redirected_to root_path
    owner = Member.sole
    assert owner.owner?
    assert_equal "First Person", owner.name

    follow_redirect!
    assert_response :success
  end

  test "setup shows errors and creates no one when details are invalid" do
    empty_install
    post first_run_path, params: { member: owner_params[:member].merge(password_confirmation: "nope") }
    assert_response :unprocessable_entity
    assert_select ".form-errors"
    assert Member.first_run?
  end

  test "setup is closed once an owner exists" do
    get new_first_run_path
    assert_redirected_to new_session_path

    assert_no_difference("Member.count") { post first_run_path, params: owner_params }
    assert_redirected_to new_session_path
  end
end
