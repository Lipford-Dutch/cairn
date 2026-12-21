require "test_helper"

# Search for agents, over the HTTP API and the MCP tool: both ask M11's
# Search for the agent, so it never finds an item in a project it is not on
# nor another member's draft.
class AgentSearchTest < ActionDispatch::IntegrationTest
  setup do
    SearchEntry.rebuild!
    @agent = members(:pats_agent)
    @token = agent_token_on(projects(:alpha))
    pat, quinn = members(:person), members(:other)

    @card = columns(:alpha_todo).add_card(by: pat, title: "Order basalt tiles")
    @step = @card.add_step(by: pat, title: "Count basalt boxes")
    @secret = columns(:beta_todo).add_card(by: quinn, title: "Secret basalt plan")
    @draft = Note.write(project: projects(:alpha), by: pat, title: "Basalt draft", body: "<p>basalt</p>", draft: true)
    @own_draft = Note.write(project: projects(:alpha), by: @agent, title: "Agent basalt draft", body: "<p>x</p>", draft: true)
  end

  test "the API finds what the agent can see, and nothing else" do
    get "/api/search", params: { q: "basalt" }, headers: bearer(@token)
    assert_response :ok
    found = response.parsed_body["results"].map { |result| [ result["kind"], result["id"] ] }
    assert_equal [ [ "card", @card.id ], [ "note", @own_draft.id ], [ "step", @step.id ] ].sort, found.sort
    assert_not_includes found, [ "card", @secret.id ], "a project the agent is not on"
    assert_not_includes found, [ "note", @draft.id ], "another member's draft"

    step = response.parsed_body["results"].find { |result| result["kind"] == "step" }
    assert_equal({ "type" => "card", "id" => @card.id, "title" => @card.title }, step["item"])
    assert_includes step["title"], "**basalt**"
  end

  test "the API narrows by project and by kind, and refuses an unknown kind" do
    get "/api/search", params: { q: "basalt", kind: "step" }, headers: bearer(@token)
    assert_equal [ @step.id ], response.parsed_body["results"].map { |result| result["id"] }

    get "/api/search", params: { q: "basalt", project_id: projects(:beta).id }, headers: bearer(@token)
    assert_empty response.parsed_body["results"], "asking for a project it is not on finds nothing"

    get "/api/search", params: { q: "basalt", kind: "project" }, headers: bearer(@token)
    assert_response :unprocessable_entity
  end

  test "the MCP search tool finds the same, and not the hidden items" do
    post "/mcp", headers: bearer(@token).merge("Accept" => "application/json, text/event-stream"), as: :json,
      params: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "search", arguments: { query: "basalt" } } }
    result = response.parsed_body["result"]
    assert_not result["isError"], result.inspect
    found = JSON.parse(result["content"].first["text"])["results"].map { |hit| [ hit["kind"], hit["id"] ] }
    assert_equal [ [ "card", @card.id ], [ "note", @own_draft.id ], [ "step", @step.id ] ].sort, found.sort
  end

  test "an agent taken off the project finds nothing in it" do
    projects(:alpha).remove_member!(@agent, by: members(:person))
    get "/api/search", params: { q: "basalt" }, headers: bearer(@token)
    assert_empty response.parsed_body["results"]
  end

  test "the API and MCP search filter by open or done and page past fifty" do
    pat = members(:person)
    done_card = columns(:alpha_todo).add_card(by: pat, title: "Basalt finished")
    done_card.move_to(columns(:alpha_done), position: 0, by: pat)

    get "/api/search", params: { q: "basalt", status: "done" }, headers: bearer(@token)
    assert_response :ok
    assert_equal [ done_card.id ], response.parsed_body["results"].map { |r| r["id"] }
    assert_equal 1, response.parsed_body["page"]
    assert_equal false, response.parsed_body["has_more"]

    get "/api/search", params: { q: "basalt", status: "open" }, headers: bearer(@token)
    assert_response :ok
    assert_not_includes response.parsed_body["results"].map { |r| r["id"] }, done_card.id

    get "/api/search", params: { q: "basalt", status: "bogus" }, headers: bearer(@token)
    assert_response :unprocessable_entity

    post "/mcp", headers: bearer(@token).merge("Accept" => "application/json, text/event-stream"), as: :json,
      params: { jsonrpc: "2.0", id: 2, method: "tools/call", params: { name: "search", arguments: { query: "basalt", status: "done" } } }
    mcp_body = JSON.parse(response.parsed_body["result"]["content"].first["text"])
    assert_equal [ done_card.id ], mcp_body["results"].map { |r| r["id"] }
    assert_equal 1, mcp_body["page"]
    assert_equal false, mcp_body["has_more"]

    55.times { |i| columns(:alpha_todo).add_card(by: pat, title: "Quartzite tile #{i}") }

    get "/api/search", params: { q: "quartzite", page: 1 }, headers: bearer(@token)
    assert_response :ok
    assert_equal Search::LIMIT, response.parsed_body["results"].size
    assert_equal 1, response.parsed_body["page"]
    assert_equal true, response.parsed_body["has_more"]

    get "/api/search", params: { q: "quartzite", page: 2 }, headers: bearer(@token)
    assert_response :ok
    assert_equal 5, response.parsed_body["results"].size
    assert_equal 2, response.parsed_body["page"]
    assert_equal false, response.parsed_body["has_more"]

    post "/mcp", headers: bearer(@token).merge("Accept" => "application/json, text/event-stream"), as: :json,
      params: { jsonrpc: "2.0", id: 3, method: "tools/call", params: { name: "search", arguments: { query: "quartzite", page: 2 } } }
    mcp_page2 = JSON.parse(response.parsed_body["result"]["content"].first["text"])
    assert_equal 5, mcp_page2["results"].size
    assert_equal 2, mcp_page2["page"]
    assert_equal false, mcp_page2["has_more"]
  end
end
