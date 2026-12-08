require "test_helper"

class AgentCheckInsTest < ActionDispatch::IntegrationTest
  setup do
    @alpha = projects(:alpha)
    @beta = projects(:beta)
    @pat = members(:person)
    @quinn = members(:other)
    @agent = members(:pats_agent)
    @token = agent_token_on(@alpha)
    @ro_token = AgentToken.issue!(@agent, read_only: true)
    @check_in = CheckIn.start(project: @alpha, by: @pat, question: "What did you ship?", frequency: "weekly", days_of_week: "1")
    @beta_check_in = CheckIn.start(project: @beta, by: @quinn, question: "Beta secret check-in?")
    @id = 0
  end

  test "HTTP API lists project check-ins and posts an agent answer" do
    get "/api/projects/#{@alpha.id}/check_ins", headers: bearer(@token)
    assert_response :success
    body = response.parsed_body
    found = body["check_ins"].find { |c| c["id"] == @check_in.id }
    assert found
    assert_equal false, found["answered_current"]

    post "/api/check_ins/#{@check_in.id}/answers", headers: bearer(@token), as: :json,
      params: { body: "Shipped the check-in API.\n\nAll tests green.", asked_on: "2026-12-08" }
    assert_response :created
    answer = response.parsed_body
    assert_equal "2026-12-08", answer["asked_on"]
    assert_equal "Builder Bot (Pat Person's agent)", answer["member"]["name"]
    assert_match(/Shipped the check-in API/, answer["body"])

    # Read-only token can list, cannot answer.
    get "/api/projects/#{@alpha.id}/check_ins", headers: bearer(@ro_token)
    assert_response :success
    post "/api/check_ins/#{@check_in.id}/answers", headers: bearer(@ro_token), as: :json, params: { body: "Nope" }
    assert_response :forbidden

    # Off-project check-ins return 404.
    get "/api/projects/#{@beta.id}/check_ins", headers: bearer(@token)
    assert_response :not_found
    post "/api/check_ins/#{@beta_check_in.id}/answers", headers: bearer(@token), as: :json, params: { body: "Nope" }
    assert_response :not_found
  end

  test "MCP list_check_ins and answer_check_in work end to end" do
    listed = call_tool("list_check_ins", project_id: @alpha.id)
    assert_includes listed["check_ins"].map { |c| c["id"] }, @check_in.id

    answered = call_tool("answer_check_in", check_in_id: @check_in.id, body: "Automated MCP update.")
    assert_equal @check_in.id, answered["check_in_id"]
    assert_match(/Automated MCP update/, answered["body"])

    listed_after = call_tool("list_check_ins", project_id: @alpha.id)
    found_after = listed_after["check_ins"].find { |c| c["id"] == @check_in.id }
    assert_equal true, found_after["answered_current"]
  end

  private
    def mcp_headers
      bearer(@token).merge("Accept" => "application/json, text/event-stream")
    end

    def call_tool(name, **arguments)
      post "/mcp", headers: mcp_headers, as: :json,
        params: { jsonrpc: "2.0", id: @id += 1, method: "tools/call", params: { name: name, arguments: arguments } }
      assert_response :ok
      result = response.parsed_body["result"]
      assert_not result["isError"], result.inspect
      JSON.parse(result["content"].first["text"])
    end
end
