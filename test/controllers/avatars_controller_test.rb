require "test_helper"

class AvatarsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @pat = members(:person)
    @pat.avatar.attach(io: file_fixture("photo.png").open, filename: "pat.png")
    @pat.save!
  end

  test "a signed-in member gets the picture inline from Cairn, with safe headers" do
    sign_in_as members(:other)
    get member_avatar_path(@pat, v: @pat.avatar.blob.id)

    assert_response :success
    assert_equal "image/png", response.media_type
    assert_match(/\Ainline/, response.headers["Content-Disposition"])
    assert_equal "nosniff", response.headers["X-Content-Type-Options"]
    assert_match "sandbox", response.headers["Content-Security-Policy"]
    assert_match "private", response.headers["Cache-Control"]
    assert_match "max-age=31556952", response.headers["Cache-Control"]
    assert_equal file_fixture("photo.png").binread, response.body
  end

  test "an unversioned URL is not cached for long" do
    sign_in_as @pat
    get member_avatar_path(@pat)
    assert_response :success
    assert_no_match "max-age=31556952", response.headers["Cache-Control"].to_s
  end

  test "signed out, there is no picture" do
    get member_avatar_path(@pat)
    assert_redirected_to new_session_path
  end

  test "a member with no picture has none to fetch" do
    sign_in_as @pat
    get member_avatar_path(members(:other))
    assert_response :not_found
  end

  test "bytes that are not the image they claim are never shown" do
    blob = @pat.avatar.blob
    File.write(blob.service.path_for(blob.key), "<svg xmlns='http://www.w3.org/2000/svg'><script>alert(1)</script></svg>")
    sign_in_as @pat
    get member_avatar_path(@pat)
    assert_response :not_found
  end

  test "the picture is not reachable as a stored file through the item route" do
    sign_in_as members(:other)
    get rails_service_blob_path(@pat.avatar.blob.signed_id, "pat.png")
    assert_response :not_found
  end
end
