require "test_helper"

class UploadTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
  end

  test "a file over the configured limit is refused before any bytes are sent" do
    with_limit(1.kilobyte) do
      error = assert_raises(Upload::TooBig) do
        Upload.start(by: @pat, filename: "big.bin", byte_size: 1.kilobyte + 1, checksum: "x", content_type: "application/octet-stream")
      end
      assert_equal "big.bin is larger than the 1 KB limit", error.message
      assert Upload.start(by: @pat, filename: "ok.bin", byte_size: 1.kilobyte, checksum: "x").persisted?
    end
  end

  test "a member may have at most ten of the largest files waiting unattached" do
    with_limit(1.kilobyte) do
      10.times { |i| Upload.start(by: @pat, filename: "#{i}.bin", byte_size: 1.kilobyte, checksum: "x") }
      error = assert_raises(Upload::TooBig) { Upload.start(by: @pat, filename: "more.bin", byte_size: 1, checksum: "x") }
      assert_match(/more than 10 KB of your files waiting/, error.message)

      # Someone else's uploads are theirs to count.
      assert Upload.start(by: members(:other), filename: "theirs.bin", byte_size: 1.kilobyte, checksum: "x").persisted?

      # Files saved into an item, or older than a day, no longer wait.
      ActiveStorage::Blob.where(filename: "0.bin").update_all(created_at: 25.hours.ago)
      assert Upload.start(by: @pat, filename: "next.bin", byte_size: 1.kilobyte, checksum: "x").persisted?
    end
  end

  test "a size must be a positive whole number" do
    [ -1, 0, "-3", "x", "2.5", nil ].each do |size|
      assert_raises(Upload::Refused, size.inspect) { Upload.start(by: @pat, filename: "a.txt", byte_size: size, checksum: "x") }
    end
    assert_equal 12, Upload.start(by: @pat, filename: "a.txt", byte_size: "12", checksum: "x").byte_size
  end

  test "an unattached file older than a day is no one's, and cannot be attached" do
    blob = upload_file("notes.txt", by: @pat)
    blob.update_column(:created_at, 25.hours.ago)
    assert_not Access.new(@pat).see_file?(blob)
    assert_not messages(:kickoff).comment(by: @pat, body: embed(blob)).persisted?
  end

  test "the limit comes from configuration" do
    assert_equal Rails.configuration.x.max_file_size, Upload.limit
    assert_equal 25.megabytes, Upload.limit
  end

  test "a removed member cannot upload" do
    assert_raises(NotAllowed) { Upload.start(by: members(:removed), filename: "a.txt", byte_size: 1, checksum: "x") }
    assert_raises(NotAllowed) { Upload.start(by: nil, filename: "a.txt", byte_size: 1, checksum: "x") }
  end

  test "an unattached file is the uploader's alone; once on an item, it is whoever sees the item's" do
    blob = upload_file("notes.txt", by: @pat)
    assert Access.new(@pat).see_file?(blob)
    assert_not Access.new(members(:teammate)).see_file?(blob)
    assert_not Access.new(members(:owner)).see_file?(blob)

    messages(:kickoff).comment(by: @pat, body: embed(blob))
    assert Access.new(members(:teammate)).see_file?(blob)
    assert Access.new(members(:owner)).see_file?(blob)
    assert_not Access.new(members(:other)).see_file?(blob)
    assert_not Access.new(members(:removed)).see_file?(blob)
  end

  test "a file from one project cannot be carried into another by its signed id" do
    blob = upload_file("notes.txt", by: members(:other))
    cards(:beta_card).revise(by: members(:other), description: embed(blob))

    card = cards(:frame_walls)
    assert_not card.revise(by: @pat, description: "<p>Mine now</p>#{embed(blob)}")
    assert_match "cannot be attached here", card.errors.full_messages.to_sentence
    comment = messages(:kickoff).comment(by: @pat, body: embed(blob))
    assert_not comment.persisted?
  end

  test "someone else's fresh upload cannot be attached by a member who cannot see it" do
    blob = upload_file("notes.txt", by: members(:other))
    assert_not messages(:kickoff).comment(by: @pat, body: embed(blob)).persisted?
  end

  test "a file can move between items of the same project" do
    blob = upload_file("photo.png", by: @pat)
    assert cards(:frame_walls).revise(by: @pat, description: embed(blob))
    assert todos(:nails).revise(by: members(:teammate), notes: embed(blob))
  end

  test "a file in someone else's draft cannot be carried out of it by its signed id, even within the project" do
    blob = upload_file("notes.txt", by: @pat)
    draft = messages(:pats_draft)
    assert draft.revise(by: @pat, body: embed(blob))
    sam = members(:teammate)

    card = cards(:frame_walls)
    assert_not card.revise(by: sam, description: embed(blob))
    assert_match(/has a file that cannot be attached here: notes.txt/, card.errors.full_messages.to_sentence)
    assert card.reload.revise(by: @pat, description: embed(blob)), "its author may"
  end

  test "a file only on an item in the trash cannot be carried out of it by its signed id" do
    blob = upload_file("notes.txt", by: @pat)
    card = cards(:frame_walls)
    assert card.revise(by: @pat, description: embed(blob))
    card.trash!(by: @pat)
    assert_not messages(:kickoff).comment(by: @pat, body: embed(blob)).persisted?

    card.restore_from_trash!(by: @pat)
    assert messages(:kickoff).comment(by: @pat, body: embed(blob)).persisted?
  end

  test "images are shown inline only when their bytes agree; everything else is a download" do
    png = upload_file("photo.png", by: @pat)
    assert_equal [ "image/png", "inline" ], serving(png)
    %w[ page.html drawing.svg notes.txt ].each do |name|
      assert_equal [ "application/octet-stream", "attachment" ], serving(upload_file(name, by: @pat)), name
    end
    disguised = upload_file("page.html", by: @pat, content_type: "image/png")
    assert_equal [ "application/octet-stream", "attachment" ], serving(disguised)
  end

  private
    def serving(blob)
      serving = Upload::Serving.new(blob)
      [ serving.content_type, serving.disposition ]
    end

    def with_limit(bytes)
      before = Rails.configuration.x.max_file_size
      Rails.configuration.x.max_file_size = bytes
      yield
    ensure
      Rails.configuration.x.max_file_size = before
    end
end
