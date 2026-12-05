require "test_helper"

# Input of the wrong shape, sent to the HTTP API: each is refused with 422 (or
# 400 for a body that is not JSON) naming the field, and nothing changes.
class AgentInputTest < ActionDispatch::IntegrationTest
  setup do
    @headers = bearer(agent_token_on(projects(:alpha)))
    @card = cards(:frame_walls)
  end

  test "wrong-type assignees, dates, steps and search filters are 422, not 500" do
    [ { assignee_ids: { a: 1 } }, { assignee_ids: [ [ 1 ] ] }, { assignee_ids: [ { a: 1 } ] }, { assignee_ids: "1" } ].each do |body|
      patch "/api/cards/#{@card.id}", headers: @headers, params: body, as: :json
      assert_refused "assignee_ids", body
    end
    patch "/api/cards/#{@card.id}", headers: @headers, params: { due_on: [ "x" ] }, as: :json
    assert_refused "due_on"
    post "/api/cards/#{@card.id}/steps", headers: @headers, params: { title: "s", due_on: { a: 1 } }, as: :json
    assert_refused "due_on"
    get "/api/search?q=x&project_id[]=1", headers: @headers
    assert_refused "project_id"
    get "/api/search?q[]=x", headers: @headers
    assert_refused "q"
    assert_equal 3, @card.steps.count
  end

  test "an unreadable due date is refused and the date kept" do
    patch "/api/cards/#{@card.id}", headers: @headers, params: { due_on: "2026-12-25" }, as: :json
    assert_equal "2026-12-25", response.parsed_body["due_on"]

    [ "not-a-date", "2026-02-30", "25/12/2026", 20261225 ].each do |date|
      patch "/api/cards/#{@card.id}", headers: @headers, params: { due_on: date }, as: :json
      assert_refused "due_on", date
      assert_equal Date.new(2026, 12, 25), @card.reload.due_on
    end
    patch "/api/todos/#{todos(:paint).id}", headers: @headers, params: { due_on: "2026-13-01" }, as: :json
    assert_refused "due_on"

    patch "/api/cards/#{@card.id}", headers: @headers, params: { due_on: nil }, as: :json
    assert_response :ok
    assert_nil @card.reload.due_on, "null clears the date"
  end

  test "only true and false tick or untick" do
    [ "maybe", "false ", 2, 1, "yes", [ true ] ].each do |value|
      patch "/api/todos/#{todos(:nails).id}", headers: @headers, params: { completed: value }, as: :json
      assert_refused "completed", value
      patch "/api/steps/#{steps(:studs).id}", headers: @headers, params: { completed: value }, as: :json
      assert_refused "completed", value
    end
    assert_not todos(:nails).reload.completed?
    assert_not steps(:studs).reload.completed?

    patch "/api/steps/#{steps(:studs).id}", headers: @headers, params: { completed: "true" }, as: :json
    assert steps(:studs).reload.completed?
  end

  test "arrays and objects are not saved as text" do
    [ [ "a", "b" ], { a: 1 }, 7 ].each do |title|
      post "/api/boards/#{boards(:alpha_board).id}/cards", headers: @headers, params: { title: title }, as: :json
      assert_refused "title", title
      patch "/api/cards/#{@card.id}", headers: @headers, params: { title: title }, as: :json
      assert_refused "title", title
    end
    post "/api/cards/#{@card.id}/comments", headers: @headers, params: { body: { x: "y" } }, as: :json
    assert_refused "body"
    post "/api/todo_lists/#{todo_lists(:punch).id}/todos", headers: @headers, params: { title: "t", notes: [ "n" ] }, as: :json
    assert_refused "notes"
    assert_equal "Frame the walls", @card.reload.title
    assert_empty @card.comments
  end

  test "ids must be whole numbers" do
    patch "/api/cards/#{@card.id}", headers: @headers, params: { column_id: "two" }, as: :json
    assert_refused "column_id"
    [ 0, "0", "000" ].each do |zero|
      patch "/api/cards/#{@card.id}", headers: @headers, params: { column_id: zero }, as: :json
      assert_refused "column_id", zero
    end
    patch "/api/cards/#{@card.id}", headers: @headers, params: { column_id: columns(:alpha_done).id, position: -1 }, as: :json
    assert_refused "position"
    assert_equal columns(:alpha_todo), @card.reload.column
  end

  test "a body that is not JSON is a 400 in the API's own shape" do
    post "/api/boards/#{boards(:alpha_board).id}/cards", headers: @headers.merge("Content-Type" => "application/json"),
      params: '{"title":'
    assert_response :bad_request
    assert_equal "The request body is not valid JSON.", response.parsed_body["error"]
  end

  test "bodies and searches over their size are refused" do
    post "/api/cards/#{@card.id}/comments", headers: @headers, params: { body: "x" * (Comment::MAX_LENGTH + 1) }, as: :json
    assert_refused "Body"
    post "/api/cards/#{@card.id}/comments", headers: @headers, params: { body: "x" * Comment::MAX_LENGTH }, as: :json
    assert_response :created
    get "/api/search", params: { q: "x" * (Search::MAX_LENGTH + 1) }, headers: @headers
    assert_refused "search"
  end

  test "the Bearer scheme in any case is accepted, and no other scheme" do
    token = @headers["Authorization"].delete_prefix("Bearer ")
    [ "bearer", "BEARER", "Bearer" ].each do |scheme|
      get "/api/projects", headers: { "Authorization" => "#{scheme} #{token}" }
      assert_response :ok, scheme
    end
    [ "Token #{token}", "Token token=#{token}", "Basic #{token}", token, "Bearer #{token} extra" ].each do |header|
      get "/api/projects", headers: { "Authorization" => header }
      assert_response :unauthorized, header
    end
  end

  test "a to-do list reads with its completed to-dos" do
    todos(:nails).complete!(by: members(:person))
    get "/api/todo_lists/#{todo_lists(:punch).id}", headers: @headers
    assert_response :ok
    assert_equal [ todos(:paint), todos(:trim) ].map(&:id), response.parsed_body["open_todos"].map { |todo| todo["id"] }
    assert_equal [ todos(:nails).id, todos(:sweep).id ], response.parsed_body["completed_todos"].map { |todo| todo["id"] }

    get "/api/todo_lists/#{todo_lists(:secret).id}", headers: @headers
    assert_response :not_found
  end

  private
    def assert_refused(field, sent = nil)
      assert_response :unprocessable_entity, "#{field}: #{sent.inspect} gave #{response.status} #{response.body}"
      assert_match(/#{field}/i, response.parsed_body["error"], sent.inspect)
    end
end
