require "test_helper"

# What an agent can see of work and why it is refused (review 2026-12-21,
# issue #90): MCP reads, starts and cancels work as HTTP does, a card or
# to-do says what agent work is on it, refusals say why, and an agent that
# pulls its own work is recorded as doing so.
class AgentWorkVisibilityTest < ActionDispatch::IntegrationTest
  setup do
    @pat = members(:person)
    @agent = members(:pats_agent)
    @token = agent_token_on(projects(:alpha))
    @card = cards(:frame_walls)
  end

  test "over MCP an agent reads who it is and its work, also through read_item" do
    me = tool("me")
    assert_equal [ @agent.id, "agent" ], me.dig("member").values_at("id", "kind")
    assert_equal @pat.id, me.dig("owned_by", "id")

    request = assign_agent(@card)
    work = tool("read_work", work_request_id: request.id)
    assert_equal [ request.id, "queued", @pat.id ], [ work["id"], work["status"], work.dig("requested_by", "id") ]
    assert_equal work, tool("read_item", type: "work_request", id: request.id)
  end

  test "a card's and a to-do's answers carry their agent work, over HTTP and MCP" do
    request = assign_agent(@card)
    get "/api/cards/#{@card.id}", headers: bearer(@token)
    work = response.parsed_body["work"]
    assert_equal 1, work.size
    assert_equal [ request.id, "queued", @agent.id, @pat.id ],
      [ work[0]["id"], work[0]["status"], work[0].dig("agent", "id"), work[0].dig("requested_by", "id") ]
    assert_equal request.created_at.as_json, work[0]["requested_at"]
    assert_equal work, tool("read_item", type: "card", id: @card.id)["work"]

    todo = todos(:paint)
    assert_empty tool("read_item", type: "todo", id: todo.id)["work"]
    assign_agent(todo)
    assert_equal [ "queued" ], tool("read_item", type: "todo", id: todo.id)["work"].map { |each| each["status"] }
  end

  test "an agent pulling work sees it was cancelled, by whom and why, and is told why its report is refused" do
    request = assign_agent(@card)
    taken = tool("next_work")["work"]
    request.reload.cancel!(by: @pat)

    work = tool("read_work", work_request_id: request.id)
    assert_equal [ "cancelled", @pat.id ], [ work["status"], work.dig("cancelled_by", "id") ]

    refused = tool_raw("report_work", work_request_id: request.id, claim: taken["claim"], status: "finished")
    assert refused["isError"]
    assert_equal "Refused: it was cancelled by Pat Person; stop working on it.", refused["content"].first["text"]

    post "/api/work/#{request.id}/report", headers: bearer(@token), params: { claim: taken["claim"], status: "progress", message: "Still going" }, as: :json
    assert_response :conflict
    assert_equal "Refused: it was cancelled by Pat Person; stop working on it.", response.parsed_body["error"]
  end

  test "work cancelled for a reason gives the reason" do
    request = assign_agent(@card)
    taken = tool("next_work")["work"]
    @card.revise(by: @pat, assignee_ids: [])

    text = tool_raw("report_work", work_request_id: request.id, claim: taken["claim"], status: "started")["content"].first["text"]
    assert_equal "Refused: it was cancelled by Pat Person: its agent was unassigned; stop working on it.", text
  end

  test "start_work and cancel_work are MCP tools for a person's token, with the same rules as HTTP" do
    assert_not_includes tool_names, "start_work", "an agent starts no one"
    assert_includes tool_names, "cancel_work"
    request = assign_agent(@card)
    refused = tool_raw("cancel_work", work_request_id: request.id)
    assert refused["isError"]
    assert_match(/only whoever asked for it, or its agent's owner/, refused["content"].first["text"])
    assert request.reload.queued?

    @token = personal_token(@pat, "start_agents")
    assert_includes tool_names, "start_work"
    assert_equal "cancelled", tool("cancel_work", work_request_id: request.id)["status"]
    assert_equal @pat, request.reload.cancelled_by

    started = tool("start_work", type: "card", id: @card.id, agent_id: @agent.id)
    assert_equal [ "queued", @pat.id ], [ started["status"], started.dig("requested_by", "id") ]

    @token = personal_token(@pat, "write", name: "No starting")
    assert_not_includes tool_names, "start_work"
  end

  test "an agent refused a new project is told its owner has not allowed it, and where that is set" do
    post "/api/projects", headers: bearer(@token), params: { name: "Mine" }, as: :json
    assert_response :forbidden
    assert_equal "Your owner, Pat Person, has not let you start or manage projects; they can turn that on under " \
      "Your agents on their profile (Let it start projects)", response.parsed_body["error"]

    text = tool_raw("manage_project", action: "create_project", name: "Mine")["content"].first["text"]
    assert_match(/\ANot allowed: your owner, Pat Person, has not let you start/, text)
  end

  test "not found reads the same for an unknown path and a missing record" do
    get "/api/nothing-here", headers: bearer(@token)
    unknown = response.parsed_body
    get "/api/cards/999999", headers: bearer(@token)
    assert_equal unknown, response.parsed_body
    assert_equal({ "error" => "Not found." }, unknown)
    assert_match(/\ANot found\./, tool_raw("read_work", work_request_id: 999_999)["content"].first["text"])
  end

  test "pulling work notes when the agent asked, and that the agent took it, not a connector" do
    assert_not @agent.pulls_work?
    request = assign_agent(@card)
    freeze_time do
      tool("next_work")
      assert_equal Time.current, @agent.reload.work_asked_at
    end
    assert @agent.pulls_work?
    assert request.reload.taken_by_agent?

    other = assign_agent(cards(:hang_doors))
    assert other.waiting_for_agent?
    assert_not other.waiting_for_connector?, "an agent that pulls waits for nobody's connector"
    taken = WorkRequest.hand_out([ @agent.id ])
    assert_equal other, taken
    assert_not taken.reload.taken_by_agent?, "a connector took this one"
  end

  test "Markdown that takes too long to read is a plain 422" do
    limit = Cairn::AgentApi::Shapes.markdown_time_limit
    Cairn::AgentApi::Shapes.markdown_time_limit = 0.001
    post "/api/cards/#{@card.id}/comments", headers: bearer(@token),
      params: { body: "| a | <b> |\n|---|---|\n| [x](y) | - <z> |\n\n" * 2_000 }, as: :json
    assert_response :unprocessable_entity
    assert_equal "The text took too long to read as Markdown; send it shorter, or in parts", response.parsed_body["error"]
    assert_empty @card.comments
  ensure
    Cairn::AgentApi::Shapes.markdown_time_limit = limit
  end

  private
    def mcp(method, **params)
      post "/mcp", headers: bearer(@token).merge("Accept" => "application/json, text/event-stream"), as: :json,
        params: { jsonrpc: "2.0", id: 1, method: method, params: params }
      assert_response :ok
      response.parsed_body["result"]
    end

    def tool_names
      mcp("tools/list")["tools"].map { |each| each["name"] }
    end

    def tool_raw(name, **arguments)
      mcp("tools/call", name: name, arguments: arguments)
    end

    def tool(name, **arguments)
      result = tool_raw(name, **arguments)
      assert_not result["isError"], result.inspect
      result["structuredContent"]
    end
end
