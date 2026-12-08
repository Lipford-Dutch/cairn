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

  test "set a title, location and status" do
    patch profile_path, params: { member: { name: "Pat Person", title: "Site lead", location: "Orlando", status: "On site" } }
    assert_redirected_to profile_path
    @member.reload
    assert_equal [ "Site lead", "Orlando", "On site" ], [ @member.title, @member.location, @member.status ]

    get profile_path
    assert_select ".profile-card", /Site lead · Orlando/
  end

  test "upload a picture, see it everywhere the initials were, and remove it" do
    patch profile_path, params: { member: { avatar: fixture_file_upload("photo.png", "image/png") } }
    assert_redirected_to profile_path
    assert @member.reload.avatar?

    get profile_path
    src = member_avatar_path(@member, v: @member.avatar.blob.id)
    assert_select ".avatar--image img.avatar__image[src='#{src}']", minimum: 2 # the header and the preview
    assert_select "button", "Remove picture and show initials"

    delete profile_avatar_path
    assert_redirected_to profile_path
    assert_not @member.reload.avatar?
    get profile_path
    assert_select ".avatar--image", count: 0
    assert_select ".avatar[data-initials='PP']"
  end

  test "an SVG picture is refused and the saved one stays" do
    patch profile_path, params: { member: { avatar: fixture_file_upload("drawing.svg", "image/svg+xml") } }
    assert_response :unprocessable_entity
    assert_select ".form-errors", /PNG, JPEG, WebP or GIF/
    assert_select "img.avatar__image", count: 0
    assert_not @member.reload.avatar?
  end
end
