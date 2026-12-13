require "test_helper"

# Card priority (#66) on every surface: the card's edit form and detail rail,
# the board's tiles and Table view, My assignments, the HTTP API and MCP.
class CardPriorityIntegrationTest < ActionDispatch::IntegrationTest
  setup do
    @project = projects(:alpha)
    @board = boards(:alpha_board)
    @card = cards(:frame_walls)
    @pat = members(:person)
  end

  test "the edit form and the rail set and clear a priority" do
    sign_in_as @pat
    get edit_project_card_path(@project, @card)
    assert_select "select[name='card[priority]'] option", 5
    assert_select "select[name='card[priority]'] option[selected]", count: 1, text: "None"

    patch project_card_path(@project, @card), params: { card: { priority: "urgent" } }
    assert_redirected_to project_card_path(@project, @card)
    assert_equal "urgent", @card.reload.priority

    get project_card_path(@project, @card)
    assert_select "#card-priority .priority-meta.priority-meta--urgent", text: /Urgent/
    assert_select "#card-priority select#rail_card_priority option[selected][value='urgent']"

    patch project_card_path(@project, @card), params: { card: { priority: "" } }
    assert_nil @card.reload.priority
  end

  test "a priority that is not a level is refused on the web" do
    sign_in_as @pat
    patch project_card_path(@project, @card), params: { card: { priority: "critical" } }
    assert_response :unprocessable_entity
    assert_select ".form-errors", text: /Priority must be urgent, high, normal or low/
    assert_nil @card.reload.priority
  end

  test "a client reads a card's priority but gets no picker, and sees nothing when it is unset" do
    quinn = members(:other)
    @project.memberships.create!(member: quinn, role: "client")
    @card.update!(visible_to_clients: true)
    sign_in_as quinn

    get project_card_path(@project, @card)
    assert_response :success
    assert_select "#card-priority", count: 0

    @card.revise(by: @pat, priority: "high")
    get project_card_path(@project, @card)
    assert_select "#card-priority .priority-meta--high", text: /High/
    assert_select "#rail_card_priority", count: 0
  end

  test "the board shows urgent, high and low on tiles and leaves normal and unset quiet" do
    @card.revise(by: @pat, priority: "urgent")
    cards(:hang_doors).revise(by: @pat, priority: "normal")
    cards(:pour_footing).revise(by: @pat, priority: "low")
    sign_in_as @pat

    get project_board_path(@project, @board)
    assert_response :success
    assert_select "##{ActionView::RecordIdentifier.dom_id(@card)}[data-card-priority='urgent'] .priority-meta--urgent", text: /Urgent/
    assert_select "##{ActionView::RecordIdentifier.dom_id(cards(:hang_doors))}[data-card-priority='normal'] .priority-meta", count: 0
    assert_select "##{ActionView::RecordIdentifier.dom_id(cards(:pour_footing))} .priority-meta--low", text: /Low/
    assert_select "##{ActionView::RecordIdentifier.dom_id(@card)}[data-card-search$='Urgent']"
    assert_select "##{ActionView::RecordIdentifier.dom_id(cards(:hang_doors))}[data-card-search$='Normal']"
  end

  test "the Table view has a sortable Priority column, unset sorting last" do
    @card.revise(by: @pat, priority: "high")
    sign_in_as @pat

    get project_board_path(@project, @board, view: "table")
    assert_response :success
    assert_select "#board-table thead button.board-table__sort[data-type='number']", text: "Priority"
    assert_select "#board-table tr##{ActionView::RecordIdentifier.dom_id(@card, :row)} td[data-sort-value='1'] .priority-meta--high"
    assert_select "#board-table tr##{ActionView::RecordIdentifier.dom_id(cards(:hang_doors), :row)} td[data-sort-value='4']", text: "—"
  end

  test "My assignments shows a card's priority beside its due date" do
    cards(:pour_footing).revise(by: @pat, priority: "urgent")
    sign_in_as @pat
    get assignments_path
    assert_select "#assignment_#{ActionView::RecordIdentifier.dom_id(cards(:pour_footing))} .assignment__facts .priority-meta--urgent"
    assert_select "#assignment_#{ActionView::RecordIdentifier.dom_id(todos(:paint))} .priority-meta", count: 0
  end

  test "the HTTP API creates, reads, changes and clears a priority, and refuses a wrong one" do
    headers = bearer(agent_token_on(@project))

    post "/api/boards/#{@board.id}/cards", headers: headers, params: { title: "Order trusses", priority: "high" }, as: :json
    assert_response :created
    assert_equal "high", response.parsed_body["priority"]
    card = Card.find(response.parsed_body["id"])
    assert_equal "high", card.priority

    get "/api/cards/#{@card.id}", headers: headers
    assert_response :ok
    assert response.parsed_body.key?("priority")
    assert_nil response.parsed_body["priority"]

    patch "/api/cards/#{card.id}", headers: headers, params: { priority: "urgent" }, as: :json
    assert_response :ok
    assert_equal "urgent", response.parsed_body["priority"]

    patch "/api/cards/#{card.id}", headers: headers, params: { priority: "someday" }, as: :json
    assert_response :unprocessable_entity
    assert_match(/Priority must be one of urgent, high, normal, low/, response.parsed_body["error"])
    assert_equal "urgent", card.reload.priority

    patch "/api/cards/#{card.id}", headers: headers, params: { priority: "" }, as: :json
    assert_response :ok
    assert_nil response.parsed_body["priority"]
    assert_nil card.reload.priority

    patch "/api/cards/#{card.id}", headers: headers, params: { priority: "low" }, as: :json
    patch "/api/cards/#{card.id}", headers: headers, params: { priority: nil }, as: :json
    assert_response :ok
    assert_nil response.parsed_body["priority"]
    assert_nil card.reload.priority

    get "/api/projects/#{@project.id}", headers: headers
    tile = response.parsed_body["boards"].first["columns"].flat_map { |column| column["cards"] }.find { |each| each["id"] == @card.id }
    assert tile.key?("priority")
  end

  test "my_assignments over the API carries each card's priority" do
    cards(:pour_footing).update!(priority: "low")
    cards(:pour_footing).card_assignments.create!(member: members(:pats_agent)) unless cards(:pour_footing).assignees.include?(members(:pats_agent))

    get "/api/assignments", headers: bearer(agent_token_on(@project))
    assert_response :ok
    card = response.parsed_body["cards"].find { |each| each["id"] == cards(:pour_footing).id }
    assert_equal "low", card["priority"]
  end

  test "MCP create_card and update_card take a priority, described with its levels" do
    @token = agent_token_on(@project)
    tools = mcp("tools/list")["tools"]
    create = tools.find { |tool| tool["name"] == "create_card" }
    update = tools.find { |tool| tool["name"] == "update_card" }
    assert_equal Card::Priority::NAMES, create["inputSchema"]["properties"]["priority"]["enum"]
    assert_equal [ *Card::Priority::NAMES, "", nil ], update["inputSchema"]["properties"]["priority"]["enum"]
    assert_equal %w[ string null ], update["inputSchema"]["properties"]["priority"]["type"]

    made = tool("create_card", board_id: @board.id, title: "Brace the walls", priority: "normal")
    assert_equal "normal", made["priority"]
    changed = tool("update_card", card_id: made["id"], priority: "urgent")
    assert_equal "urgent", changed["priority"]
    assert_equal "urgent", Card.find(made["id"]).priority

    cleared = tool("update_card", card_id: made["id"], priority: nil)
    assert_nil cleared["priority"]
    tool("update_card", card_id: made["id"], priority: "urgent")

    refused = mcp("tools/call", name: "update_card", arguments: { card_id: made["id"], priority: "asap" })
    assert refused["isError"], refused.inspect
    assert_equal "urgent", Card.find(made["id"]).priority
  end

  private
    def mcp(method, **params)
      @rpc_id = (@rpc_id || 0) + 1
      post "/mcp", headers: bearer(@token).merge("Accept" => "application/json, text/event-stream"), as: :json,
        params: { jsonrpc: "2.0", id: @rpc_id, method: method, params: params }
      assert_response :ok
      assert_nil response.parsed_body["error"], response.parsed_body.inspect
      response.parsed_body["result"]
    end

    def tool(name, **arguments)
      result = mcp("tools/call", name: name, arguments: arguments)
      assert_not result["isError"], result.inspect
      JSON.parse(result["content"].first["text"])
    end
end
