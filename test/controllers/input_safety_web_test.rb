require "test_helper"

# The same input rules on the web: an unreadable date on a form is an error
# and the saved date stays; a long search is refused; a title with markup
# shows as typed in the page title.
class InputSafetyWebTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as members(:person)
    @card = cards(:frame_walls)
    @card.update!(due_on: Date.new(2026, 12, 25))
  end

  test "an unreadable date on the card form is refused and the date kept" do
    patch project_card_path(projects(:alpha), @card), params: { card: { title: @card.title, due_on: "2026-02-30" } }
    assert_response :unprocessable_entity
    assert_match(/Due on must be a date/, response.body)
    assert_equal Date.new(2026, 12, 25), @card.reload.due_on
  end

  test "a search over the limit is refused with a message" do
    get search_path, params: { q: "x" * (Search::MAX_LENGTH + 1) }
    assert_response :unprocessable_entity
    assert_select "#search-error", text: /too long/
  end

  test "a title with markup is escaped once in the page title" do
    @card.revise(by: members(:person), title: %(Fix <b>"bold"</b> & more))
    get project_card_path(projects(:alpha), @card)
    title = response.body[%r{<title>(.*?)</title>}m, 1]
    assert_includes title, "Fix &lt;b&gt;&quot;bold&quot;&lt;/b&gt; &amp; more"
    assert_not_includes title, "&amp;lt;"
  end
end
