require "test_helper"

# What the HTTP API refuses: no token, a bad or revoked one, a read-only token
# writing, a project the agent is not on, an archived project, and too many
# requests.
class AgentApiRefusalsTest < ActionDispatch::IntegrationTest
  setup do
    @agent = members(:pats_agent)
    @token = agent_token_on(projects(:alpha))
    @card = cards(:frame_walls)
  end

  test "a missing or unknown token is refused with 401" do
    get "/api/projects"
    assert_response :unauthorized
    assert_match(/Bearer/, response.headers["WWW-Authenticate"])

    get "/api/projects", headers: bearer("cairn_not-a-real-token")
    assert_response :unauthorized
    # docs/DEPLOY.md tells this answer from Cloudflare's own 403 by its body.
    assert_equal({ "error" => "A working agent token is needed: Authorization: Bearer <token>." }, response.parsed_body)

    get "/api/projects", headers: { "Authorization" => "Basic #{Base64.strict_encode64("pat@example.com:password123")}" }
    assert_response :unauthorized
  end

  test "a revoked token, or a revoked agent's, is refused with 401" do
    @agent.revoke!(by: members(:person))
    get "/api/projects", headers: bearer(@token)
    assert_response :unauthorized

    patch "/api/steps/#{steps(:layout).id}", headers: bearer(@token), params: { completed: false }, as: :json
    assert_response :unauthorized
    assert steps(:layout).reload.completed?
  end

  test "a read-only token reads but every write is refused with 403" do
    token = AgentToken.issue!(@agent, read_only: true)

    get "/api/cards/#{@card.id}", headers: bearer(token)
    assert_response :ok

    writes = [
      [ :post, "/api/boards/#{boards(:alpha_board).id}/cards", { title: "Nope" } ],
      [ :patch, "/api/cards/#{@card.id}", { column_id: columns(:alpha_done).id } ],
      [ :patch, "/api/cards/#{@card.id}", { title: "Renamed" } ],
      [ :post, "/api/cards/#{@card.id}/steps", { title: "Nope" } ],
      [ :patch, "/api/steps/#{steps(:layout).id}", { completed: false } ],
      [ :post, "/api/todo_lists/#{todo_lists(:punch).id}/todos", { title: "Nope" } ],
      [ :patch, "/api/todos/#{todos(:nails).id}", { completed: true } ],
      [ :post, "/api/cards/#{@card.id}/comments", { body: "Nope" } ]
    ]
    writes.each do |verb, path, body|
      send verb, path, headers: bearer(token), params: body, as: :json
      assert_response :forbidden, "#{verb} #{path}"
    end

    @card.reload
    assert_equal "Frame the walls", @card.title
    assert_equal columns(:alpha_todo), @card.column
    assert_empty @card.comments
    assert steps(:layout).reload.completed?
    assert_not todos(:nails).reload.completed?
  end

  test "a project the agent is not on, and everything in it, is not found" do
    headers = bearer(@token)
    [ "/api/projects/#{projects(:beta).id}", "/api/cards/#{cards(:beta_card).id}" ].each do |path|
      get path, headers: headers
      assert_response :not_found, path
    end

    secret_todo = todo_lists(:secret).add_todo(by: members(:other), title: "Secret todo")
    get "/api/todos/#{secret_todo.id}", headers: headers
    assert_response :not_found
    patch "/api/todos/#{secret_todo.id}", headers: headers, params: { completed: true }, as: :json
    assert_response :not_found
    post "/api/boards/#{boards(:beta_board).id}/cards", headers: headers, params: { title: "In" }, as: :json
    assert_response :not_found
    post "/api/cards/#{cards(:beta_card).id}/comments", headers: headers, params: { body: "In" }, as: :json
    assert_response :not_found
    post "/api/todo_lists/#{todo_lists(:secret).id}/todos", headers: headers, params: { title: "In" }, as: :json
    assert_response :not_found
    assert_not secret_todo.reload.completed?
    assert_empty cards(:beta_card).comments
  end

  test "an agent taken off a project loses it at once" do
    projects(:alpha).remove_member!(@agent, by: members(:person))
    get "/api/cards/#{@card.id}", headers: bearer(@token)
    assert_response :not_found
  end

  test "a person taken off a project loses it through their agent too" do
    projects(:alpha).remove_member!(members(:person), by: members(:teammate))
    get "/api/cards/#{@card.id}", headers: bearer(@token)
    assert_response :not_found
    post "/api/cards/#{@card.id}/comments", headers: bearer(@token), params: { body: "Still here" }, as: :json
    assert_response :not_found
    get "/api/projects", headers: bearer(@token)
    assert_empty response.parsed_body.select { |project| project["id"] == projects(:alpha).id }
  end

  test "an archived project is read-only" do
    token = agent_token_on(projects(:archived))
    get "/api/cards/#{cards(:archived_card).id}", headers: bearer(token)
    assert_response :ok
    post "/api/cards/#{cards(:archived_card).id}/comments", headers: bearer(token), params: { body: "Late" }, as: :json
    assert_response :forbidden
  end

  test "requests are limited per token" do
    other = AgentToken.issue!(@agent)
    AgentAuthentication::RATE_LIMIT.times { get "/api/projects", headers: bearer(@token) }
    assert_response :ok

    get "/api/projects", headers: bearer(@token)
    assert_response :too_many_requests
    post "/mcp", headers: bearer(@token), params: { jsonrpc: "2.0", id: 1, method: "ping" }, as: :json
    assert_response :too_many_requests, "the MCP endpoint shares the count"

    get "/api/projects", headers: bearer(other)
    assert_response :ok
  end
end
