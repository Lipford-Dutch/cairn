require "test_helper"

class MemberAvatarTest < ActiveSupport::TestCase
  setup { @pat = members(:person) }

  test "a raster picture is kept" do
    @pat.avatar.attach(io: file_fixture("photo.png").open, filename: "me.png")
    assert @pat.save
    assert @pat.reload.avatar?
  end

  test "an SVG is refused, even named as a PNG" do
    @pat.avatar.attach(io: file_fixture("drawing.svg").open, filename: "me.png")
    assert_not @pat.valid?
    assert_includes @pat.errors[:avatar].join, "PNG, JPEG, WebP or GIF"
  end

  test "a picture over 5 MB is refused" do
    big = file_fixture("photo.png").binread + ("\0" * Member::AVATAR_MAX_SIZE)
    @pat.avatar.attach(io: StringIO.new(big), filename: "me.png")
    assert_not @pat.valid?
    assert_includes @pat.errors[:avatar].join, "5 MB"
  end

  test "title, location and status are optional and kept short" do
    assert @pat.update(title: "  Site   lead ", location: "", status: "On site today")
    assert_equal "Site lead", @pat.title
    assert_nil @pat.location
    assert_not @pat.update(status: "x" * 141)
    assert_not @pat.update(title: "x" * 101)
  end

  test "removing the picture shows the initials again" do
    @pat.avatar.attach(io: file_fixture("photo.png").open, filename: "me.png")
    @pat.save!
    @pat.remove_avatar
    assert_not @pat.reload.avatar?
  end
end
