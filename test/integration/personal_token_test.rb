require "test_helper"

# A person's own token on the API: it acts as them, says so wherever what
# they did is shown, and starts no agent unless it was made to.
class PersonalTokenTest < ActionDispatch::IntegrationTest
  setup do
    @pat = members(:person)
    @agent = members(:pats_agent)
    @card = cards(:frame_walls)
    projects(:alpha).memberships.create!(member: @agent)
  end

  test "what it does is the person's, via the token" do
    token = personal_token(@pat, "write", name: "n8n")
    patch "/api/cards/#{@card.id}", headers: bearer(token), params: { column_id: columns(:alpha_doing).id }, as: :json
    assert_response :ok

    event = Event.where(action: "moved").last
    assert_equal [ @pat, "n8n" ], [ event.actor, event.via ]
    get "/api/events", headers: bearer(token)
    assert_equal "Pat Person · via n8n", response.parsed_body["data"].last["via"]

    _record, sams = AccessToken.issue_personal!(members(:teammate), name: "script", scopes: %w[ write ], by: members(:teammate))
    post "/api/cards/#{@card.id}/comments", headers: bearer(sams), params: { body: "Hi" }, as: :json
    get "/api/events", headers: bearer(token)
    assert_equal "Sam Teammate · via script", response.parsed_body["data"].last["via"]

    sign_in_as members(:teammate)
    get project_activity_path(projects(:alpha))
    assert_select "##{ActionView::RecordIdentifier.dom_id(event)} .event__via", "via n8n"
  end

  test "what is done on the web or by an agent is not via anything" do
    sign_in_as @pat
    patch project_card_placement_path(projects(:alpha), @card), params: { placement: { column_id: columns(:alpha_doing).id, position: 0 } }
    assert_nil Event.last.via
    patch "/api/cards/#{@card.id}", headers: bearer(agent_token_on(projects(:alpha))), params: { column_id: columns(:alpha_done).id }, as: :json
    assert_equal [ @agent, nil ], [ Event.last.actor, Event.last.via ]
    assert Event.last.token
  end

  test "assigning an agent starts nothing without start_agents" do
    token = personal_token(@pat, "write", "manage")
    assert_no_difference -> { WorkRequest.count } do
      patch "/api/cards/#{@card.id}", headers: bearer(token), params: { assignee_ids: [ @agent.id ] }, as: :json
      assert_response :ok
      post "/api/boards/#{boards(:alpha_board).id}/cards/bulk", headers: bearer(token),
        params: { card_ids: [ cards(:hang_doors).id ], change: "assign", assignee_id: @agent.id }, as: :json
      assert_response :ok
      post "/api/todo_lists/#{todo_lists(:punch).id}/todos", headers: bearer(token), params: { title: "x", assignee_ids: [ @agent.id ] }, as: :json
      assert_response :created
      post "/mcp", headers: bearer(token).merge("Accept" => "application/json, text/event-stream"), as: :json,
        params: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "update_card", arguments: { card_id: cards(:pour_footing).id, assignee_ids: [ @agent.id ] } } }
      assert_not response.parsed_body.dig("result", "isError")
      post "/api/work", headers: bearer(token), params: { type: "card", id: @card.id, agent_id: @agent.id }, as: :json
      assert_response :forbidden
      post "/api/work/next", headers: bearer(token), as: :json
      assert_response :forbidden
    end
    assert_equal [ @agent ], @card.reload.assignees
  end

  test "nor does moving a card into a column that starts one, or handing on a step" do
    ColumnAutomation.configure!(column: columns(:alpha_doing), by: @pat, auto_assign_agent_id: @agent.id)
    token = personal_token(@pat, "write")
    assert_no_difference -> { WorkRequest.count } do
      patch "/api/cards/#{@card.id}", headers: bearer(token), params: { column_id: columns(:alpha_doing).id }, as: :json
      patch "/api/steps/#{steps(:raise_walls).id}", headers: bearer(token), params: { assignee_id: @agent.id }, as: :json
      assert_response :ok
      patch "/api/steps/#{steps(:studs).id}", headers: bearer(token), params: { completed: true }, as: :json
      assert_response :ok
    end
  end

  test "a step given through it starts no agent later, when another agent finishes the step before" do
    worker = Member.create!(kind: "agent", name: "First", owned_by: @pat)
    request = assign_agent(@card, agent: worker)
    token = personal_token(@pat, "write")
    patch "/api/steps/#{steps(:raise_walls).id}", headers: bearer(token), params: { assignee_id: @agent.id }, as: :json
    assert_response :ok
    handed = WorkRequest.hand_out([ worker.id ])
    assert_equal request, handed
    handed.start!(claim: handed.claim)

    assert_no_difference -> { WorkRequest.count } do
      patch "/api/steps/#{steps(:studs).id}", headers: bearer(AgentToken.issue!(worker)), params: { completed: true }, as: :json
      assert_response :ok
    end
  end

  test "work already asked for goes on when its person acts through a token that could not have asked" do
    request = assign_agent(@card)
    token = personal_token(@pat, "write", "manage")
    patch "/api/cards/#{@card.id}", headers: bearer(token), params: { title: "Frame all the walls" }, as: :json
    get "/api/work/#{request.id}", headers: bearer(token)
    assert_equal "queued", response.parsed_body["status"]
    delete "/api/projects/#{projects(:alpha).id}/members/#{members(:teammate).id}", headers: bearer(token)
    assert_response :ok
    assert request.reload.queued?
  end

  test "with start_agents, assigning starts the agent" do
    token = personal_token(@pat, "start_agents")
    assert_difference -> { WorkRequest.count }, 1 do
      patch "/api/cards/#{@card.id}", headers: bearer(token), params: { assignee_ids: [ @agent.id ] }, as: :json
    end
    work = WorkRequest.last
    post "/api/work/#{work.id}/cancel", headers: bearer(token), as: :json
    assert_equal "cancelled", response.parsed_body["status"]
    post "/api/work", headers: bearer(token), params: { type: "card", id: @card.id, agent_id: @agent.id }, as: :json
    assert_response :created
    assert_equal "queued", response.parsed_body["status"]
  end

  test "deleting for good and managing need manage" do
    @card.trash!(by: @pat)
    delete "/api/trash", headers: bearer(personal_token(@pat, "write")), params: { type: "card", id: @card.id }, as: :json
    assert_response :forbidden
    assert_match(/manage scope/, response.parsed_body["error"])
    post "/api/projects", headers: bearer(personal_token(@pat, "write")), params: { name: "New" }, as: :json
    assert_response :forbidden

    token = personal_token(@pat, "manage")
    delete "/api/trash", headers: bearer(token), params: { type: "card", id: @card.id }, as: :json
    assert_response :ok
    assert_not Card.exists?(@card.id)
    post "/api/projects", headers: bearer(token), params: { name: "New" }, as: :json
    assert_response :created
    assert_equal [ @pat ], Project.find(response.parsed_body["id"]).members
  end

  test "it opens no web page" do
    token = personal_token(@pat, "manage")
    [ connect_path, profile_path, project_path(projects(:alpha)) ].each do |path|
      get path, headers: bearer(token)
      assert_redirected_to new_session_path
    end
    assert_no_difference(-> { AccessToken.count }) { post access_tokens_path, headers: bearer(token), params: { access_token: { name: "x" } } }
    get "/api/connector/work", headers: bearer(token)
    assert_response :unauthorized
  end

  test "a client's sees only what clients are shown" do
    client = members(:other)
    projects(:alpha).memberships.create!(member: client, role: "client")
    @card.update!(visible_to_clients: true)
    Board.start(project: projects(:alpha), by: @pat, name: "Private board")
    Note.write(project: projects(:alpha), by: @pat, title: "Margins")
    token = personal_token(client, "manage")

    get "/api/projects/#{projects(:alpha).id}", headers: bearer(token)
    assert_equal [ "Build Board" ], response.parsed_body["boards"].map { |board| board["name"] }
    assert_empty response.parsed_body["notes"]
    get "/api/projects/#{projects(:alpha).id}/cards", headers: bearer(token)
    assert_equal [ @card.id ], response.parsed_body["data"].map { |card| card["id"] }
    get "/api/projects/#{projects(:alpha).id}/SKILL.md", headers: bearer(token)
    assert_response :ok
    assert_no_match(/Private board|Sam Teammate/, response.body)
    get "/api/events", headers: bearer(token)
    assert_empty response.parsed_body["data"].map { |event| event.dig("item", "title") } - [ @card.title ]

    %w[ boards members labels folders calendar_events trash addable_members ].each do |type|
      get "/api/projects/#{projects(:alpha).id}/#{type}", headers: bearer(token)
      assert_response :not_found, type
    end
    patch "/api/cards/#{@card.id}", headers: bearer(token), params: { title: "Mine" }, as: :json
    assert_response :forbidden
    post "/api/projects/#{projects(:alpha).id}/members", headers: bearer(token), params: { member_id: members(:teammate).id }, as: :json
    assert_response :not_found
    delete "/api/projects/#{projects(:alpha).id}/archive", headers: bearer(token)
    assert_response :not_found
    post "/api/cards/#{@card.id}/comments", headers: bearer(token), params: { body: "Looks good" }, as: :json
    assert_response :created
  end
end
