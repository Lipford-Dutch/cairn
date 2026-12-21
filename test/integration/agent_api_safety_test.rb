require "test_helper"

class AgentApiSafetyTest < ActionDispatch::IntegrationTest
  setup do
    @pat = members(:person)
    @owner = members(:owner)
    @alpha = projects(:alpha)
    @headers = bearer(agent_token_on(@alpha))
  end

  test "unknown /api paths return JSON 404 instead of HTML" do
    get "/api/does-not-exist"
    assert_response :not_found
    assert_equal "application/json", response.media_type
    assert_equal({ "error" => "Not found." }, response.parsed_body)

    post "/api/unknown/nested/path", headers: @headers, params: { foo: "bar" }, as: :json
    assert_response :not_found
    assert_equal "application/json", response.media_type
    assert_equal({ "error" => "Not found." }, response.parsed_body)
  end

  test "trashed messages and notes are not found via API or AgentApi" do
    message = Message.write(project: @alpha, by: @pat, title: "Old announcement", body: "<p>Gone</p>")
    note = Note.write(project: @alpha, by: @pat, title: "Old note", body: "<p>Gone</p>")
    message.trash!(by: @pat)
    note.trash!(by: @pat)

    get "/api/messages/#{message.id}", headers: @headers
    assert_response :not_found

    get "/api/notes/#{note.id}", headers: @headers
    assert_response :not_found

    post "/api/messages/#{message.id}/comments", headers: @headers, params: { body: "Hi" }, as: :json
    assert_response :not_found

    post "/api/notes/#{note.id}/comments", headers: @headers, params: { body: "Hi" }, as: :json
    assert_response :not_found
  end

  test "client-scoped AgentApi and Shapes never leak internal items" do
    client = Member.create!(name: "Client Claire", email_address: "claire-safety@example.com", password: "password123")
    @alpha.memberships.create!(member: client, role: "client")

    internal_card = cards(:frame_walls)
    internal_card.update!(visible_to_clients: false)
    public_card = columns(:alpha_done).add_card(by: @pat, title: "Client card")
    public_card.update!(visible_to_clients: true)

    internal_list = todo_lists(:punch)
    internal_list.update!(visible_to_clients: false)
    public_list = TodoList.start(project: @alpha, by: @pat, name: "Client checklist")
    public_list.update!(visible_to_clients: true)
    public_todo = public_list.add_todo(by: @pat, title: "Approve mockups")

    internal_msg = Message.write(project: @alpha, by: @pat, title: "Internal msg", body: "<p>Secret</p>")
    public_msg = Message.write(project: @alpha, by: @pat, title: "Client msg", body: "<p>Hello</p>")
    public_msg.update!(visible_to_clients: true)

    api = Cairn::AgentApi.new(client)

    detail = api.read_project(@alpha.id)
    card_ids = detail[:boards].flat_map { |b| b[:columns].flat_map { |c| c[:cards].map { |card| card[:id] } } }
    assert_includes card_ids, public_card.id
    assert_not_includes card_ids, internal_card.id

    list_ids = detail[:todo_lists].map { |l| l[:id] }
    assert_includes list_ids, public_list.id
    assert_not_includes list_ids, internal_list.id

    message_ids = detail[:messages].map { |m| m[:id] }
    assert_includes message_ids, public_msg.id
    assert_not_includes message_ids, internal_msg.id

    assert_raises(ActiveRecord::RecordNotFound) { api.read_item("card", internal_card.id) }
    assert_equal public_card.id, api.read_item("card", public_card.id)[:id]

    assert_raises(ActiveRecord::RecordNotFound) { api.read_item("todo_list", internal_list.id) }
    assert_equal public_list.id, api.read_item("todo_list", public_list.id)[:id]

    assert_raises(ActiveRecord::RecordNotFound) { api.read_item("todo", todos(:nails).id) }
    assert_equal public_todo.id, api.read_item("todo", public_todo.id)[:id]

    assert_raises(ActiveRecord::RecordNotFound) { api.list_check_ins(@alpha.id) }
  end

  test "read_only flag is enforced across write paths" do
    @owner.read_only = true
    @pat.read_only = true
    card = cards(:frame_walls)
    agent = members(:pats_agent)
    other = members(:other)

    assert_not Access.new(@owner).create_project?
    assert_not Access.new(@pat).create_project?
    assert_raises(NotAllowed) { Project.start(name: "Blocked", by: @owner) }

    assert_not Reaction.allowed?(card, @pat)
    assert_raises(NotAllowed) { Reaction.toggle(reactable: card, by: @pat, emoji: "👍") }

    assert_raises(NotAllowed) { agent.allow_to_start!(other, by: @pat) }
    assert_raises(NotAllowed) { agent.disallow_to_start!(other, by: @pat) }

    assert_raises(NotAllowed) { Invitation.issue!(by: @owner) }
    assert_raises(NotAllowed) { Member.add_agent!(owner: @pat, name: "Bot", by: @pat) }
    assert_raises(NotAllowed) { agent.revoke!(by: @pat) }
    assert_raises(NotAllowed) { ConnectorToken.issue!(@pat, name: "Laptop", by: @pat) }
  ensure
    @owner.read_only = false
    @pat.read_only = false
  end
end
