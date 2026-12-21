require "test_helper"

# The MCP endpoint over streamable HTTP, driven the way an MCP client does:
# initialize, list the tools, then call them through a card's life.
class McpTest < ActionDispatch::IntegrationTest
  ALL_TOOLS = %w[ list_projects read_project read_item my_assignments search list_check_ins create_card update_card move_card add_step update_step create_todo update_todo complete_todo add_comment answer_check_in
    list_items list_events manage_project manage_board manage_cards manage_todos write manage_docs manage_calendar manage_check_ins
    manage_comments manage_trash next_work report_work me read_work cancel_work ].freeze
  READ_TOOLS = %w[ list_projects read_project read_item my_assignments search list_check_ins list_items list_events me read_work ].freeze

  setup do
    @agent = members(:pats_agent)
    @token = agent_token_on(projects(:alpha))
    @card = cards(:frame_walls)
    @id = 0
  end

  test "initializes and lists every tool, each described for an agent" do
    result = rpc("initialize", protocolVersion: "2025-11-25", capabilities: {}, clientInfo: { name: "test", version: "1" })
    assert_equal "cairn", result["serverInfo"]["name"]
    assert_match(/read a card/, result["instructions"])
    assert_nil response.headers["Mcp-Session-Id"], "stateless: no session to keep"

    tools = rpc("tools/list")["tools"]
    assert_equal ALL_TOOLS.sort, tools.map { |tool| tool["name"] }.sort
    tools.each { |tool| assert_operator tool["description"].length, :>, 60, tool["name"] }
  end

  test "a card's life: read it, comment, tick its steps, move it to done" do
    projects = call_tool("list_projects")
    assert_equal [ "Alpha Build" ], projects["projects"].map { |project| project["name"] }

    home = call_tool("read_project", project_id: projects(:alpha).id)
    assert_includes home["boards"].first["columns"].first["cards"].map { |card| card["id"] }, @card.id

    card = call_tool("read_item", type: "card", id: @card.id)
    assert_equal "Frame the walls", card["title"]
    done = card["columns"].find { |column| column["name"] == "Done" }

    comment = call_tool("add_comment", type: "card", id: @card.id, body: "On it.")
    assert_equal "Builder Bot (Pat Person's agent)", comment["author"]["name"]

    card["steps"].reject { |step| step["completed"] }.each do |step|
      assert call_tool("update_step", step_id: step["id"], completed: true)["completed"]
    end

    moved = call_tool("move_card", card_id: @card.id, column_id: done["id"])
    assert_equal "Done", moved["column"]["name"]

    @card.reload
    assert_equal columns(:alpha_done), @card.column
    assert @card.steps.all?(&:completed?)
    assert_equal [ @agent ], @card.comments.map(&:author)
  end

  test "creates a card, completes a to-do and lists assignments" do
    created = call_tool("create_card", board_id: boards(:alpha_board).id, title: "Agent card", description: "From MCP")
    assert_equal "To do", created["column"]["name"]
    assert_equal @agent, Card.find(created["id"]).created_by

    assert call_tool("complete_todo", todo_id: todos(:nails).id)["completed"]
    assert_equal @agent, todos(:nails).reload.completed_by

    todos(:paint).revise(by: members(:person), assignee_ids: [ @agent.id ])
    assert_equal [ todos(:paint).id ], call_tool("my_assignments")["todos"].map { |todo| todo["id"] }
  end

  test "a project the agent is not on is not found, and a bad move is refused, as tool errors" do
    result = call_tool_raw("read_item", type: "card", id: cards(:beta_card).id)
    assert result["isError"]
    assert_match(/Not found/, result["content"].first["text"])

    result = call_tool_raw("move_card", card_id: @card.id, column_id: columns(:beta_todo).id)
    assert result["isError"]
    assert_equal columns(:alpha_todo), @card.reload.column
  end

  test "a read-only token sees only the tools that read, and cannot call a write" do
    @token = AgentToken.issue!(@agent, read_only: true)

    assert_equal READ_TOOLS.sort, rpc("tools/list")["tools"].map { |tool| tool["name"] }.sort
    assert_equal "Frame the walls", call_tool("read_item", type: "card", id: @card.id)["title"]

    post "/mcp", headers: mcp_headers, as: :json,
      params: { jsonrpc: "2.0", id: 99, method: "tools/call", params: { name: "add_comment", arguments: { type: "card", id: @card.id, body: "Hi" } } }
    body = response.parsed_body
    assert(body["error"] || body.dig("result", "isError"), "a write tool is refused: #{body}")
    assert_empty @card.comments
  end

  test "GET and DELETE get the stateless transport's own answers" do
    get "/mcp", headers: mcp_headers
    assert_response :method_not_allowed, "no stream to open"
    delete "/mcp", headers: mcp_headers
    assert_response :ok, "no session to end"
  end

  test "no token, a bad one or a revoked one gets 401" do
    post "/mcp", params: { jsonrpc: "2.0", id: 1, method: "tools/list" }, as: :json
    assert_response :unauthorized

    @token = "cairn_wrong"
    post "/mcp", headers: mcp_headers, params: { jsonrpc: "2.0", id: 1, method: "tools/list" }, as: :json
    assert_response :unauthorized

    @token = agent_token_on(projects(:alpha))
    @agent.revoke!(by: members(:owner))
    post "/mcp", headers: mcp_headers, params: { jsonrpc: "2.0", id: 1, method: "tools/list" }, as: :json
    assert_response :unauthorized
  end

  private
    def mcp_headers
      bearer(@token).merge("Accept" => "application/json, text/event-stream")
    end

    def rpc(method, **params)
      post "/mcp", headers: mcp_headers, as: :json, params: { jsonrpc: "2.0", id: @id += 1, method: method, params: params }
      assert_response :ok
      body = response.parsed_body
      assert_nil body["error"], body.inspect
      body["result"]
    end

    def call_tool_raw(name, **arguments)
      rpc("tools/call", name: name, arguments: arguments)
    end

    def call_tool(name, **arguments)
      result = call_tool_raw(name, **arguments)
      assert_not result["isError"], result.inspect
      JSON.parse(result["content"].first["text"])
    end
end
