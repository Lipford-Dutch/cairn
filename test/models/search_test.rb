require "test_helper"
require Rails.root.join("db/migrate/20261221182702_add_client_visible_and_done_to_search_entries")

# Search over the FTS5 index: what is found, by whom, and that the index
# follows every create, edit and delete. Fixtures are inserted without
# callbacks, so each test starts from a rebuilt index.
class SearchTest < ActiveSupport::TestCase
  setup do
    SearchEntry.rebuild!
    @pat, @quinn, @sam = members(:person), members(:other), members(:teammate)
  end

  def found(member, query, **options)
    Search.new(member, query, **options).results.map(&:record)
  end

  test "finds each kind of item by its title or its formatted text" do
    card = columns(:alpha_todo).add_card(by: @pat, title: "Order lumber")
    card.revise(by: @pat, description: "<p>Ask the <strong>yard</strong> for kiln-dried studs</p>")
    step = card.add_step(by: @pat, title: "Measure joists")
    todo = todo_lists(:punch).add_todo(by: @pat, title: "Patch drywall", notes: "<p>Corner by the stairwell</p>")
    message = Message.write(project: projects(:alpha), by: @pat, title: "Site visit", body: "<p>Bring hardhats</p>")
    note = Note.write(project: projects(:alpha), by: @pat, title: "Spec", body: "<p>Rebar spacing</p>")
    comment = card.comment(by: @pat, body: "<p>Delivery is Thursday</p>")

    assert_equal [ card ], found(@sam, "kiln")
    assert_equal [ step ], found(@sam, "joists")
    assert_equal [ todo ], found(@sam, "stairwell")
    assert_equal [ message ], found(@sam, "hardhats")
    assert_equal [ note ], found(@sam, "rebar")
    assert_equal [ comment ], found(@sam, "thursday")
    assert_equal [ card ], found(@sam, "lumb"), "a word matches as a prefix"
  end

  test "indexes plain text, not the HTML of formatted text" do
    card = cards(:frame_walls)
    card.revise(by: @pat, description: %(<p><strong>Plumb</strong> <a href="https://example.com/level">walls</a></p>))

    assert_equal [ card ], found(@pat, "plumb")
    assert_empty found(@pat, "strong")
    assert_empty found(@pat, "href")
    assert_empty found(@pat, "example")
  end

  test "every word must match, and the matches are marked" do
    todo = todo_lists(:punch).add_todo(by: @pat, title: "Seal the veranda", notes: "<p>Use the clear sealer on the veranda boards</p>")

    assert_equal [ todo ], found(@pat, "veranda sealer")
    assert_empty found(@pat, "veranda nonsense")
    result = Search.new(@pat, "veranda").results.sole
    assert_includes result.title, "#{SearchEntry::MARK_START}veranda#{SearchEntry::MARK_END}"
    assert_includes result.excerpt, "#{SearchEntry::MARK_START}veranda#{SearchEntry::MARK_END}"
  end

  # The Done-when line: never an item from a project the searcher is not on.
  # Runs for every kind of member, so agents are covered once M8 adds them.
  test "never returns an item from a project the searcher is not on, for every kind of member" do
    secret_card = cards(:beta_card)
    secret_card.revise(by: @quinn, description: "<p>Hidden blueprint</p>")
    secret_card.comment(by: @quinn, body: "<p>Blueprint comment</p>")
    secret_card.add_step(by: @quinn, title: "Blueprint step")
    todo_lists(:secret).add_todo(by: @quinn, title: "Blueprint todo")
    Message.write(project: projects(:beta), by: @quinn, title: "Blueprint message")
    Note.write(project: projects(:beta), by: @quinn, title: "Blueprint note")
    open_card = columns(:alpha_todo).add_card(by: @pat, title: "Blueprint on alpha")

    Member.kinds.each_value do |kind|
      # An agent belongs to Pat, who is on Alpha: an agent is on a project only while its owner is.
      owner = (@pat.id if kind == "agent")
      searcher = Member.find(Member.insert!({ name: "Searching #{kind}", kind: kind, owned_by_id: owner }).rows.first.first)
      Membership.create!(project: projects(:alpha), member: searcher)

      assert_equal [ open_card ], found(searcher, "blueprint"), "a #{kind} found an item off their projects"
      assert_empty found(searcher, "blueprint", project_id: projects(:beta).id), "a #{kind} searched a project they are not on"
    end
    assert_equal 6, found(@quinn, "blueprint").size
    assert_empty found(members(:removed), "blueprint"), "a removed member finds nothing"
    assert_empty found(nil, "blueprint")
  end

  test "a stale index row cannot show an item the member may not see" do
    secret = cards(:beta_card)
    SearchEntry.connection.execute(SearchEntry.sanitize_sql_array([
      "INSERT INTO search_entries (title, body, searchable_type, searchable_id, project_id) VALUES ('Stale', '', 'Card', ?, ?)",
      secret.id, projects(:alpha).id ]))

    assert_empty found(@pat, "stale")
  end

  test "a draft and the comments on it are found by its author alone, until it is published" do
    draft = Note.write(project: projects(:alpha), by: @pat, title: "Budget draft", body: "<p>Contingency</p>", draft: true)
    comment = draft.comment(by: @pat, body: "<p>Contingency talk</p>")

    assert_equal [ draft, comment ].to_set, found(@pat, "contingency").to_set
    assert_empty found(@sam, "contingency")
    assert_empty found(members(:owner), "contingency"), "the install's owner does not see others' drafts either"

    draft.revise(by: @pat, publish: true)
    assert_equal [ draft, comment ].to_set, found(@sam, "contingency").to_set
  end

  test "an edited item is found by its new text only" do
    card = cards(:frame_walls)
    card.revise(by: @pat, title: "Sheathe the walls", description: "<p>Plywood panels</p>")
    step = card.add_step(by: @pat, title: "Snap chalk lines")
    step.revise(by: @pat, title: "Snap laser lines")
    comment = card.comment(by: @pat, body: "<p>First thought</p>")
    comment.revise(by: @pat, body: "<p>Second thought</p>")
    note = notes(:spec)
    note.revise(by: @pat, title: "Fresh heading", body: "<p>Fresh words</p>")

    assert_empty found(@pat, "frame")
    assert_equal [ card ], found(@pat, "sheathe plywood")
    assert_empty found(@pat, "chalk")
    assert_equal [ step ], found(@pat, "laser")
    assert_empty found(@pat, "first")
    assert_equal [ comment ], found(@pat, "second")
    assert_equal [ note ], found(@pat, "fresh heading")
  end

  test "a deleted item is not found, nor are the steps and comments that went with it" do
    card = columns(:alpha_todo).add_card(by: @pat, title: "Temporary scaffold")
    card.add_step(by: @pat, title: "Scaffold step")
    card.comment(by: @pat, body: "<p>Scaffold comment</p>")
    removed_step = card.add_step(by: @pat, title: "Ladder step")
    removed_comment = card.comment(by: @pat, body: "<p>Ladder comment</p>")
    assert_equal 3, found(@pat, "scaffold").size

    removed_step.remove(by: @pat)
    removed_comment.remove(by: @pat)
    assert_empty found(@pat, "ladder")

    card.destroy!
    assert_empty found(@pat, "scaffold")
    assert_equal 0, SearchEntry.connection.select_value("SELECT count(*) FROM search_entries WHERE body LIKE '%caffold%' OR title LIKE '%caffold%'")
  end

  test "narrows by project and by kind" do
    card = columns(:alpha_todo).add_card(by: @pat, title: "Gutter card")
    todo = todo_lists(:punch).add_todo(by: @pat, title: "Gutter todo")
    old_card = cards(:archived_card)
    old_card.update_column(:title, "Gutter in an archived project")
    SearchEntry.refresh(old_card)

    assert_equal [ card ], found(@pat, "gutter", kind: "card", project_id: projects(:alpha).id)
    assert_equal [ card ], found(@pat, "gutter", kind: "card", project_id: projects(:alpha).id.to_s)
    assert_equal [ todo ], found(@pat, "gutter", kind: "todo")
    assert_includes found(@pat, "gutter", project_id: projects(:archived).id), old_card
    assert_equal 3, found(@pat, "gutter", kind: "nonsense").size, "an unknown kind does not narrow"
  end

  test "a client finds what is shown to them, however many hidden items match better" do
    client = Member.create!(name: "Cleo Client", email_address: "cleo@example.com", password: "password123")
    Membership.create!(project: projects(:alpha), member: client, role: "client")
    60.times { |i| columns(:alpha_todo).add_card(by: @pat, title: "Deploy deploy #{i}") }
    shown = columns(:alpha_todo).add_card(by: @pat, title: "Deploy plan for the client")
    shown.update!(visible_to_clients: true)
    step = shown.add_step(by: @pat, title: "Deploy step")

    assert_equal [ shown, step ], found(client, "deploy")
    assert_equal [ shown ], found(client, "deploy", kind: "card")
    assert_equal Search::LIMIT, found(@sam, "deploy").size

    shown.update!(visible_to_clients: false)
    assert_empty found(client, "deploy"), "hiding a card hides its steps too"

    list = todo_lists(:punch)
    todo = list.add_todo(by: @pat, title: "Deploy the wainscot")
    assert_empty found(client, "wainscot")
    list.update!(visible_to_clients: true)
    assert_equal [ todo ], found(client, "wainscot")
  end

  test "cards, docs and messages come before to-dos, and those before steps and comments" do
    card = columns(:alpha_todo).add_card(by: @pat, title: "Stucco")
    steps = Array.new(3) { |i| card.add_step(by: @pat, title: "Stucco stucco stucco #{i}") }
    comment = card.comment(by: @pat, body: "<p>Stucco stucco stucco</p>")
    todo = todo_lists(:punch).add_todo(by: @pat, title: "Stucco stucco touch-up")
    note = Note.write(project: projects(:alpha), by: @pat, title: "Notes", body: "<p>About stucco and many other things besides</p>")

    results = found(@pat, "stucco")
    assert_equal [ card, note ].to_set, results.first(2).to_set
    assert_equal todo, results.third
    assert_equal (steps + [ comment ]).to_set, results.drop(3).to_set
  end

  test "pages past the first fifty" do
    55.times { |i| columns(:alpha_todo).add_card(by: @pat, title: "Shim #{i}") }
    first = Search.new(@pat, "shim")
    assert_equal Search::LIMIT, first.results.size
    assert first.more?
    second = Search.new(@pat, "shim", page: "2")
    assert_equal 5, second.results.size
    assert_not second.more?
    assert_empty first.results.map(&:record) & second.results.map(&:record)
    assert_equal 1, Search.new(@pat, "shim", page: "nonsense").page
  end

  test "narrows to open or done work" do
    card = columns(:alpha_todo).add_card(by: @pat, title: "Grout card")
    done_card = columns(:alpha_todo).add_card(by: @pat, title: "Grout finished")
    done_card.move_to(columns(:alpha_done), position: 0, by: @pat)
    todo = todo_lists(:punch).add_todo(by: @pat, title: "Grout todo")
    finished = todo_lists(:punch).add_todo(by: @pat, title: "Grout done todo")
    finished.complete!(by: @pat)
    message = Message.write(project: projects(:alpha), by: @pat, title: "Grout colour")

    assert_equal [ card, todo, message ].to_set, found(@pat, "grout", status: "open").to_set
    assert_equal [ done_card, finished ].to_set, found(@pat, "grout", status: "done").to_set
    assert_equal 5, found(@pat, "grout", status: "bogus").size
  end

  test "renaming or reordering a column, or changing the finishing column, refreshes card done status in search" do
    board = Board.start(project: projects(:alpha), by: @pat, name: "Roofing")
    todo_col, doing_col, done_col = board.columns.ordered.to_a
    card_a = todo_col.add_card(by: @pat, title: "Shingle alpha")
    card_b = doing_col.add_card(by: @pat, title: "Shingle beta")
    card_c = done_col.add_card(by: @pat, title: "Shingle gamma")

    assert_equal [ card_a, card_b ].to_set, found(@pat, "shingle", status: "open").to_set
    assert_equal [ card_c ], found(@pat, "shingle", status: "done")

    # Renaming the Done column to a non-terminal name and another column to Done shifts done status.
    done_col.rename(by: @pat, name: "Shipped")
    doing_col.rename(by: @pat, name: "Done")
    assert_equal [ card_a, card_c ].to_set, found(@pat, "shingle", status: "open").to_set
    assert_equal [ card_b ], found(@pat, "shingle", status: "done")

    # With no terminal-named column, reordering columns changes which last column is done.
    doing_col.rename(by: @pat, name: "Working")
    assert_equal [ card_c ], found(@pat, "shingle", status: "done")
    todo_col.move_to(2, by: @pat)
    assert_equal [ card_b, card_c ].to_set, found(@pat, "shingle", status: "open").to_set
    assert_equal [ card_a ], found(@pat, "shingle", status: "done")

    # Setting an explicit finishing column on the board refreshes both old and new columns.
    board.revise(by: @pat, finishing_column_id: doing_col.id)
    assert_equal [ card_a, card_c ].to_set, found(@pat, "shingle", status: "open").to_set
    assert_equal [ card_b ], found(@pat, "shingle", status: "done")
  end

  test "check-in answers are a kind of their own" do
    check_in = CheckIn.start(project: projects(:alpha), by: @pat, question: "What is blocking you?")
    answer = check_in.answer(by: @pat, body: "<p>Waiting on the joist hangers</p>")
    assert_includes Search::KINDS, "check_in_answer"
    assert_equal [ answer ], found(@pat, "hangers", kind: "check_in_answer")
  end

  test "nothing typed is read as search syntax" do
    [ "", "   ", "\"", "*", "NEAR(a b)", "a OR b", "title:x", "-x", "(", "^x", "\u0002" ].each do |query|
      assert_nothing_raised { found(@pat, query) }
    end
    assert_empty found(@pat, "")
  end

  test "dropping and rebuilding the index gives the same results" do
    card = columns(:alpha_todo).add_card(by: @pat, title: "Rebuild window trim")
    card.add_step(by: @pat, title: "Window step")
    card.comment(by: @pat, body: "<p>Window comment</p>")
    todo_lists(:punch).add_todo(by: @pat, title: "Window todo", notes: "<p>Window notes</p>")
    draft = Message.write(project: projects(:alpha), by: @pat, title: "Window draft", draft: true)
    draft.comment(by: @pat, body: "<p>Window draft comment</p>")
    Note.write(project: projects(:beta), by: @quinn, title: "Window note")
    searches = [ [ @pat, "window" ], [ @sam, "window" ], [ @quinn, "window" ], [ members(:owner), "window" ] ]
    before = searches.map { |member, query| Search.new(member, query).results.map { |r| [ r.record, r.title, r.excerpt ] } }

    SearchEntry.connection.drop_table :search_entries
    SearchEntry.rebuild!

    after = searches.map { |member, query| Search.new(member, query).results.map { |r| [ r.record, r.title, r.excerpt ] } }
    assert_equal before, after
    assert_equal 6, before.first.size
  end

  test "the migration brings an existing index over and fills it again" do
    client = Member.create!(name: "Cleo Client", email_address: "cleo@example.com", password: "password123")
    Membership.create!(project: projects(:alpha), member: client, role: "client")
    shown = columns(:alpha_todo).add_card(by: @pat, title: "Soffit plan")
    shown.update!(visible_to_clients: true)
    connection = SearchEntry.connection
    connection.drop_table :search_entries
    connection.create_virtual_table :search_entries, :fts5, SearchEntry::COLUMNS - [ "client_visible UNINDEXED", "done UNINDEXED" ]
    connection.execute("INSERT INTO search_entries (title, body) VALUES ('old', 'row')")

    ActiveRecord::Migration.suppress_messages { AddClientVisibleAndDoneToSearchEntries.new.up }
    assert_equal [ "fts5", SearchEntry::COLUMNS.join(", ") ], connection.virtual_tables.to_h.fetch("search_entries")
    assert_equal [ shown ], found(client, "soffit")
    assert_equal [ shown ], found(@pat, "soffit")
  end

  test "the rebuilt index has the table the migration made" do
    definition = SearchEntry.connection.virtual_tables.to_h.fetch("search_entries")
    assert_equal [ "fts5", SearchEntry::COLUMNS.join(", ") ], definition
  end
end
