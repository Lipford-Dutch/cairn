require "test_helper"

class MilestonesApiTest < ActionDispatch::IntegrationTest
  setup do
    @project = projects(:alpha)
    @board = boards(:alpha_board)
    @pat = members(:person)
    @agent = members(:pats_agent)
    @token = agent_token_on(@project, agent: @agent)
    @headers = bearer(@token)
  end

  test "HTTP API lists, creates, reads, updates, assigns and deletes milestones" do
    # Create milestone
    post "/api/projects/#{@project.id}/milestones",
      params: { name: "Release 1.0", due_on: "2026-12-30" }, as: :json, headers: @headers
    assert_response :created
    body = response.parsed_body
    milestone_id = body["id"]
    assert_equal "milestone", body["type"]
    assert_equal "Release 1.0", body["name"]
    assert_equal "2026-12-30", body["due_on"]
    assert_equal 0, body["total"]

    # List milestones
    get "/api/projects/#{@project.id}/milestones", headers: @headers
    assert_response :ok
    assert_includes response.parsed_body["data"].map { |m| m["id"] }, milestone_id

    # Create card in milestone
    post "/api/boards/#{@board.id}/cards",
      params: { title: "Ship it", milestone_id: milestone_id }, as: :json, headers: @headers
    assert_response :created
    card_id = response.parsed_body["id"]
    assert_equal milestone_id, response.parsed_body["milestone_id"]
    assert_equal "Release 1.0", response.parsed_body.dig("milestone", "name")

    # Assign existing card via bulk
    c2 = cards(:hang_doors)
    post "/api/boards/#{@board.id}/cards/bulk",
      params: { card_ids: [ c2.id ], change: "milestone", milestone_id: milestone_id }, as: :json, headers: @headers
    assert_response :ok
    assert_equal milestone_id, c2.reload.milestone_id

    # Move one card to Done column and assign a to-do list
    patch "/api/cards/#{card_id}",
      params: { column_id: columns(:alpha_done).id }, as: :json, headers: @headers
    assert_response :ok

    list = todo_lists(:punch)
    patch "/api/todo_lists/#{list.id}",
      params: { milestone_id: milestone_id }, as: :json, headers: @headers
    assert_response :ok
    assert_equal milestone_id, response.parsed_body["milestone_id"]

    # Read milestone detail shows progress and items
    get "/api/milestones/#{milestone_id}", headers: @headers
    assert_response :ok
    detail = response.parsed_body
    assert_equal 1, detail["cards_done"]
    assert_equal 2, detail["cards_total"]
    assert_operator detail["todos_total"], :>=, 1
    assert_includes detail["cards"].map { |c| c["id"] }, card_id
    assert_includes detail["todo_lists"].map { |l| l["id"] }, list.id

    # Update milestone name and clear date
    patch "/api/milestones/#{milestone_id}",
      params: { name: "Release 1.1", due_on: "" }, as: :json, headers: @headers
    assert_response :ok
    assert_equal "Release 1.1", response.parsed_body["name"]
    assert_nil response.parsed_body["due_on"]

    # Read project includes milestones
    get "/api/projects/#{@project.id}", headers: @headers
    assert_response :ok
    assert_includes response.parsed_body["milestones"].map { |m| m["name"] }, "Release 1.1"

    # Clear milestone on card and to-do list
    patch "/api/cards/#{card_id}", params: { milestone_id: nil }, as: :json, headers: @headers
    assert_response :ok
    assert_nil response.parsed_body["milestone_id"]

    patch "/api/todo_lists/#{list.id}", params: { milestone_id: "" }, as: :json, headers: @headers
    assert_response :ok
    assert_nil response.parsed_body["milestone_id"]

    # Delete milestone
    delete "/api/milestones/#{milestone_id}", headers: @headers
    assert_response :ok
    assert_not Milestone.exists?(milestone_id)
    assert_nil c2.reload.milestone_id
  end

  test "MCP tools create, list, read, update, assign and delete milestones" do
    call_mcp = ->(name, arguments) do
      post "/mcp", params: {
        jsonrpc: "2.0", id: 1, method: "tools/call",
        params: { name: name, arguments: arguments }
      }, as: :json, headers: @headers
      assert_response :ok
      result = response.parsed_body.fetch("result")
      assert_not result["isError"], "MCP #{name} failed: #{result.inspect}"
      result.fetch("structuredContent")
    end

    created = call_mcp.call("manage_project", {
      action: "create_milestone", project_id: @project.id, name: "MCP Target", due_on: "2026-12-29"
    })
    milestone_id = created["id"]
    assert_equal "MCP Target", created["name"]

    listed = call_mcp.call("list_items", { type: "milestones", project_id: @project.id })
    assert_includes listed["data"].map { |m| m["id"] }, milestone_id

    updated_card = call_mcp.call("update_card", { card_id: cards(:frame_walls).id, milestone_id: milestone_id })
    assert_equal milestone_id, updated_card["milestone_id"]

    updated_list = call_mcp.call("manage_todos", {
      action: "update_todo_list", todo_list_id: todo_lists(:punch).id, milestone_id: milestone_id
    })
    assert_equal milestone_id, updated_list["milestone_id"]

    detail = call_mcp.call("read_item", { type: "milestone", id: milestone_id })
    assert_equal "MCP Target", detail["name"]
    assert_equal 1, detail["cards_total"]

    renamed = call_mcp.call("manage_project", {
      action: "update_milestone", milestone_id: milestone_id, name: "MCP Target v2", due_on: nil
    })
    assert_equal "MCP Target v2", renamed["name"]
    assert_nil renamed["due_on"]

    call_mcp.call("manage_project", { action: "delete_milestone", milestone_id: milestone_id })
    assert_not Milestone.exists?(milestone_id)
  end
end
