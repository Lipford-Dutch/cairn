require "test_helper"

# Input of the wrong shape over MCP: unknown arguments are invalid params,
# the shapes the API refuses are refused here too (one Cairn::AgentApi::Input),
# failures are logged without arguments, and refusals before the transport
# are JSON-RPC errors.
class McpInputTest < ActionDispatch::IntegrationTest
  setup do
    @token = agent_token_on(projects(:alpha))
    @card = cards(:frame_walls)
  end

  test "an argument a tool does not take is -32602 naming it, on every tool" do
    Cairn::Mcp::TOOLS.each do |tool|
      # start_work is a person's (start_agents); an agent is never offered it.
      @token = personal_token(members(:person), "start_agents") if tool.name_value == "start_work"
      body = call(tool.name_value, **tool_arguments.fetch(tool.name_value), zzz: 1)
      assert_equal(-32602, body.dig("error", "code"), "#{tool.name_value}: #{body}")
      assert_match(/zzz/, body.dig("error", "message"))
    end
  end

  test "wrong shapes are refused as tool errors and change nothing" do
    @card.update!(due_on: Date.new(2026, 12, 25))
    {
      "move_card" => { card_id: @card.id, column_id: columns(:alpha_done).id, position: -1 },
      "create_card" => { board_id: boards(:alpha_board).id, title: "x", due_on: "2026-02-30" },
      "update_step" => { step_id: steps(:studs).id, completed: "maybe" },
      "complete_todo" => { todo_id: todos(:nails).id, completed: 2 },
      "add_comment" => { type: "card", id: @card.id, body: "x" * (Comment::MAX_LENGTH + 1) },
      "search" => { query: "x" * (Search::MAX_LENGTH + 1) },
      "read_item" => { type: "card", id: "seven" }
    }.each do |name, arguments|
      result = call(name, **arguments)["result"]
      assert result && result["isError"], "#{name}: #{result}"
    end
    assert_equal columns(:alpha_todo), @card.reload.column
    assert_equal Date.new(2026, 12, 25), @card.due_on
    assert_not steps(:studs).reload.completed?
    assert_not todos(:nails).reload.completed?
    assert_empty @card.comments
  end

  test "read_item reads a to-do list with its completed to-dos" do
    result = call("read_item", type: "todo_list", id: todo_lists(:punch).id)["result"]
    list = JSON.parse(result["content"].first["text"])
    assert_includes list["completed_todos"].map { |todo| todo["id"] }, todos(:sweep).id
  end

  test "a failed tool is logged by name and error class, without its arguments or the token" do
    log = StringIO.new
    logger = ActiveSupport::Logger.new(log)
    Rails.logger.broadcast_to(logger)
    call("read_item", type: "card", id: cards(:beta_card).id)
    call("add_comment", type: "card", id: @card.id, body: "secret-words " * 1000)
    Rails.logger.stop_broadcasting_to(logger)

    assert_match "MCP tool read_item failed: ActiveRecord::RecordNotFound", log.string
    assert_match "MCP tool add_comment failed: Cairn::AgentApi::Invalid", log.string
    assert_not_includes log.string.lines.grep(/MCP tool/).join, "secret-words"
    assert_not_includes log.string, @token
  end

  test "too many requests is a JSON-RPC error with Retry-After" do
    AgentAuthentication::RATE_LIMIT.times { get "/api/projects", headers: bearer(@token) }

    body = call("list_projects")
    assert_response :too_many_requests
    assert_equal "60", response.headers["Retry-After"]
    assert_equal "2.0", body["jsonrpc"]
    assert_equal 7, body["id"]
    assert_match(/Too many requests/, body.dig("error", "message"))

    get "/api/projects", headers: bearer(@token)
    assert_response :too_many_requests
    assert_equal "60", response.headers["Retry-After"]
    assert response.parsed_body["error"]
  end

  test "no token is a JSON-RPC error too" do
    post "/mcp", params: { jsonrpc: "2.0", id: 3, method: "tools/list" }, as: :json
    assert_response :unauthorized
    assert_equal 3, response.parsed_body["id"]
    assert response.parsed_body.dig("error", "message")
  end

  private
    def call(name, **arguments)
      post "/mcp", headers: bearer(@token).merge("Accept" => "application/json, text/event-stream"), as: :json,
        params: { jsonrpc: "2.0", id: 7, method: "tools/call", params: { name: name, arguments: arguments } }
      response.parsed_body
    end
end
