require "test_helper"

# The v0.2 tools name records by id outside a project's path, so the project
# isolation test does not walk them: each is checked here. Nobody bookmarks,
# reads, opens or promotes into what Access keeps from them, and nobody
# reaches another member's bookmarks, notifications or notes.
class NavigationToolsIsolationTest < ActionDispatch::IntegrationTest
  setup do
    @pat = members(:person)
    @quinn = members(:other)
    sign_in_as @pat
  end

  test "bookmarking something on a project you are not on is not found and makes nothing" do
    [ [ "Project", projects(:beta) ], [ "Board", boards(:beta_board) ], [ "Card", cards(:beta_card) ],
      [ "TodoList", todo_lists(:secret) ], [ "Todo", todos(:hidden) ] ].each do |type, record|
      post bookmarks_path, params: { bookmarkable_type: type, bookmarkable_id: record.id }, as: :turbo_stream
      assert_response :not_found, "#{type} answered #{response.status}"
    end
    assert_equal 0, Bookmark.count
  end

  test "bookmarking someone else's draft, an unknown kind or a missing record is not found" do
    sign_in_as members(:teammate)
    [ [ "Message", messages(:pats_draft).id ], [ "Note", notes(:pats_draft_note).id ], [ "Member", @pat.id ],
      [ "Session", 1 ], [ "Card", 0 ], [ "Card", "abc" ], [ "", "" ] ].each do |type, id|
      post bookmarks_path, params: { bookmarkable_type: type, bookmarkable_id: id }
      assert_response :not_found, "#{type} #{id} answered #{response.status}"
    end
    assert_equal 0, Bookmark.count
  end

  test "another member's bookmark cannot be removed" do
    bookmark = Bookmark.add!(cards(:beta_card), by: @quinn)
    delete bookmark_path(bookmark), as: :turbo_stream
    assert_response :not_found
    assert Bookmark.exists?(bookmark.id)
  end

  test "the bookmarks list hides what access was taken from" do
    Bookmark.add!(cards(:frame_walls), by: @pat)
    memberships(:pat_on_alpha).destroy
    get bookmarks_path
    assert_select ".bookmark-row", 0
    assert_no_match "Frame the walls", response.body
  end

  test "another member's notification cannot be opened, and read all touches only your own" do
    theirs = Notification.create!(member: @quinn, subject: cards(:beta_card), kind: "assigned", title: "Secret card",
      body: "x", path: "/projects/#{projects(:beta).id}")
    patch read_inbox_path(theirs)
    assert_response :not_found
    post read_all_inbox_path
    assert_not theirs.reload.read?

    get inbox_path
    assert_no_match "Secret card", response.body
  end

  test "a notification about something since hidden is not listed or counted" do
    Notification.create!(member: @pat, subject: cards(:frame_walls), kind: "assigned", title: "Frame the walls",
      body: "x", path: "/projects/#{projects(:alpha).id}")
    memberships(:pat_on_alpha).destroy
    get inbox_path
    assert_select ".inbox-item", 0
    assert_select ".inbox-bell .inbox-count[data-count='0'][hidden]"
  end

  test "another member's notes are not found by any route" do
    note = @quinn.personal_notes.create!(title: "Quinn's private", body: "secret")
    [ [ :get, personal_note_path(note) ], [ :get, edit_personal_note_path(note) ],
      [ :patch, personal_note_path(note) ], [ :delete, personal_note_path(note) ],
      [ :post, promote_personal_note_path(note) ] ].each do |verb, path|
      process verb, path, params: { personal_note: { title: "Taken" }, as: "note", project_id: projects(:alpha).id }
      assert_response :not_found, "#{verb} #{path} answered #{response.status}"
    end
    assert_equal "Quinn's private", note.reload.title
    get personal_notes_path
    assert_no_match "Quinn", response.body
  end

  test "the install's owner does not see anyone's notes either" do
    note = @pat.personal_notes.create!(title: "Pat's private")
    sign_in_as members(:owner)
    get personal_note_path(note)
    assert_response :not_found
  end

  test "promoting into a project you are not on is not found; into an archived one, refused" do
    note = @pat.personal_notes.create!(title: "Leak", body: "secret")
    post promote_personal_note_path(note), params: { as: "note", project_id: projects(:beta).id }
    assert_response :not_found
    post promote_personal_note_path(note), params: { as: "card", board_id: boards(:beta_board).id }
    assert_response :not_found
    post promote_personal_note_path(note), params: { as: "note", project_id: projects(:archived).id }
    assert_response :forbidden
    post promote_personal_note_path(note), params: { as: "card", board_id: boards(:archived_board).id }
    assert_response :forbidden
    assert_equal 0, Note.where(title: "Leak").count + Card.where(title: "Leak").count
  end

  test "an agent's owner cannot promote through a project the agent alone is on" do
    note = @pat.personal_notes.create!(title: "Through", body: "x")
    projects(:beta).memberships.create!(member: members(:pats_agent))
    post promote_personal_note_path(note), params: { as: "note", project_id: projects(:beta).id }
    assert_response :not_found
  end

  test "the palette never offers a project you are not on" do
    cards(:beta_card).revise(by: @quinn, title: "Secret plans")
    get command_palette_path(q: "secret")
    assert_no_match "Beta Secret", response.body
    assert_no_match "Secret plans", response.body
    assert_no_match "Secret Board", response.body
  end

  test "signed out, every new route leads to sign-in" do
    sign_out
    note = @pat.personal_notes.create!(title: "x")
    [ [ :get, inbox_path ], [ :patch, read_inbox_path(1) ], [ :post, read_all_inbox_path ], [ :get, personal_notes_path ],
      [ :get, personal_note_path(note) ], [ :post, promote_personal_note_path(note) ], [ :delete, bookmark_path(1) ] ].each do |verb, path|
      process verb, path
      assert_redirected_to new_session_path, "#{verb} #{path}"
    end
  end
end
