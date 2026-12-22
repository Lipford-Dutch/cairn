require "test_helper"

# Stored files from the outside: what a request with the wrong session, or
# none, gets back, and how a file that could run is sent.
class FilesTest < ActionDispatch::IntegrationTest
  setup do
    @pat = members(:person)
    @blob = upload_file("photo.png", by: @pat)
    @comment = messages(:kickoff).comment(by: @pat, body: "<p>Photo</p>#{embed(@blob)}")
    assert @comment.persisted?
  end

  test "a member on the project fetches the file" do
    sign_in_as members(:teammate)
    get file_url(@blob)
    assert_response :success
    assert_equal File.binread(file_fixture("photo.png")), response.body
    assert_equal "image/png", response.media_type
    assert_match(/\Ainline/, response.headers["Content-Disposition"])
  end

  test "a member not on the project cannot fetch the file" do
    sign_in_as members(:other)
    get file_url(@blob)
    assert_response :not_found
    assert_not_equal File.binread(file_fixture("photo.png")), response.body
  end

  test "without a session the file leads to sign-in" do
    get file_url(@blob)
    assert_redirected_to new_session_path
  end

  test "a removed member cannot fetch the file" do
    session = members(:removed).sessions.create!
    jar = ActionDispatch::TestRequest.create.cookie_jar
    jar.signed[:cairn_session_id] = session.cookie_value
    cookies["cairn_session_id"] = jar[:cairn_session_id]
    get file_url(@blob)
    assert_response :not_found
  end

  test "a file in a comment on a draft is as private as the draft" do
    blob = upload_file("notes.txt", by: @pat)
    comment = messages(:pats_draft).comment(by: @pat, body: embed(blob))
    assert comment.persisted?

    sign_in_as @pat
    get file_url(blob)
    assert_response :success
    [ members(:teammate), members(:owner) ].each do |member|
      sign_in_as member
      get file_url(blob)
      assert_response :not_found, member.name
      get project_message_path(projects(:alpha), messages(:kickoff))
      assert_no_match "notes.txt", response.body
    end
  end

  test "a just-uploaded file is its uploader's alone" do
    blob = upload_file("notes.txt", by: @pat)
    sign_in_as members(:owner)
    get file_url(blob)
    assert_response :not_found
    sign_in_as @pat
    get file_url(blob)
    assert_response :success
  end

  test "a made-up or tampered signed id is not found" do
    sign_in_as @pat
    get rails_service_blob_path("not-a-signed-id", "photo.png")
    assert_response :not_found
    get rails_service_blob_path(@blob.id.to_s, "photo.png")
    assert_response :not_found
  end

  test "Active Storage's own routes serve nothing, whoever asks" do
    signed = @blob.signed_id
    key = ActiveStorage.verifier.generate({ key: @blob.key, disposition: "inline", content_type: "image/png", service_name: "test" },
      purpose: :blob_key, expires_in: 5.minutes)
    paths = [
      "/rails/active_storage/blobs/redirect/#{signed}/photo.png",
      "/rails/active_storage/blobs/proxy/#{signed}/photo.png",
      "/rails/active_storage/blobs/#{signed}/photo.png",
      "/rails/active_storage/representations/redirect/#{signed}/x/photo.png",
      "/rails/active_storage/representations/proxy/#{signed}/x/photo.png",
      "/rails/active_storage/representations/#{signed}/x/photo.png",
      "/rails/active_storage/disk/#{key}/photo.png"
    ]
    [ nil, members(:other), @pat ].each do |member|
      sign_in_as member if member
      paths.each do |path|
        get path
        assert_response :not_found, "#{member&.name || "no one"}: #{path}"
      end
    end
    post "/rails/active_storage/direct_uploads", params: { blob: { filename: "a.txt", byte_size: 1, checksum: "x" } }
    assert_response :not_found
  end

  test "an uploaded HTML page and a scripted SVG are downloads that cannot run" do
    sign_in_as @pat
    [ [ "page.html", "text/html" ], [ "drawing.svg", "image/svg+xml" ], [ "page.html", "image/png" ] ].each do |name, declared|
      blob = upload_file(name, by: @pat, content_type: declared)
      assert messages(:kickoff).comment(by: @pat, body: embed(blob)).persisted?

      get file_url(blob)
      assert_response :success
      label = "#{name} as #{declared}"
      assert_equal "application/octet-stream", response.media_type, label
      assert_match(/\Aattachment;/, response.headers["Content-Disposition"], label)
      assert_equal "nosniff", response.headers["X-Content-Type-Options"], label
      assert_match(/sandbox/, response.headers["Content-Security-Policy"], label)
      assert_match(/default-src 'none'/, response.headers["Content-Security-Policy"], label)
    end
  end

  test "the page shows an image inline and any other file as a named download" do
    text = upload_file("notes.txt", by: @pat)
    messages(:kickoff).comment(by: @pat, body: embed(text))
    sign_in_as members(:teammate)
    get project_message_path(projects(:alpha), messages(:kickoff))
    assert_select ".comment__body img[src=?]", file_url(@blob)
    assert_select ".comment__body a.attachment__name[href=?]", file_url(text), text: "notes.txt"
    assert_no_match "/rails/active_storage", response.body
  end
end
