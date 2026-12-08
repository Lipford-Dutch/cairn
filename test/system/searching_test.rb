require "application_system_test_case"

class SearchingTest < ApplicationSystemTestCase
  setup { SearchEntry.rebuild! }

  test "search from the header, narrow it and open a result in place" do
    card = cards(:hang_doors)
    card.comment(by: members(:person), body: "<p>The hinges came in</p>")
    sign_in members(:person)

    find("a.header-tools__jump").click
    find("#command-palette-q").send_keys("hinge")
    find("#command-palette-q").send_keys([ :control, :enter ])
    assert_selector "#search-count", text: "1 result"
    assert_selector ".search-result mark", text: "hinge"

    fill_in "Look for", with: "doors"
    find(".segmented__option", text: "Cards").click
    click_on "Search", match: :first
    assert_selector ".search-result", count: 1
    click_on "Hang the doors"
    assert_selector "h1", text: "Hang the doors"

    find("a.header-tools__jump").click
    find("#command-palette-q").send_keys("hinges")
    within("dialog.command-palette") { click_on "Search everything for “hinges”" }
    click_on "Comment on Hang the doors"
    assert_selector "h1", text: "Hang the doors"
    assert_selector "#comments", text: "The hinges came in"
  end
end
