require "test_helper"

# Making, changing and removing each kind of thing over the API.
class ApiResourcesTest < ActionDispatch::IntegrationTest
  include ActionDispatch::TestProcess::FixtureFile

  setup do
    @token = agent_token_on(projects(:alpha))
    @agent = members(:pats_agent)
    @project = projects(:alpha)
  end

  test "projects, for an agent its owner allows" do
    call :post, "projects", { name: "Mine" }, status: :forbidden
    call :patch, "projects/#{@project.id}", { name: "Renamed" }, status: :forbidden
    call :post, "projects/#{@project.id}/members", { member_id: members(:other).id }, status: :forbidden
    @agent.update!(create_project: true)

    made = call(:post, "projects", { name: "Mine", description: "x" }, status: :created)
    assert_equal "Mine, renamed", call(:patch, "projects/#{made["id"]}", { name: "Mine, renamed" })["name"]
    addable = call(:get, "projects/#{made["id"]}/addable_members")["data"].map { |member| member["id"] }
    assert_includes addable, members(:teammate).id
    call :post, "projects/#{made["id"]}/members", { member_id: members(:teammate).id }, status: :created
    assert_equal "client", call(:patch, "projects/#{made["id"]}/members/#{members(:teammate).id}", { role: "client" })["role"]
    call :delete, "projects/#{made["id"]}/members/#{members(:teammate).id}"
    assert_equal [ @agent, members(:person) ].map(&:id).sort, call(:get, "projects/#{made["id"]}/members")["data"].map { |member| member["id"] }.sort
    assert call(:post, "projects/#{made["id"]}/archive")["archived"]
    call :post, "projects/#{made["id"]}/boards", { name: "x" }, status: :forbidden
    assert_not call(:delete, "projects/#{made["id"]}/archive")["archived"]
  end

  test "boards, columns and labels" do
    board = call(:post, "projects/#{@project.id}/boards", { name: "Plan" }, status: :created)
    assert_equal [ "To do", "Doing", "Done" ], board["columns"].map { |column| column["name"] }
    assert_equal "Plans", call(:patch, "boards/#{board["id"]}", { name: "Plans" })["name"]
    column = call(:post, "boards/#{board["id"]}/columns", { name: "Later" }, status: :created)
    assert_equal [ "Someday", 0 ], call(:patch, "columns/#{column["id"]}", { name: "Someday", position: 0 }).values_at("name", "position")
    card = call(:post, "boards/#{board["id"]}/cards", { title: "x", column_id: column["id"] }, status: :created)
    call :delete, "columns/#{column["id"]}", status: :unprocessable_entity
    call :delete, "columns/#{column["id"]}", { cards_to_column_id: board["columns"].first["id"] }
    assert_equal "To do", call(:get, "cards/#{card["id"]}").dig("column", "name")

    label = call(:post, "projects/#{@project.id}/labels", { name: "Urgent", color: "coral" }, status: :created)
    assert_equal "plum", call(:patch, "labels/#{label["id"]}", { color: "plum" })["color"]
    assert_equal [ "Urgent" ], call(:post, "cards/#{card["id"]}/labels", { label_id: label["id"] })["labels"].map { |found| found["name"] }
    assert_empty call(:delete, "cards/#{card["id"]}/labels/#{label["id"]}")["labels"]
    call :delete, "labels/#{label["id"]}"
    assert_equal 60, call(:patch, "projects/#{@project.id}/hill_chart", { type: "board", id: board["id"], position: 60 })["position"]
  end

  test "cards" do
    card = cards(:frame_walls)
    assert call(:post, "cards/#{card.id}/archive")["archived"]
    assert_not call(:delete, "cards/#{card.id}/archive")["archived"]
    copy = call(:post, "cards/#{card.id}/transfer", { column_id: columns(:alpha_doing).id, mode: "duplicate" })
    assert_not_equal card.id, copy["id"]
    call :post, "cards/#{card.id}/transfer", { column_id: columns(:beta_todo).id }, status: :not_found
    held = call(:patch, "cards/#{card.id}", { on_hold: true, on_hold_reason: "lumber", recurrence_rule: "weekly" })
    assert_equal [ true, "lumber", "weekly" ], held.values_at("on_hold", "on_hold_reason", "recurrence_rule")
    changed = call(:post, "boards/#{boards(:alpha_board).id}/cards/bulk", { card_ids: [ card.id, copy["id"] ], change: "due", due_on: "2027-01-02" })
    assert_equal 2, changed["changed"]
    assert_equal "2027-01-02", card.reload.due_on.iso8601
    bulk = "boards/#{boards(:alpha_board).id}/cards/bulk"
    call :post, bulk, { card_ids: [ card.id ], change: "due" }, status: :unprocessable_entity
    call :post, bulk, { card_ids: [ card.id ], change: "undue" }
    call :post, bulk, { card_ids: [ card.id ], change: "priority", priority: "low" }
    assert_equal [ nil, "low" ], [ card.reload.due_on, card.priority ]
    call :post, "boards/#{boards(:alpha_board).id}/cards/bulk", { card_ids: [ card.id, cards(:beta_card).id ], change: "archive" }, status: :not_found
    assert_not card.reload.archived?

    step = call(:patch, "steps/#{steps(:raise_walls).id}", { position: 0, due_on: "2027-01-02", assignee_id: members(:teammate).id })
    assert_equal [ 0, "2027-01-02" ], step.values_at("position", "due_on")
    call :delete, "steps/#{steps(:raise_walls).id}"
    link = call(:post, "cards/#{card.id}/github_links", { url: "https://github.com/o/r/pull/7" }, status: :created)
    call :delete, "github_links/#{link["id"]}"
    assert_empty card.github_links.reload
  end

  test "to-do lists, groups and to-dos" do
    list = call(:post, "projects/#{@project.id}/todo_lists", { name: "Snags" }, status: :created)
    assert_equal "Snag list", call(:patch, "todo_lists/#{list["id"]}", { name: "Snag list", position: 0 })["name"]
    group = call(:post, "todo_lists/#{list["id"]}/groups", { name: "Kitchen" }, status: :created)
    call :patch, "todo_groups/#{group["id"]}", { name: "Kitchen and bath", position: 0 }
    todo = call(:post, "todo_lists/#{list["id"]}/todos", { title: "Tap", todo_group_id: group["id"], recurrence_rule: "daily" }, status: :created)
    assert_equal [ group["id"], "daily" ], todo.values_at("todo_group_id", "recurrence_rule")
    assert_nil call(:patch, "todos/#{todo["id"]}", { todo_group_id: nil, position: 0 })["todo_group_id"]
    call(:post, "todo_lists/#{list["id"]}/todos", { title: "Tap", todo_group_id: 999_999 }, status: :unprocessable_entity)
    call :delete, "todo_groups/#{group["id"]}"
    moved = call(:post, "todos/#{todo["id"]}/transfer", { todo_list_id: todo_lists(:later).id })
    assert_equal todo_lists(:later).id, moved.dig("todo_list", "id")
    call :post, "todo_lists/#{todo_lists(:later).id}/todos/bulk", { todo_ids: [ todo["id"] ], change: "complete" }
    assert Todo.find(todo["id"]).completed?
    assert call(:post, "todo_lists/#{list["id"]}/archive")["archived"]
    call :post, "todo_lists/#{list["id"]}/todos", { title: "x" }, status: :forbidden
    assert_not call(:delete, "todo_lists/#{list["id"]}/archive")["archived"]
  end

  test "messages and notes" do
    draft = call(:post, "projects/#{@project.id}/messages", { title: "News", body: "Soon", draft: true, category: "fyi" }, status: :created)
    assert draft["draft"]
    posted = call(:patch, "messages/#{draft["id"]}", { publish: true, pinned: true, body: "Now <b>" })
    assert_equal [ false, true, "Now <b>" ], posted.values_at("draft", "pinned", "body")
    assert_not call(:patch, "messages/#{draft["id"]}", { pinned: false })["pinned"]

    folder = call(:post, "projects/#{@project.id}/folders", { name: "Specs" }, status: :created)
    note = call(:post, "projects/#{@project.id}/notes", { title: "Spec", body: "One", folder_id: folder["id"] }, status: :created)
    call :patch, "notes/#{note["id"]}", { body: "Two" }
    revision = call(:get, "notes/#{note["id"]}/revisions")["data"].first
    assert_equal "One", revision["body"]
    assert_equal "One", call(:post, "notes/#{note["id"]}/restore", { revision_id: revision["id"] })["body"]
    call :delete, "folders/#{folder["id"]}", status: :unprocessable_entity
    assert_nil call(:patch, "notes/#{note["id"]}", { folder_id: nil })["folder_id"]
    call :delete, "folders/#{folder["id"]}"
  end

  test "files and links" do
    post "/api/projects/#{@project.id}/files", headers: bearer(@token).merge("Idempotency-Key" => "u"), params: { files: [ upload("plan.txt", "the plan") ] }
    assert_response :created
    file = response.parsed_body["data"].first
    assert_no_difference -> { ProjectFile.count } do
      post "/api/projects/#{@project.id}/files", headers: bearer(@token).merge("Idempotency-Key" => "u"), params: { files: [ upload("plan.txt", "the plan") ] }
      assert_response :created
      post "/api/projects/#{@project.id}/files", headers: bearer(@token).merge("Idempotency-Key" => "u"), params: { files: [ upload("plan.txt", "another") ] }
      assert_response :unprocessable_entity
    end

    get file["download_path"], headers: bearer(@token)
    assert_equal "the plan", response.body
    assert_equal "application/octet-stream", response.media_type
    assert_match(/\Aattachment/, response.headers["Content-Disposition"])
    assert_equal "Plan A", call(:patch, "files/#{file["id"]}", { title: "Plan A" })["title"]
    call :post, "files/#{file["id"]}/comments", { body: "Read it" }, status: :created

    outsider = agent_token_on(projects(:beta), agent: Member.create!(kind: "agent", name: "B", owned_by: members(:other)))
    get file["download_path"], headers: bearer(outsider)
    assert_response :not_found
    call :post, "projects/#{@project.id}/files", { files: [ "text" ] }, status: :unprocessable_entity

    link = call(:post, "projects/#{@project.id}/links", { url: "https://example.com" }, status: :created)
    assert_equal "Example", call(:patch, "links/#{link["id"]}", { title: "Example" })["title"]
    call :post, "projects/#{@project.id}/links", { url: "javascript:alert(1)" }, status: :unprocessable_entity
    call :post, "trash", { type: "project_file", id: file["id"] }
    get file["download_path"], headers: bearer(@token)
    assert_response :not_found
  end

  test "calendar events" do
    event = call(:post, "projects/#{@project.id}/calendar_events", { title: "Pour", starts_at: "2026-12-25T09:00", ends_at: "2026-12-25T10:00Z", attendee_ids: [ members(:teammate).id ] }, status: :created)
    assert_equal Time.zone.local(2026, 12, 25, 9), CalendarEvent.find(event["id"]).starts_at
    assert_equal "Site", call(:patch, "calendar_events/#{event["id"]}", { location: "Site" })["location"]
    call :post, "projects/#{@project.id}/calendar_events", { title: "Pour", starts_at: "2026-02-30T09:00", ends_at: "x" }, status: :unprocessable_entity
    call :delete, "calendar_events/#{event["id"]}"
    call :get, "calendar_events/#{event["id"]}", status: :not_found
  end

  test "check-ins" do
    check_in = call(:post, "projects/#{@project.id}/check_ins", { question: "What got done?", frequency: "daily", participant_ids: [ @agent.id ] }, status: :created)
    assert call(:patch, "check_ins/#{check_in["id"]}", { paused: true, question: "Done?" })["paused"]
    assert_not call(:patch, "check_ins/#{check_in["id"]}", { paused: false })["paused"]
    assert_equal "Done?", call(:get, "check_ins/#{check_in["id"]}")["question"]
    call :delete, "check_ins/#{check_in["id"]}"
  end

  test "comments and reactions" do
    card = cards(:frame_walls)
    comment = call(:post, "cards/#{card.id}/comments", { body: "One" }, status: :created)
    assert_equal "Two", call(:patch, "comments/#{comment["id"]}", { body: "Two" })["body"]
    2.times { assert_equal({ "👍" => 1 }, call(:post, "reactions", { type: "comment", id: comment["id"], emoji: "👍" })["reactions"]) }
    assert_empty call(:delete, "reactions", { type: "comment", id: comment["id"], emoji: "👍" })["reactions"]
    theirs = card.comment(by: members(:person), body: "<p>Mine</p>")
    call :patch, "comments/#{theirs.id}", { body: "x" }, status: :forbidden
    call :delete, "comments/#{theirs.id}", status: :forbidden
    secret = cards(:beta_card).comment(by: members(:other), body: "<p>x</p>")
    call :post, "reactions", { type: "comment", id: secret.id, emoji: "👍" }, status: :not_found
    call :delete, "comments/#{comment["id"]}"
  end

  test "the trash" do
    card = cards(:frame_walls)
    call :post, "trash", { type: "card", id: cards(:beta_card).id }, status: :not_found
    assert call(:post, "trash", { type: "card", id: card.id })["trashed"]
    call :get, "cards/#{card.id}", status: :not_found
    call :post, "cards/#{card.id}/archive", status: :not_found
    assert_equal [ [ "card", card.id ] ], call(:get, "projects/#{@project.id}/trash")["data"].map { |entry| entry.values_at("type", "id") }
    assert_equal card.id, call(:post, "trash/restore", { type: "card", id: card.id })["id"]
    call :delete, "trash", { type: "card", id: card.id }, status: :not_found
    call :post, "trash", { type: "card", id: card.id }
    assert call(:delete, "trash", { type: "card", id: card.id })["deleted"]

    trashed = cards(:beta_card).tap { |found| found.trash!(by: members(:other)) }
    call :post, "trash/restore", { type: "card", id: trashed.id }, status: :not_found
    call :delete, "trash", { type: "card", id: trashed.id }, status: :not_found
    assert Card.exists?(trashed.id)
  end

  private
    def call(verb, path, params = nil, status: :ok)
      send verb, "/api/#{path}", headers: bearer(@token), params: params, as: :json
      assert_response status, "#{verb} #{path}: #{response.body[0, 300]}"
      response.parsed_body
    end

    def upload(name, content)
      Rack::Test::UploadedFile.new(StringIO.new(content), "text/html", original_filename: name)
    end
end
