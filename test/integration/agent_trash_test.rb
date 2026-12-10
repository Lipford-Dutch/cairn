require "test_helper"

# An agent does not find trashed cards, to-dos or steps, over the HTTP API or
# through Cairn::AgentApi, which MCP shares.
class AgentTrashTest < ActionDispatch::IntegrationTest
  setup do
    @headers = bearer(agent_token_on(projects(:alpha)))
    @pat = members(:person)
    @card = cards(:frame_walls)
    @todo = todos(:sweep)
    @card.trash!(by: @pat)
    @todo.trash!(by: @pat)
  end

  test "a trashed card and its steps are not found" do
    doing = columns(:alpha_doing).id
    refused do
      get "/api/cards/#{@card.id}", headers: @headers
      assert_response :not_found
      [ { title: "New" }, { column_id: doing }, { position: 0 } ].each do |changes|
        patch "/api/cards/#{@card.id}", headers: @headers, params: changes, as: :json
        assert_response :not_found
      end
      post "/api/cards/#{@card.id}/steps", headers: @headers, params: { title: "New" }, as: :json
      assert_response :not_found
      post "/api/cards/#{@card.id}/comments", headers: @headers, params: { body: "Hi" }, as: :json
      assert_response :not_found
      patch "/api/steps/#{steps(:studs).id}", headers: @headers, params: { completed: true }, as: :json
      assert_response :not_found
    end
    assert_nil @card.reload.position
    assert_equal "Frame the walls", @card.title
    assert_not steps(:studs).reload.completed?
  end

  test "a trashed to-do is not found, so it is never reopened into a place on its list" do
    refused do
      get "/api/todos/#{@todo.id}", headers: @headers
      assert_response :not_found
      [ { completed: false }, { completed: true }, { title: "New" } ].each do |changes|
        patch "/api/todos/#{@todo.id}", headers: @headers, params: changes, as: :json
        assert_response :not_found
      end
      post "/api/todos/#{@todo.id}/comments", headers: @headers, params: { body: "Hi" }, as: :json
      assert_response :not_found
    end
    assert_nil @todo.reload.position
    assert @todo.completed?
  end

  private
    def refused(&)
      assert_no_difference([ "Comment.count", "Step.count", "Event.count" ], &)
    end
end
