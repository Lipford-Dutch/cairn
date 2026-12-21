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

  test "cards come first, done work can be left out, archived projects are marked, and More results pages on" do
    pat = members(:person)
    card = columns(:alpha_todo).add_card(by: pat, title: "Flashing")
    card.add_step(by: pat, title: "Flashing flashing flashing")
    finished = todo_lists(:punch).add_todo(by: pat, title: "Flashing check")
    finished.complete!(by: pat)
    52.times { |i| card.comment(by: pat, body: "<p>Flashing note #{i}</p>") }
    old = cards(:archived_card)
    old.update_column(:title, "Flashing on the old job")
    SearchEntry.refresh(old)
    sign_in pat

    visit search_path(q: "flashing")
    assert_selector ".search-result:first-child .search-result__kind", text: "Card"
    assert_selector "#search-count", text: "The best 50 results. Add words to narrow them, or see more below."
    assert_selector ".search-result__archived", text: "Archived project"
    click_on "More results"
    assert_selector "#search-count", text: /\AResults 51 to \d+\.\z/

    visit search_path(q: "flashing check")
    assert_selector ".search-result", count: 1
    find(".search-form__status .segmented__option", text: "Open").click
    click_on "Search", match: :first
    assert_selector "#search-count", text: "Nothing found."
    find(".search-form__status .segmented__option", text: "Done").click
    click_on "Search", match: :first
    assert_selector ".search-result", count: 1, text: "Flashing check"
  end
end
