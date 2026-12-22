require "test_helper"

# What every call to the API has in common: doing a thing once, refusing to
# overwrite, pages, Markdown and problem documents.
class ApiConventionsTest < ActionDispatch::IntegrationTest
  setup do
    @token = agent_token_on(projects(:alpha))
    @card = cards(:frame_walls)
  end

  test "a request with an Idempotency-Key is done once and answered the same" do
    assert_difference -> { Card.count }, 1 do
      add_card({ title: "Once", description: "x" }, key: "a")
      assert_response :created
      @first = response.body
      post "/api/boards/#{boards(:alpha_board).id}/cards", headers: headers_with("Idempotency-Key" => "a").merge("Content-Type" => "application/json"),
        params: '{"description":"x",  "title":"Once"}'
    end
    assert_response :created
    assert_equal @first, response.body
    assert_equal "true", response.headers["Idempotency-Replayed"]
  end

  test "an Idempotency-Key that is not plain ASCII, and an id no column holds, are refused" do
    assert_no_difference [ -> { Card.count }, -> { Todo.count } ] do
      add_card({ title: "Once" }, key: "\xC3\xA91".b)
      assert_response :bad_request
      post "/api/todo_lists/#{todo_lists(:punch).id}/todos", headers: headers_with, params: { title: "x", todo_group_id: 2**63 }, as: :json
      assert_response :unprocessable_entity
    end
  end

  test "the same key for something else is refused, and is another token's own" do
    add_card({ title: "Once" }, key: "a")
    assert_no_difference -> { Card.count } do
      add_card({ title: "Twice" }, key: "a")
    end
    assert_response :unprocessable_entity
    assert_match(/different request/, response.parsed_body["error"])

    @token = AgentToken.issue!(members(:pats_agent))
    add_card({ title: "Twice" }, key: "a")
    assert_response :created
  end

  test "a refusal or a failure keeps no key; a running one is a conflict; an old one is forgotten" do
    add_card({ title: "" }, key: "a")
    assert_response :unprocessable_entity
    add_card({ title: "Now" }, key: "a")
    assert_response :created

    IdempotencyKey.last.update!(status: nil)
    add_card({ title: "Now" }, key: "a")
    assert_response :conflict
    IdempotencyKey.last.update!(created_at: 11.minutes.ago)
    add_card({ title: "Now" }, key: "a")
    assert_response :created

    IdempotencyKey.last.update!(created_at: 2.days.ago)
    add_card({ title: "Other" }, key: "a")
    assert_response :created
    add_card({ title: "Long" }, key: "k" * 256)
    assert_response :bad_request
  end

  test "a change made on an old version is refused, over both" do
    get "/api/cards/#{@card.id}", headers: headers_with
    version, etag = response.parsed_body["lock_version"], response.headers["ETag"]

    patch "/api/cards/#{@card.id}", headers: headers_with("If-Match" => etag), params: { title: "First" }, as: :json
    assert_response :ok
    patch "/api/cards/#{@card.id}", headers: headers_with("If-Match" => etag), params: { title: "Second" }, as: :json
    assert_response :precondition_failed
    assert_equal "First", @card.reload.title
    assert_operator response.parsed_body["lock_version"], :>, version

    patch "/api/cards/#{@card.id}", headers: headers_with, params: { title: "Second", lock_version: version }, as: :json
    assert_response :precondition_failed
    patch "/api/cards/#{@card.id}", headers: headers_with, params: { title: "Second", lock_version: response.parsed_body["lock_version"] }, as: :json
    assert_response :ok
    patch "/api/cards/#{@card.id}", headers: headers_with("If-Match" => "*"), params: { title: "Third" }, as: :json
    assert_response :ok

    post "/mcp", headers: headers_with("Accept" => "application/json, text/event-stream"), as: :json,
      params: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "update_card", arguments: { card_id: @card.id, title: "Fourth", lock_version: version } } }
    result = response.parsed_body["result"]
    assert result["isError"]
    assert_match(/changed since you read it.*lock_version is now \d+/m, result["content"].first["text"])
  end

  test "a change to who it is given to is a change too" do
    get "/api/cards/#{@card.id}", headers: headers_with
    etag = response.headers["ETag"]
    @card.revise(by: members(:person), assignee_ids: [ members(:teammate).id ])
    patch "/api/cards/#{@card.id}", headers: headers_with("If-Match" => etag), params: { title: "x" }, as: :json
    assert_response :precondition_failed
  end

  test "an If-Match that cannot match is refused, not ignored" do
    patch "/api/cards/#{@card.id}", headers: headers_with("If-Match" => %("abc")), params: { title: "x" }, as: :json
    assert_response :precondition_failed
    post "/api/cards/#{@card.id}/archive", headers: headers_with("If-Match" => %("1")), as: :json
    assert_response :precondition_failed
    assert_not @card.reload.archived?
  end

  test "a cached read is out of date once there is a comment" do
    get "/api/cards/#{@card.id}", headers: headers_with
    etag = response.headers["ETag"]
    get "/api/cards/#{@card.id}", headers: headers_with("If-None-Match" => etag)
    assert_response :not_modified
    @card.comment(by: members(:person), body: "<p>New</p>")
    get "/api/cards/#{@card.id}", headers: headers_with("If-None-Match" => etag)
    assert_response :ok
  end

  test "a list comes in pages" do
    5.times { |n| columns(:alpha_todo).add_card(by: members(:person), title: "Card #{n}") }
    expected = Card.in_project(projects(:alpha)).order(:id).ids
    found, cursor = [], nil
    loop do
      get "/api/projects/#{projects(:alpha).id}/cards", headers: headers_with, params: { limit: 2, cursor: cursor }.compact
      found += response.parsed_body["data"].map { |card| card["id"] }
      cursor = response.parsed_body["next_cursor"] or break
    end
    assert_equal expected, found

    get "/api/projects", headers: headers_with
    assert_equal [ "projects" ], response.parsed_body.keys
    get "/api/projects?limit=1", headers: headers_with
    assert_equal [ projects(:alpha).id ], response.parsed_body["data"].map { |project| project["id"] }
    get "/api/projects?cursor=nonsense", headers: headers_with
    assert_response :unprocessable_entity
  end

  test "an item reads as Markdown" do
    @card.revise(by: members(:person), description: "<p>Use <strong>studs</strong></p>")
    @card.comment(by: members(:person), body: "<p>On it</p>")
    get "/api/cards/#{@card.id}?format=markdown", headers: headers_with
    assert_equal "text/markdown", response.media_type
    assert_match(/\A# Frame the walls/, response.body)
    assert_match(/Use \*\*studs\*\*/, response.body)
    assert_match(/## Comments.*On it/m, response.body)
    get "/api/boards/#{boards(:alpha_board).id}?format=markdown", headers: headers_with
    assert_response :unprocessable_entity
    get "/api/cards/#{cards(:beta_card).id}?format=markdown", headers: headers_with
    assert_response :not_found
  end

  test "errors are problem documents for who asks for them, with error as ever" do
    get "/api/cards/0", headers: headers_with
    assert_equal({ "error" => "Id must be a whole-number id" }, response.parsed_body)
    get "/api/cards/#{cards(:beta_card).id}", headers: headers_with("Accept" => "application/problem+json")
    assert_equal "application/problem+json", response.media_type
    problem = JSON.parse(response.body)
    assert_equal [ 404, "Not Found", "Not found.", "Not found." ], problem.values_at("status", "title", "detail", "error")
    get "/api/projects", headers: { "Accept" => "application/problem+json" }
    assert_equal 401, JSON.parse(response.body)["status"]
  end

  private
    def headers_with(more = {})
      bearer(@token).merge(more)
    end

    def add_card(params, key:)
      post "/api/boards/#{boards(:alpha_board).id}/cards", headers: headers_with("Idempotency-Key" => key), params: params, as: :json
    end
end
