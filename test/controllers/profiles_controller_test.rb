require "test_helper"

class ProfilesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @member = members(:person)
    sign_in_as @member
  end

  test "change your name" do
    get profile_path
    assert_response :success

    patch profile_path, params: { member: { name: "Pat Renamed" } }
    assert_redirected_to profile_path
    assert_equal "Pat Renamed", @member.reload.name
  end

  test "a blank name is refused" do
    patch profile_path, params: { member: { name: " " } }
    assert_response :unprocessable_entity
    assert_equal "Pat Person", @member.reload.name
  end

  test "change your password with the current one" do
    patch password_path, params: { member: { current_password: "password123", password: "newpass123", password_confirmation: "newpass123" } }
    assert_redirected_to profile_path
    assert @member.reload.authenticate("newpass123")

    get profile_path
    assert_response :success, "the session that changed the password stays signed in"
  end

  test "a wrong current password is refused" do
    patch password_path, params: { member: { current_password: "wrong", password: "newpass123", password_confirmation: "newpass123" } }
    assert_response :unprocessable_entity
    assert_select ".form-errors"
    assert @member.reload.authenticate("password123")
  end
end
