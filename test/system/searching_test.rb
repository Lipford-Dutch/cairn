require "application_system_test_case"

class SearchingTest < ApplicationSystemTestCase
  setup { SearchEntry.rebuild! }

  test "search from the header, narrow it and open a result in place" do
    card = cards(:hang_doors)
    card.comment(by: members(:person), body: "<p>The hinges came in</p>")
    sign_in members(:person)

    fill_in "Search", with: "hinge"
    find("header input[name=q]").send_keys(:enter)
    assert_selector "#search-count", text: "1 result"
    assert_selector ".search-result mark", text: "hinge"

    fill_in "Look for", with: "doors"
    find(".segmented__option", text: "Cards").click
    click_on "Search", match: :first
    assert_selector ".search-result", count: 1
    click_on "Hang the doors"
    assert_selector "h1", text: "Hang the doors"

    fill_in "Search", with: "hinges"
    find("header input[name=q]").send_keys(:enter)
    click_on "Comment on Hang the doors"
    assert_selector "h1", text: "Hang the doors"
    assert_selector "#comments", text: "The hinges came in"
  end
end
