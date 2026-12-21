require "test_helper"

# Blocked by and blocking through the HTTP API, MCP and the web routes.
class CardDependenciesApiTest < ActionDispatch::IntegrationTest
  setup do
    @project = projects(:alpha)
    @pat = members(:person)
    @token = agent_token_on(@project)
    @headers = bearer(@token)
    @walls = cards(:frame_walls)
    @doors = cards(:hang_doors)
    @footing = cards(:pour_footing)
  end

  test "an agent sets blocked_by and every card answer says what blocks what" do
    patch "/api/cards/#{@doors.id}", params: { blocked_by_ids: [ @walls.id ] }, as: :json, headers: @headers
    assert_response :ok
    body = response.parsed_body
    assert body["blocked"]
    assert_equal [ [ @walls.id, "Frame the walls", false ] ], body["blocked_by"].map { |ref| ref.values_at("id", "title", "finished") }
    assert_equal [], body["blocking"]
    assert_equal "To do", body["blocked_by"].first.dig("column", "name")

    get "/api/cards/#{@walls.id}", headers: @headers
    assert_response :ok
    assert_not response.parsed_body["blocked"]
    assert_equal [ @doors.id ], response.parsed_body["blocking"].map { |ref| ref["id"] }

    patch "/api/cards/#{@walls.id}", params: { column_id: columns(:alpha_done).id }, as: :json, headers: @headers
    get "/api/cards/#{@doors.id}", headers: @headers
    assert_not response.parsed_body["blocked"], "a finished blocker no longer blocks"
    assert response.parsed_body["blocked_by"].first["finished"]

    patch "/api/cards/#{@doors.id}", params: { blocked_by_ids: [] }, as: :json, headers: @headers
    assert_response :ok
    assert_empty response.parsed_body["blocked_by"]
  end

  test "a loop, itself or another project's card is refused" do
    @doors.add_blocker(@walls, by: @pat)

    patch "/api/cards/#{@walls.id}", params: { blocked_by_ids: [ @doors.id ] }, as: :json, headers: @headers
    assert_response :unprocessable_entity
    assert_match "already waits on this one", response.body

    patch "/api/cards/#{@walls.id}", params: { blocked_by_ids: [ @walls.id ] }, as: :json, headers: @headers
    assert_response :unprocessable_entity
    assert_match "cannot block itself", response.body

    patch "/api/cards/#{@walls.id}", params: { blocked_by_ids: [ cards(:beta_card).id ] }, as: :json, headers: @headers
    assert_response :unprocessable_entity
    assert_empty @walls.reload.blockers
  end

  test "MCP update_card takes blocked_by_ids and read_item answers with it" do
    result = tool("update_card", card_id: @doors.id, blocked_by_ids: [ @walls.id, @footing.id ])
    assert_not result["isError"], result.inspect
    card = result["structuredContent"]
    assert card["blocked"]
    assert_equal [ @walls.id, @footing.id ].sort, card["blocked_by"].map { |ref| ref["id"] }.sort

    read = tool("read_item", type: "card", id: @footing.id)["structuredContent"]
    assert_equal [ @doors.id ], read["blocking"].map { |ref| ref["id"] }
  end

  test "next_work says a card is blocked and by what" do
    @doors.add_blocker(@walls, by: @pat)
    assign_agent(@doors)

    post "/api/work/next", headers: @headers, as: :json
    assert_response :ok
    work = response.parsed_body["work"]
    assert work["blocked"]
    assert_equal [ [ @walls.id, "Frame the walls", "To do" ] ], work["blocked_by"].map { |ref| ref.values_at("id", "title", "column") }

    assign_agent(@walls)
    post "/api/work/next", headers: @headers, as: :json
    assert_equal false, response.parsed_body.dig("work", "blocked")
  end

  test "transfer_card to another project says how many links it dropped" do
    projects(:beta).memberships.create!(member: @pat)
    projects(:beta).memberships.create!(member: members(:pats_agent))
    @doors.add_blocker(@walls, by: @pat)

    post "/api/cards/#{@doors.id}/transfer", params: { column_id: columns(:beta_todo).id }, as: :json, headers: @headers
    assert_response :ok
    assert_equal 1, response.parsed_body["dropped_dependencies"]
    assert_empty response.parsed_body["blocked_by"]
  end

  test "a client reading a card hears only of cards shown to clients" do
    client = Member.create!(kind: "person", name: "Cleo Client", email_address: "cleo@example.com", password: "password123")
    @project.memberships.create!(member: client, role: "client")
    @doors.update!(visible_to_clients: true)
    @doors.add_blocker(@walls, by: @pat)
    @doors.add_blocker(@footing, by: @pat)
    @footing.update!(visible_to_clients: true)

    get "/api/cards/#{@doors.id}", headers: bearer(personal_token(client))
    assert_response :ok
    assert_equal [ @footing.id ], response.parsed_body["blocked_by"].map { |ref| ref["id"] }
  end

  test "on the web: search, add and remove a blocker, and a move to another project says what it dropped" do
    sign_in_as @pat

    get project_card_blockers_path(@project, @doors, q: "frame"), headers: { "Turbo-Frame" => "card_#{@doors.id}_blocker_results" }
    assert_response :ok
    assert_match "Frame the walls", response.body
    assert_no_match "Hang the doors", response.body

    post project_card_blockers_path(@project, @doors), params: { blocker_id: @walls.id }
    assert_redirected_to project_card_path(@project, @doors)
    assert_equal [ @walls ], @doors.reload.blockers.to_a

    post project_card_blockers_path(@project, @walls), params: { blocker_id: @doors.id }
    follow_redirect!
    assert_match "already waits on this one", response.body
    assert_empty @walls.reload.blockers

    post project_card_blockers_path(@project, @doors), params: { blocker_id: cards(:beta_card).id }
    assert_response :not_found

    delete project_card_blocker_path(@project, @doors, @walls)
    assert_empty @doors.reload.blockers

    @doors.add_blocker(@walls, by: @pat)
    projects(:beta).memberships.create!(member: @pat)
    post project_card_transfer_path(@project, @doors), params: { transfer: { column_id: columns(:beta_todo).id, mode: "move" } }
    follow_redirect!
    assert_match "It is no longer blocked by or blocking cards in #{@project.name}.", response.body
  end

  test "someone who cannot change the card cannot search or add" do
    sign_in_as members(:other)
    get project_card_blockers_path(@project, @doors, q: "frame")
    assert_response :not_found
  end

  private
    def tool(name, **arguments)
      post "/mcp", headers: @headers.merge("Accept" => "application/json, text/event-stream"), as: :json,
        params: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: name, arguments: arguments } }
      response.parsed_body["result"]
    end
end
