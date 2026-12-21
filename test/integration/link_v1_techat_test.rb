require "test_helper"

# The cairn <-> techat profile's routes (Link v1 SPEC §12) as a paired Techat
# and Cairn's own people use them: "Send to Cairn…" making a card or to-do
# once per Idempotency-Key and never starting an agent, and the project's
# chat chip, shown to its team and never to a client.
class LinkV1TechatTest < ActionDispatch::IntegrationTest
  setup do
    https!
    host! "cairn.example.com"
    @connection, @token = techat_connection
    @alpha = projects(:alpha)
    @room = link_room(@connection, @alpha)
  end

  def assert_link_error(code, status, message = nil)
    assert_response status, message
    assert_equal code, response.parsed_body.dig("error", "code"), message || response.body
    assert Link::Schema.valid?("error", response.parsed_body), response.body
  end

  def item_request(kind: "card", project: @alpha, **changes)
    fixture = kind == "card" ? "card-from-message" : "todo-from-thread"
    link_fixture("valid/cairn-techat-item-create-request/#{fixture}.json").merge("project_id" => project.id.to_s, "target_id" => nil)
      .merge(changes.stringify_keys)
  end

  def send_item(body, key: "techat:message:msg_904:cairn:card", project: @alpha, token: @token)
    headers = link_bearer(token)
    headers["Idempotency-Key"] = key if key
    post "/api/projects/#{project.id}/items", params: body.is_a?(String) ? body : body.to_json, headers: headers
  end

  def client_on(project)
    Member.create!(name: "Cleo Client", email_address: "cleo@example.com", password: "client-pass-1").tap do |client|
      project.memberships.create!(member: client, role: "client")
    end
  end

  # --- "Send to Cairn…" (SPEC §12.3) ---

  test "a card is made once per Idempotency-Key, with the message as a team-only link" do
    assert_difference -> { Card.count } => 1, -> { Link::ExternalLink.count } => 1 do
      send_item item_request
    end
    assert_response :created
    answer = response.parsed_body
    assert Link::Schema.valid?("cairn-techat-item-create-response", answer), response.body
    assert_equal [ true, false ], answer.values_at("created", "visible_to_clients")
    card = Card.find(answer.dig("item", "id"))
    assert_equal [ "Fix checkout timeout on Safari", columns(:alpha_todo), members(:owner) ], [ card.title, card.column, card.created_by ]
    assert_equal "#{CAIRN_ORIGIN}/projects/#{@alpha.id}/cards/#{card.id}", answer.dig("item", "url")
    assert_equal [ "project", @alpha.id.to_s ], answer["project"].values_at("type", "id")
    assert_empty card.assignees
    link = Link::ExternalLink.on_item(card).sole
    assert_equal [ "techat", "message", "msg_904", false ], link.values_at(:remote_app, :remote_type, :remote_id, :visible_to_clients)

    assert_no_difference -> { Card.count } do
      send_item item_request
    end
    assert_response :ok
    assert_equal false, response.parsed_body["created"]
    assert_equal answer["item"], response.parsed_body["item"]
    assert Link::Schema.valid?("cairn-techat-item-create-response", response.parsed_body)

    send_item item_request(title: "Something else")
    assert_link_error "idempotency_conflict", :conflict
  end

  test "a to-do goes into the project's first open list, or the list named" do
    send_item item_request(kind: "todo"), key: "techat:thread:thr_201:cairn:todo"
    assert_response :created
    answer = response.parsed_body
    assert Link::Schema.valid?("cairn-techat-item-create-response", answer), response.body
    todo = Todo.find(answer.dig("item", "id"))
    assert_equal [ "todo", todo_lists(:punch) ], [ answer.dig("item", "type"), todo.todo_list ]
    assert_equal "#{CAIRN_ORIGIN}/projects/#{@alpha.id}/todos/#{todo.id}", answer.dig("item", "url")
    assert_equal [ "thread", false ], Link::ExternalLink.on_item(todo).sole.values_at(:remote_type, :visible_to_clients)

    send_item item_request(kind: "todo", target_id: todo_lists(:later).id.to_s), key: "techat:thread:thr_202:cairn:todo"
    assert_response :created
    assert_equal todo_lists(:later), Todo.find(response.parsed_body.dig("item", "id")).todo_list
    send_item item_request(kind: "todo", target_id: todo_lists(:shelved).id.to_s), key: "techat:thread:thr_203:cairn:todo"
    assert_link_error "invalid_request", :bad_request
    send_item item_request(kind: "todo", target_id: todo_lists(:secret).id.to_s), key: "techat:thread:thr_204:cairn:todo"
    assert_link_error "invalid_request", :bad_request
  end

  test "Send to Cairn never starts an agent, even with a column that assigns and starts one" do
    agent = members(:pats_agent)
    @alpha.memberships.find_or_create_by!(member: agent)
    ColumnAutomation.configure!(column: columns(:alpha_todo), by: members(:person), auto_assign_agent_id: agent.id)
    @connection.update!(created_by: members(:person)) # paired by the agent's own owner, who could start it

    assert_no_difference -> { WorkRequest.count } do
      send_item item_request
      assert_response :created
      card = Card.find(response.parsed_body.dig("item", "id"))
      assert_equal columns(:alpha_doing), card.column, "the default skips a column with an automation"
      assert_empty card.assignees

      send_item item_request(target_id: columns(:alpha_todo).id.to_s), key: "techat:message:msg_905:cairn:card"
      assert_link_error "forbidden", :forbidden

      send_item item_request(kind: "todo"), key: "techat:thread:thr_201:cairn:todo"
      assert_response :created
    end
    assert_not Access.new(@connection).start?(agent)
  end

  test "agent-start fields, a message body, a bot trigger and every other invalid body are refused" do
    Dir[LINK_FIXTURES.join("invalid/cairn-techat-item-create-request/*.json")].each_with_index do |path, index|
      body = JSON.parse(File.read(path))
      body["project_id"] = @alpha.id.to_s if body.key?("project_id")
      assert_no_difference -> { Card.count + Todo.count } do
        send_item body, key: "k#{index}"
      end
      assert_link_error "invalid_request", :bad_request
    end
  end

  test "it needs items:write, an Idempotency-Key, a linked project and its own address" do
    send_item item_request, key: nil
    assert_link_error "invalid_request", :bad_request

    send_item item_request(project_id: projects(:beta).id.to_s)
    assert_link_error "invalid_request", :bad_request

    send_item item_request(project: projects(:beta)), project: projects(:beta)
    assert_link_error "not_found", :not_found
    send_item item_request.merge("project_id" => "999999"), project: Project.new(id: 999_999)
    assert_link_error "not_found", :not_found

    ref = item_request["external_ref"].merge("url" => "https://elsewhere.example.com/rooms/14/messages/msg_904")
    send_item item_request(external_ref: ref)
    assert_link_error "invalid_request", :bad_request

    @room.destroy!
    send_item item_request
    assert_link_error "not_found", :not_found, "a project linked to no room of this chat is not found"

    link_room(@connection, @alpha)
    @alpha.archive!(by: members(:person))
    send_item item_request
    assert_link_error "forbidden", :forbidden

    @connection.update!(scopes_granted_to_peer: %w[ previews:read ])
    send_item item_request
    assert_link_error "scope_missing", :forbidden
  end

  test "only a Link token reaches it, and a paused connection is refused" do
    post "/api/projects/#{@alpha.id}/items", params: item_request.to_json,
      headers: bearer(agent_token_on(@alpha)).merge("Content-Type" => "application/json", "Idempotency-Key" => "x")
    assert_response :not_found
    assert_nil response.parsed_body["created"]

    @connection.pause!(by: members(:owner))
    send_item item_request
    assert_link_error "connection_paused", :locked
  end

  # --- The project's chat chip (SPEC §12.1, §12.5) ---

  test "the team sees Open project chat; a client sees no chip and the chip's route is not found" do
    @room.update!(preview_fetched_at: Time.current, status: "Active")
    sign_in_as members(:person)
    get project_path(@alpha)
    assert_select ".linked-record--chat a", text: "Open project chat"
    assert_select "##{ActionView::RecordIdentifier.dom_id(@alpha, :link_chat_room)}"
    get project_linked_records_path(@alpha)
    assert_response :ok
    assert_select "a[href=?]", "#{TECHAT_ORIGIN}/rooms/14"

    client = client_on(@alpha)
    sign_in_as client
    get project_path(@alpha)
    assert_response :ok
    assert_select ".linked-records", count: 0
    assert_not_includes response.body, "Open project chat"
    assert_not_includes response.body, "#{TECHAT_ORIGIN}/rooms/14"
    get project_linked_records_path(@alpha)
    assert_response :not_found
    post project_linked_records_path(@alpha), params: { url: "#{TECHAT_ORIGIN}/rooms/15" }
    assert_response :not_found
    delete project_linked_record_path(@alpha, @room)
    assert_response :not_found
    assert Link::ExternalLink.exists?(@room.id)
  end

  test "a card's Sent from chip shows to the team, never to a client even on a card shown to clients" do
    send_item item_request
    card = Card.find(response.parsed_body.dig("item", "id"))
    card.update!(visible_to_clients: true)

    sign_in_as members(:person)
    get project_card_path(@alpha, card)
    assert_select "a[href=?]", "#{TECHAT_ORIGIN}/rooms/14/messages/msg_904"
    get project_linked_records_path(@alpha, card_id: card.id)
    assert_response :ok
    assert_includes response.body, "Safari checkout timeout thread"

    sign_in_as client_on(@alpha)
    get project_card_path(@alpha, card)
    assert_response :ok
    assert_not_includes response.body, "msg_904"
    get project_linked_records_path(@alpha, card_id: card.id)
    assert_response :not_found
  end

  test "a team member links a room by its address and unlinks it" do
    @room.destroy!
    sign_in_as members(:person)
    get project_path(@alpha)
    assert_select "input[name=url]"

    url = "#{TECHAT_ORIGIN}/rooms/15"
    with_fake_peer(->(_sent) { [ 200, techat_room_preview(url, id: "15", title: "Launch") ] }) do
      post project_linked_records_path(@alpha), params: { url: url }
    end
    assert_redirected_to project_path(@alpha)
    link = Link::ExternalLink.linked_to(@alpha).sole
    assert_equal [ "15", "Launch" ], link.values_at(:remote_id, :title)
    assert_equal [ "link.created" ], @connection.events.pluck(:event_type)

    delete project_linked_record_path(@alpha, link)
    assert_redirected_to project_path(@alpha)
    assert_empty Link::ExternalLink.linked_to(@alpha)
    assert_equal %w[ link.created link.deleted ], @connection.events.order(:id).pluck(:event_type)
  end

  test "with no chat connected, a project shows nothing of Link" do
    @connection.forget_locally!(by: members(:owner))
    @room.destroy!
    sign_in_as members(:person)
    get project_path(@alpha)
    assert_select ".linked-records", count: 0
    assert_not_includes response.body, "chat room"
  end

  # --- What the chat sent, after the fact ---

  test "a card or to-do sent from the chat says via the chat in the activity" do
    send_item item_request
    card = Card.find(response.parsed_body.dig("item", "id"))
    event = Event.find_by!(eventable: card, action: "created")
    assert_equal [ members(:owner), "Techat" ], [ event.actor, event.via ]

    send_item item_request(kind: "todo"), key: "techat:thread:thr_201:cairn:todo"
    todo = Todo.find(response.parsed_body.dig("item", "id"))
    assert_equal "Techat", Event.find_by!(eventable: todo, action: "created").via

    sign_in_as members(:person)
    get project_activity_path(@alpha)
    assert_select ".event__via", text: "via Techat", minimum: 2
  end

  test "a to-do from the chat never goes into a list shown to clients" do
    todo_lists(:punch).update!(visible_to_clients: true)
    send_item item_request(kind: "todo"), key: "techat:thread:thr_201:cairn:todo"
    assert_response :created
    assert_equal todo_lists(:later), Todo.find(response.parsed_body.dig("item", "id")).todo_list

    send_item item_request(kind: "todo", target_id: todo_lists(:punch).id.to_s), key: "techat:thread:thr_201:cairn:todo:punch"
    assert_link_error "forbidden", :forbidden

    todo_lists(:later).update!(visible_to_clients: true)
    assert_no_difference -> { Todo.count } do
      send_item item_request(kind: "todo"), key: "techat:thread:thr_201:cairn:todo:none"
    end
    assert_link_error "invalid_request", :bad_request
  end

  test "a card or to-do moved to another project keeps its Sent from chip, and a bad row never breaks the chip" do
    owner = members(:owner)
    beta = projects(:beta)
    send_item item_request
    card = Card.find(response.parsed_body.dig("item", "id"))
    send_item item_request(kind: "todo"), key: "techat:thread:thr_201:cairn:todo"
    todo = Todo.find(response.parsed_body.dig("item", "id"))

    Card::Transfer.new(card: card, column: columns(:beta_todo), by: owner).call
    Todo::Transfer.new(todo: todo, todo_list: todo_lists(:secret), by: owner).call
    assert_equal [ beta.id ], Link::ExternalLink.on_item(card).map(&:project_id)
    assert_equal [ beta.id ], Link::ExternalLink.on_item(todo).map(&:project_id)
    assert Link::ExternalLink.on_item(todo).sole.valid?

    sign_in_as owner
    thread = "#{TECHAT_ORIGIN}/rooms/14/threads/thr_201"
    with_fake_peer(->(_sent) { [ 200, techat_room_preview(thread, type: "thread", id: "thr_201", title: "Launch thread, renamed") ] }) do
      get project_linked_records_path(beta, todo_id: todo.id)
    end
    assert_response :ok
    assert_includes response.body, "Launch thread, renamed"

    stale = Link::ExternalLink.on_item(todo).sole
    stale.update_columns(project_id: @alpha.id, preview_fetched_at: nil)
    with_fake_peer(->(_sent) { [ 200, techat_room_preview(thread, type: "thread", id: "thr_201", title: "Renamed again") ] }) do
      get project_linked_records_path(beta, todo_id: todo.id)
    end
    assert_response :ok, "a row that no longer passes its checks still shows"
    assert_equal "Renamed again", stale.reload.title
  end

  test "a room the chat linked waits on the project page until the team accepts it; a client cannot" do
    @room.update!(pending: true)
    sign_in_as members(:person)
    get project_path(@alpha)
    assert_select ".linked-record--waiting", text: /Techat linked its room/
    assert_select ".linked-record--chat", count: 0
    assert_select "form[action=?]", project_linked_record_acceptance_path(@alpha, @room)

    client = client_on(@alpha)
    sign_in_as client
    post project_linked_record_acceptance_path(@alpha, @room)
    assert_response :not_found
    assert @room.reload.pending?

    sign_in_as members(:person)
    post project_linked_record_acceptance_path(@alpha, @room)
    assert_redirected_to project_path(@alpha)
    assert_not @room.reload.pending?
    post project_linked_record_acceptance_path(@alpha, @room)
    assert_response :not_found, "only a waiting link is accepted"

    @room.update!(pending: true)
    delete project_linked_record_acceptance_path(@alpha, @room)
    assert_redirected_to project_path(@alpha)
    assert_not Link::ExternalLink.exists?(@room.id)
    assert_equal [ "link.deleted" ], @connection.events.pluck(:event_type)
  end

  test "a link a CRM made on a card waits on the project page even with no chat to link and no project link" do
    @connection.pause!(by: members(:owner))
    @room.destroy!
    rapport, = link_connection
    card = cards(:frame_walls)
    link = rapport.external_links.create!(project: @alpha, card: card, remote_app: "rapport", remote_type: "deal", remote_id: "42",
      remote_url: "https://crm.example.com/deals/42", title: "Website rebuild", pending: true)
    sign_in_as members(:person)
    get project_path(@alpha)
    assert_select ".linked-record--waiting", text: /Rapport linked its deal/
    assert_select "form[action=?]", project_linked_record_acceptance_path(@alpha, link)

    rapport.forget_locally!(by: members(:owner))
    get project_path(@alpha)
    assert_select ".linked-records", count: 0
  end

  test "a waiting link is never previewed from the other app before it is accepted" do
    @room.update!(pending: true, preview_fetched_at: nil)
    sign_in_as members(:person)
    with_fake_peer(->(_sent) { flunk "no preview is asked for a waiting link" }) do |requests|
      get project_linked_records_path(@alpha)
      assert_response :ok
      assert_empty requests
    end
    assert_includes response.body, "Techat linked its room"
  end

  test "a paused chat shows no Open project chat and no Unlink, only the room's address" do
    @room.update!(preview_fetched_at: Time.current, status: "Active")
    @connection.pause!(by: members(:owner))
    sign_in_as members(:person)
    get project_path(@alpha)
    assert_not_includes response.body, "Open project chat"
    assert_select "form[action=?]", project_linked_record_path(@alpha, @room), count: 0
    assert_select ".linked-record a[href=?]", "#{TECHAT_ORIGIN}/rooms/14"
  end
end
