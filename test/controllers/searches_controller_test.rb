require "test_helper"

# The search page: signed in only, finds only what the member can see, and
# opens each result where it lives.
class SearchesControllerTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  setup do
    @pat = members(:person)
    @card = cards(:frame_walls)
    @card.revise(by: @pat, description: "<p>Use <em>pressure-treated</em> plates</p>")
    @comment = @card.comment(by: @pat, body: "<p>Pressure check done</p>")
    @step = @card.add_step(by: @pat, title: "Pressure wash")
    cards(:beta_card).revise(by: members(:other), title: "Pressure secret")
    sign_in_as @pat
  end

  test "signed out, the page asks you to sign in" do
    sign_out
    get search_path(q: "pressure")
    assert_redirected_to new_session_path
  end

  test "results show the matching text and open each item in place" do
    get search_path(q: "pressure")
    assert_response :success
    assert_select "#search-count", "3 results."
    assert_select "##{dom_id(@card, :search)} a[href=?]", project_card_path(projects(:alpha), @card), text: "Frame the walls"
    assert_select "##{dom_id(@card, :search)} .search-result__excerpt mark", "pressure"
    assert_select "##{dom_id(@step, :search)} a[href=?]", project_card_path(projects(:alpha), @card, anchor: dom_id(@step))
    assert_select "##{dom_id(@comment, :search)} a[href=?]", project_card_path(projects(:alpha), @card, anchor: dom_id(@comment)),
      text: "Comment on Frame the walls"
    assert_no_match "Pressure secret", response.body
  end

  test "a project you are not on cannot be searched or named" do
    get search_path(q: "pressure", project_id: projects(:beta).id)
    assert_response :success
    assert_select "#search-count", "Nothing found."
    assert_select "select#project_id option", text: projects(:beta).name, count: 0
  end

  test "a long search pages, says so in two sentences, and marks archived projects" do
    52.times { |i| columns(:alpha_todo).add_card(by: @pat, title: "Shiplap #{i}") }
    old = cards(:archived_card)
    old.update_column(:title, "Shiplap from before")
    SearchEntry.refresh(old)

    get search_path(q: "shiplap")
    assert_select "#search-count", "The best 50 results. Add words to narrow them, or see more below."
    assert_select "a#search-more[href=?]", search_path(q: "shiplap", page: 2)

    get search_path(q: "shiplap", page: 2)
    assert_select "#search-count", "Results 51 to 53."
    assert_select ".search-result", 3
    assert_select "a#search-more", 0
    assert_select "a[rel=prev]", "Previous results"
    assert_select "##{dom_id(old, :search)} .search-result__archived", "Archived project"
  end

  test "narrows to open or done, and check-in answers have their own kind" do
    todo = todo_lists(:punch).add_todo(by: @pat, title: "Pressure test the lines")
    todo.complete!(by: @pat)
    get search_path(q: "pressure", status: "done")
    assert_select ".search-result", 1
    assert_select "##{dom_id(todo, :search)}"
    get search_path(q: "pressure", status: "open")
    assert_select "##{dom_id(todo, :search)}", 0
    assert_select "input[type=radio][name=status][value=done]"
    assert_select "input[type=radio][name=kind][value=check_in_answer]"
  end

  test "narrows by kind" do
    get search_path(q: "pressure", kind: "step")
    assert_select ".search-result", 1
    assert_select "##{dom_id(@step, :search)}"
  end

  test "text is escaped and only the matches are marked" do
    todo = todo_lists(:punch).add_todo(by: @pat, title: "<b>Grout</b> & tile")
    get search_path(q: "grout")
    assert_select "##{dom_id(todo, :search)} h2 b", 0
    assert_select "##{dom_id(todo, :search)} h2 mark", "Grout"
    assert_includes response.body, "&lt;b&gt;"
  end

  test "every signed-in page has one search: the palette's trigger, and no second search box" do
    [ root_path, project_path(projects(:alpha)), profile_path ].each do |path|
      get path
      assert_select "header a.header-tools__jump", 1
      assert_select "header form[action=?]", search_path, 0
      assert_select "header .site-search", 0
    end
  end
end
