require "test_helper"

# Bookmarks (v0.2): made only on what the member can see, personal, and
# listed only while Access still lets the member see what they point at.
class BookmarkTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @sam = members(:teammate)
  end

  test "each bookmarkable kind can be bookmarked and is listed newest first" do
    records = [ projects(:alpha), boards(:alpha_board), cards(:frame_walls), todo_lists(:punch), todos(:nails),
                messages(:kickoff), notes(:spec) ]
    records.each { |record| Bookmark.add!(record, by: @pat) }

    listed = Bookmark.visible_to(@pat)
    assert_equal records.reverse, listed.map(&:bookmarkable)
    assert_equal [ "Note", "Message", "To-do", "To-do list", "Card", "Board", "Project" ], listed.map(&:kind_name)
    assert_equal "/projects/#{projects(:alpha).id}/cards/#{cards(:frame_walls).id}", Bookmark.for(cards(:frame_walls), @pat).path
    assert_equal "/projects/#{projects(:alpha).id}", Bookmark.for(projects(:alpha), @pat).path
  end

  test "adding twice keeps one bookmark, and toggling takes it off" do
    first = Bookmark.add!(cards(:frame_walls), by: @pat)
    assert_equal first, Bookmark.add!(cards(:frame_walls), by: @pat)
    assert_nil Bookmark.toggle!(cards(:frame_walls), by: @pat)
    assert_not Bookmark.exists?(first.id)
    assert Bookmark.toggle!(cards(:frame_walls), by: @pat)
  end

  test "bookmarks are personal" do
    Bookmark.add!(cards(:frame_walls), by: @pat)
    assert_empty Bookmark.visible_to(@sam)
    assert_nil Bookmark.for(cards(:frame_walls), @sam)
  end

  test "nothing a member cannot see can be bookmarked" do
    [ projects(:beta), cards(:beta_card), todos(:hidden), messages(:pats_draft) ].each do |record|
      by = record == messages(:pats_draft) ? @sam : @pat
      assert_raises(NotAllowed) { Bookmark.add!(record, by: by) }
    end
    assert_raises(NotAllowed) { Bookmark.add!(steps(:layout), by: @pat) }
    assert_raises(NotAllowed) { Bookmark.add!(cards(:frame_walls), by: members(:removed)) }
    assert_equal 0, Bookmark.count
  end

  test "a bookmark on something the member has since lost is silently left out" do
    Bookmark.add!(cards(:frame_walls), by: @sam)
    Bookmark.add!(notes(:spec), by: @sam)
    memberships(:sam_on_alpha).destroy

    assert_empty Bookmark.visible_to(@sam)
    assert_equal 2, Bookmark.where(member: @sam).count
  end

  test "a bookmark on a deleted item is left out" do
    bookmark = Bookmark.add!(todos(:nails), by: @pat)
    bookmark.update_columns(bookmarkable_id: 0)
    assert_empty Bookmark.visible_to(@pat)
  end

  test "only known types and whole-number ids are looked up" do
    assert_equal cards(:frame_walls), Bookmark.find_bookmarkable("Card", cards(:frame_walls).id.to_s)
    assert_nil Bookmark.find_bookmarkable("Member", @pat.id)
    assert_nil Bookmark.find_bookmarkable("Kernel", 1)
    assert_nil Bookmark.find_bookmarkable("Card", "1 OR 1=1")
    assert_nil Bookmark.find_bookmarkable("Card", { "id" => 1 })
  end

  test "a removed member's bookmarks go with nothing to show" do
    Bookmark.add!(cards(:frame_walls), by: @sam)
    @sam.update!(removed_at: Time.current)
    assert_empty Bookmark.visible_to(@sam)
  end

  test "trashed items are hidden from bookmarks and cannot be bookmarked" do
    card = cards(:frame_walls)
    Bookmark.add!(card, by: @pat)
    assert_equal [ card ], Bookmark.visible_to(@pat).map(&:bookmarkable)

    card.trash!(by: @pat)
    assert_empty Bookmark.visible_to(@pat)
    assert_raises(NotAllowed) { Bookmark.add!(card, by: @sam) }
  end
end
