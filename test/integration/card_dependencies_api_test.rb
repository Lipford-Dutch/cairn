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

  test "changing what blocks a card changes its lock_version, however it is done" do
    version = -> { get("/api/cards/#{@doors.id}", headers: @headers) && response.parsed_body["lock_version"] }
    read = version.()

    patch "/api/cards/#{@doors.id}", params: { blocked_by_ids: [ @walls.id ] }, as: :json, headers: @headers
    assert_response :ok
    assert_operator version.(), :>, read
    patch "/api/cards/#{@doors.id}", params: { blocked_by_ids: [], lock_version: read }, as: :json, headers: @headers
    assert_response :precondition_failed
    assert_equal [ @walls ], @doors.reload.blockers.to_a, "a write from before the change is refused"

    read = version.()
    patch "/api/cards/#{@doors.id}", params: { blocked_by_ids: [ @walls.id ] }, as: :json, headers: @headers
    assert_equal read, version.(), "the same blockers are no change"

    @doors.remove_blocker(@walls, by: @pat)
    assert_operator version.(), :>, read
    read = version.()
    @doors.add_blocker(@footing, by: @pat)
    assert_operator version.(), :>, read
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

  test "a card a client may not see leaks nowhere: not the page, the API, the feeds or whether the card is blocked" do
    client = Member.create!(kind: "person", name: "Cleo Client", email_address: "cleo@example.com", password: "password123")
    @project.memberships.create!(member: client, role: "client")
    @doors.update!(visible_to_clients: true)
    @doors.add_blocker(@walls, by: @pat)
    @footing.add_blocker(@doors, by: @pat)
    token = bearer(personal_token(client))

    get "/api/cards/#{@doors.id}", headers: token
    card = response.parsed_body
    assert_equal [ false, [], [] ], card.values_at("blocked", "blocked_by", "blocking")
    get "/api/events", headers: token
    assert_response :ok
    assert_empty response.parsed_body["data"].map { |event| event["action"] } & %w[ blocked unblocked ]

    as_client = lambda do
      get project_card_path(@project, @doors)
      assert_response :ok
      assert_no_match(/block(ed|ing|er)/i, css_select("main").to_html)
      [ @walls, @footing ].each { |hidden| assert_no_match hidden.title, response.body }
      get activity_path
      [ @walls, @footing ].each { |hidden| assert_no_match hidden.title, response.body }
    end
    sign_in_as client
    as_client.call

    # The same for a team member looking as a client.
    sign_in_as @pat
    post project_client_view_path(@project)
    as_client.call
  end

  test "a client sees the blocked-by and blocking rows for cards shown to them" do
    client = Member.create!(kind: "person", name: "Cleo Client", email_address: "cleo@example.com", password: "password123")
    @project.memberships.create!(member: client, role: "client")
    [ @doors, @walls ].each { |card| card.update!(visible_to_clients: true) }
    @doors.add_blocker(@walls, by: @pat)
    @doors.add_blocker(@footing, by: @pat)

    sign_in_as client
    get project_card_path(@project, @doors)
    assert_select "#card-blocked-by .card-dependencies__item", count: 1, text: /Frame the walls/
    assert_select "#card-blocked-by .blocked-note"
    assert_select ".blocker-picker, #card-blocked-by button", count: 0
    assert_no_match @footing.title, response.body
    get project_card_path(@project, @walls)
    assert_select "#card-blocking .card-dependencies__item", count: 1, text: /Hang the doors/

    # Finished or not is told of the shown card alone.
    @walls.move_to(columns(:alpha_done), position: 0, by: @pat)
    get project_card_path(@project, @doors)
    assert_select "#card-blocked-by .meta", text: "Finished"
    assert_select "#card-blocked-by .blocked-note", count: 0
  end

  test "the feeds say which card blocks which" do
    @doors.add_blocker(@walls, by: @pat)
    get "/api/events", headers: @headers
    event = response.parsed_body["data"].last
    assert_equal [ "blocked", @doors.id, @walls.id ], [ event["action"], event.dig("item", "id"), event.dig("blocker", "id") ]

    sign_in_as @pat
    get project_activity_path(@project)
    assert_select ".event__text", text: "#{@pat.name} marked Hang the doors as blocked by Frame the walls"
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
