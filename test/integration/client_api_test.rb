require "test_helper"

# A client's own token on the HTTP API: what the page keeps from them, the
# API keeps from them too.
class ClientApiTest < ActionDispatch::IntegrationTest
  setup do
    @alpha = projects(:alpha)
    @client, @pat = members(:other), members(:person)
    @alpha.memberships.create!(member: @client, role: "client")
    milestone = Milestone.start(project: @alpha, by: @pat, name: "Secret milestone")
    @card = cards(:frame_walls).tap { |card| card.update!(visible_to_clients: true, milestone: milestone, description: "INTERNAL margin") }
    @list = todo_lists(:punch).tap { |list| list.update!(visible_to_clients: true, milestone: milestone) }
    @work = assign_agent(@card)
    @todo_work = assign_agent(todos(:nails))
    @client_headers = headers_for(@client)
  end

  def headers_for(person)
    bearer(AccessToken.issue_personal!(person, name: "Mine", by: person).last)
  end

  test "a former member's activity stays visible without identifying them" do
    sam = members(:teammate)
    event = Event.record(:created, item: @card, by: sam)
    event.update!(token: AccessToken.issue_personal!(sam, name: "Private reader", by: sam).first)
    @alpha.remove_member!(sam, by: @pat)

    sign_in_as @client
    get activity_path
    assert_select "#event_#{event.id} .event__text", /Someone added the card/
    assert_select "#event_#{event.id} img, #event_#{event.id} .event__via", count: 0
    get "/api/events", headers: @client_headers
    line = response.parsed_body["data"].find { |row| row["id"] == event.id }
    assert line
    assert_nil line["actor"]
    assert_nil line["via"]

    get "/api/events", headers: headers_for(@pat)
    line = response.parsed_body["data"].find { |row| row["id"] == event.id }
    assert_equal sam.name, line.dig("actor", "name")
    assert_includes line["via"], "Private reader"
  end

  test "agent work is the team's: not on cards or to-dos, not by its id, not in the feed" do
    [ "/api/cards/#{@card.id}", "/api/todos/#{todos(:nails).id}" ].each do |path|
      get path, headers: @client_headers
      assert_response :ok
      assert_equal [], response.parsed_body["work"], path
      get path, headers: headers_for(@pat)
      assert_equal 1, response.parsed_body["work"].size, path
    end
    [ @work, @todo_work ].each do |work|
      get "/api/work/#{work.id}", headers: @client_headers
      assert_response :not_found
      assert_not_includes response.body, "INTERNAL"
    end
    get "/api/work/#{@work.id}", headers: headers_for(@pat)
    assert_response :ok

    Event.record(:work_started, item: @card, by: @work.agent, work_request: @work)
    get "/api/events", headers: @client_headers
    assert_response :ok
    assert_empty response.parsed_body["data"].select { |event| event["work_request_id"] }
    get "/api/events", headers: headers_for(@pat)
    assert response.parsed_body["data"].any? { |event| event["work_request_id"] == @work.id }
  end

  test "milestones are the team's: no name and no id wherever a card or list is read" do
    [ "/api/cards/#{@card.id}", "/api/todo_lists/#{@list.id}", "/api/projects/#{@alpha.id}",
      "/api/projects/#{@alpha.id}/cards", "/api/projects/#{@alpha.id}/todo_lists" ].each do |path|
      get path, headers: @client_headers
      assert_response :ok, path
      assert_not_includes response.body, "Secret milestone", path
      assert_no_match(/"milestone_id":\d/, response.body, path)
      get path, headers: headers_for(@pat)
      assert_match(/"milestone_id":\d/, response.body, path)
    end
  end

  test "a client is told of the columns their cards are in, and no others" do
    other = @card.board.columns.where.not(id: @card.column_id).first
    other.update!(name: "Secret column")
    @card.board.revise(by: @pat, finishing_column_id: other.id)
    [ "/api/cards/#{@card.id}", "/api/projects/#{@alpha.id}" ].each do |path|
      get path, headers: @client_headers
      assert_response :ok, path
      assert_includes response.body, @card.column.name, path
      assert_not_includes response.body, "Secret column", path
      assert_no_match(/"finishing_column_id":\d/, response.body, path)
      get path, headers: headers_for(@pat)
      assert_includes response.body, "Secret column", path
    end
  end

  test "a client's activity names no column or step that is not shown to them" do
    hidden = @card.board.columns.where.not(id: @card.column_id).first
    from = @card.column
    hidden.update!(name: "Secret column")
    gone = @card.add_step(by: @pat, title: "Secret step", assignee_id: @pat.id)
    @card.add_step(by: @pat, title: "Kept step", assignee_id: @pat.id)
    gone.destroy!
    @card.move_to(hidden, position: 0, by: @pat)
    @card.move_to(from, position: 0, by: @pat)

    get "/api/events", headers: @client_headers
    assert_includes response.body, "Kept step"
    assert_includes response.parsed_body["data"].pluck("action", "detail"), [ "moved", from.name ]
    assert_no_match(/Secret (column|step)/, response.body)
    get "/api/events", headers: headers_for(@pat)
    assert_match(/Secret column/, response.body)
    assert_match(/Secret step/, response.body)

    sign_in_as @client
    get activity_path
    assert_response :success
    assert_select "body", /Kept step/
    assert_no_match(/Secret (column|step)/, response.body)
  end

  test "a client's activity names no one who is not on the project, and looks the names up once" do
    stranger = Member.create!(name: "Never Here", email_address: "never@example.com", password: "password123")
    Event.record(:created, item: @card, by: stranger)
    Event.record(:assigned, item: @card, by: @pat, assignee: stranger)
    Event.record(:assigned, item: @card, by: @pat, assignee: @client)
    owner = members(:owner)
    @alpha.memberships.where(member: owner).delete_all
    Event.record(:completed, item: @card, by: owner)

    get "/api/events", headers: @client_headers
    assert_no_match(/Never Here/, response.body)
    assert_includes response.body, @client.name
    assert_includes response.body, owner.name
    get "/api/events", headers: headers_for(@pat)
    assert_match(/Never Here/, response.body)

    other_column = @card.board.columns.where.not(id: @card.column_id).first
    lookups = lambda do
      count = 0
      counter = ->(*, payload) { count += 1 if payload[:sql].match?(/FROM "(columns|memberships)"/) }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { Activity.new(@client).events }
      count
    end
    @card.move_to(other_column, position: 0, by: @pat)
    one = lookups.call
    3.times { @card.move_to(@card.column.board.columns.where.not(id: @card.column_id).first, position: 0, by: @pat) }
    assert_equal one, lookups.call
  end

  test "a client-only account makes no token or agent, whatever it posts, and can still revoke one" do
    clara = Member.create!(name: "Clara Client", email_address: "clara@example.com", password: "password123")
    token, = AccessToken.issue_personal!(clara, name: "Before", by: clara)
    @alpha.memberships.create!(member: clara, role: "client")
    assert Access.new(clara.reload).client_only?
    sign_in_as clara

    assert_no_difference -> { AccessToken.count } do
      post access_tokens_path, params: { access_token: { name: "x", scopes: [ "write" ] } }
      assert_response :forbidden
      post agents_path, params: { agent: { name: "x" } }
      assert_response :forbidden
      assert_no_difference -> { ConnectorToken.count } do
        post connector_tokens_path, params: { connector_token: { name: "x" } }
        assert_response :forbidden
      end
    end
    delete access_token_path(token)
    assert token.reload.revoked_at
  end
end
