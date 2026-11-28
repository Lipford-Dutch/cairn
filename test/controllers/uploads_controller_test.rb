require "test_helper"

# Starting an upload, the way the editor does: signed in, under the limit.
class UploadsControllerTest < ActionDispatch::IntegrationTest
  def blob_params(byte_size: 25, **extra)
    { blob: { filename: "notes.txt", byte_size: byte_size, checksum: OpenSSL::Digest::MD5.base64digest("x" * byte_size.to_i.clamp(0, 100)),
      content_type: "text/plain", **extra } }
  end

  test "a signed-in member starts an upload and sends the bytes" do
    sign_in_as members(:person)
    post rails_direct_uploads_path, params: blob_params(metadata: { uploaded_by_id: members(:owner).id }), as: :json
    assert_response :success
    json = response.parsed_body
    blob = ActiveStorage::Blob.find_signed!(json["signed_id"])
    assert_equal members(:person).id, Upload.uploader_id(blob)

    put json["direct_upload"]["url"], params: "x" * 25, headers: json["direct_upload"]["headers"]
    assert_response :no_content
    assert_equal "x" * 25, blob.download
  end

  test "the bytes sent must match the size declared" do
    sign_in_as members(:person)
    post rails_direct_uploads_path, params: blob_params, as: :json
    json = response.parsed_body
    put json["direct_upload"]["url"], params: "x" * 2.kilobytes, headers: json["direct_upload"]["headers"]
    assert_response :unprocessable_content
  end

  test "a file over the limit is refused on the server" do
    sign_in_as members(:person)
    assert_no_difference -> { ActiveStorage::Blob.count } do
      post rails_direct_uploads_path, params: blob_params(byte_size: Upload.limit + 1), as: :json
    end
    assert_response :unprocessable_content
    assert_match "limit", response.parsed_body["error"]
  end

  test "a size that is not a positive whole number is refused" do
    sign_in_as members(:person)
    [ -5, 0, "abc", "12abc", "1.5", "" ].each do |size|
      assert_no_difference -> { ActiveStorage::Blob.count } do
        post rails_direct_uploads_path, params: blob_params(byte_size: size), as: :json
      end
      assert_response :unprocessable_content, size.inspect
      assert_match "no size", response.parsed_body["error"]
    end
  end

  test "without a session nothing is uploaded" do
    assert_no_difference -> { ActiveStorage::Blob.count } do
      post rails_direct_uploads_path, params: blob_params, as: :json
    end
    assert_response :redirect
  end
end
