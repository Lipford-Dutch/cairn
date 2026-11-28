require "test_helper"

# What an agent does through the API or MCP appears in the project's activity
# as done by the agent, never by its owner or by no one.
class AgentActivityTest < ActionDispatch::IntegrationTest
  setup do
    @agent = members(:pats_agent)
    @token = agent_token_on(projects(:alpha))
  end

  test "a card created, moved and commented on through the API is the agent's in the activity" do
    post "/api/boards/#{boards(:alpha_board).id}/cards", headers: bearer(@token), params: { title: "API activity card" }, as: :json
    card = Card.find(response.parsed_body["id"])
    patch "/api/cards/#{card.id}", headers: bearer(@token), params: { column_id: columns(:alpha_doing).id }, as: :json
    post "/api/cards/#{card.id}/comments", headers: bearer(@token), params: { body: "Moving along" }, as: :json

    assert_agent_did(card)
  end

  test "a card created, moved and commented on through MCP is the agent's in the activity" do
    created = call_tool("create_card", board_id: boards(:alpha_board).id, title: "MCP activity card")
    card = Card.find(created["id"])
    call_tool("move_card", card_id: card.id, column_id: columns(:alpha_doing).id)
    call_tool("add_comment", type: "card", id: card.id, body: "Moving along")

    assert_agent_did(card)
  end

  private
    def assert_agent_did(card)
      events = Event.where(eventable: card).order(:id)
      assert_equal %w[ created moved commented ], events.map(&:action)
      assert events.all? { |event| event.actor == @agent }, events.map { |event| event.actor&.name }.inspect

      sign_in_as members(:teammate)
      get project_activity_path(projects(:alpha))
      assert_response :ok
      feed = css_select(".event").map(&:text).grep(/#{card.title}/).map(&:squish)
      assert_equal 3, feed.size, feed.inspect
      feed.each { |line| assert_match(/\ABuilder Bot \(Pat Person's agent\) /, line) }
    end

    def call_tool(name, **arguments)
      post "/mcp", headers: bearer(@token).merge("Accept" => "application/json, text/event-stream"), as: :json,
        params: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: name, arguments: arguments } }
      result = response.parsed_body["result"]
      assert_not result["isError"], result.inspect
      JSON.parse(result["content"].first["text"])
    end
end
