require "test_helper"

# Bookmarks on the web (v0.2): the list, the popover frame, and the ribbon
# that toggles one by Turbo Stream.
class BookmarksControllerTest < ActionDispatch::IntegrationTest
  setup do
    @pat = members(:person)
    @card = cards(:frame_walls)
    sign_in_as @pat
  end

  test "the list shows the member's bookmarks" do
    Bookmark.add!(@card, by: @pat)
    Bookmark.add!(projects(:alpha), by: @pat)
    get bookmarks_path
    assert_response :success
    assert_select "#bookmark-list .bookmark-row", 2
    assert_select "a[href=?]", project_card_path(projects(:alpha), @card), text: /Frame the walls/
  end

  test "the popover frame lists them without the page around it" do
    Bookmark.add!(@card, by: @pat)
    get bookmarks_path, headers: { "Turbo-Frame" => "bookmarks_popover" }
    assert_response :success
    assert_select "turbo-frame#bookmarks_popover .bookmark-row", 1
    assert_select "header", 0
  end

  test "bookmarking by Turbo Stream swaps the ribbon" do
    assert_difference -> { @pat.bookmarks.count }, 1 do
      post bookmarks_path, params: { bookmarkable_type: "Card", bookmarkable_id: @card.id }, as: :turbo_stream
    end
    assert_response :success
    assert_match %(<turbo-stream action="replace" target="bookmark_button_card_#{@card.id}">), response.body
    assert_match "Remove bookmark", response.body

    bookmark = @pat.bookmarks.sole
    assert_difference -> { @pat.bookmarks.count }, -1 do
      delete bookmark_path(bookmark), as: :turbo_stream
    end
    assert_match "Bookmark this card", response.body
    assert_match %(<turbo-stream action="remove" target="bookmark_#{bookmark.id}">), response.body
  end

  test "without Turbo it goes back" do
    post bookmarks_path, params: { bookmarkable_type: "Project", bookmarkable_id: projects(:alpha).id }
    assert_redirected_to bookmarks_path
  end

  test "a show page carries the ribbon for its record" do
    get project_card_path(projects(:alpha), @card)
    assert_select "#bookmark_button_card_#{@card.id} button[aria-label='Bookmark this card']"
    Bookmark.add!(@card, by: @pat)
    get project_card_path(projects(:alpha), @card)
    assert_select "#bookmark_button_card_#{@card.id} button[aria-label='Remove bookmark'][aria-pressed=true]"
    get project_path(projects(:alpha))
    assert_select "#bookmark_button_project_#{projects(:alpha).id}"
    get projects_path
    assert_select ".bookmark-button", 0
  end

  test "signed out, every bookmark route asks for sign-in" do
    sign_out
    get bookmarks_path
    assert_redirected_to new_session_path
    post bookmarks_path, params: { bookmarkable_type: "Card", bookmarkable_id: @card.id }
    assert_redirected_to new_session_path
    assert_equal 0, Bookmark.count
  end
end
