require "test_helper"

class McpCatchupTest < ActionDispatch::IntegrationTest
  setup do
    @pat = members(:person)
    @sam = members(:teammate)
    @alpha = projects(:alpha)
    @token = agent_token_on(@alpha)
    @headers = bearer(@token).merge("Accept" => "application/json, text/event-stream")
  end

  test "update_card, add_step, create_todo, and update_todo with assignees work over MCP" do
    card = cards(:frame_walls)

    res = call_tool("update_card", card_id: card.id, title: "Frame interior walls", assignee_ids: [ @pat.id ])
    assert_equal "Frame interior walls", res["title"]
    assert_equal [ @pat.id ], res["assignees"].map { |a| a["id"] }

    step = call_tool("add_step", card_id: card.id, title: "Measure doorways", assignee_id: @sam.id, due_on: "2030-05-01")
    assert_equal "Measure doorways", step["title"]
    assert_equal @sam.id, step.dig("assignee", "id")
    assert_equal "2030-05-01", step["due_on"]

    todo = call_tool("create_todo", todo_list_id: todo_lists(:punch).id, title: "Order trim",
      notes: "Oak finish", assignee_ids: [ @pat.id ])
    assert_equal "Order trim", todo["title"]
    assert_equal "Oak finish", todo["notes"]
    assert_equal [ @pat.id ], todo["assignees"].map { |a| a["id"] }

    updated = call_tool("update_todo", todo_id: todo["id"], title: "Order oak trim",
      assignee_ids: [ @sam.id ], completed: true)
    assert_equal "Order oak trim", updated["title"]
    assert_equal true, updated["completed"]
    assert_equal [ @sam.id ], updated["assignees"].map { |a| a["id"] }
  end

  test "MCP mutations refuse trashed cards and todos" do
    card = cards(:frame_walls)
    todo = todos(:nails)
    card.trash!(by: @pat)
    todo.trash!(by: @pat)

    assert call_tool_error?("update_card", card_id: card.id, title: "Nope")
    assert call_tool_error?("add_step", card_id: card.id, title: "Nope")
    assert call_tool_error?("update_todo", todo_id: todo.id, title: "Nope")
  end

  test "read_item reads project_link, project_file, calendar_event, and check_in_answer, and blocks trashed files/links" do
    link = ProjectLink.add(project: @alpha, by: @pat, url: "https://example.com/spec", title: "Spec Doc", description: "Main spec")
    upload = Rack::Test::UploadedFile.new(StringIO.new("hello world"), "text/plain", false, original_filename: "notes.txt")
    file = ProjectFile.upload(project: @alpha, by: @pat, files: [ upload ]).first
    event = CalendarEvent.schedule(project: @alpha, by: @pat, title: "Site Walk",
      starts_at: Time.zone.parse("2030-06-01 10:00"), ends_at: Time.zone.parse("2030-06-01 11:00"),
      location: "Lot 4")
    answer = check_ins(:weekly_alpha).answer(by: @pat, body: "<p>Finished framing</p>")

    link_res = call_tool("read_item", type: "project_link", id: link.id)
    assert_equal "project_link", link_res["type"]
    assert_equal "https://example.com/spec", link_res["url"]
    assert_equal "Spec Doc", link_res["title"]

    file_res = call_tool("read_item", type: "project_file", id: file.id)
    assert_equal "project_file", file_res["type"]
    assert_equal "notes.txt", file_res["filename"]

    event_res = call_tool("read_item", type: "calendar_event", id: event.id)
    assert_equal "calendar_event", event_res["type"]
    assert_equal "Site Walk", event_res["title"]
    assert_equal "Lot 4", event_res["location"]

    answer_res = call_tool("read_item", type: "check_in_answer", id: answer.id)
    assert_equal "check_in_answer", answer_res["type"]
    assert_equal "Finished framing", answer_res["body"]

    # Trashed file and link are not found
    file.trash!(by: @pat)
    link.trash!(by: @pat)
    assert call_tool_error?("read_item", type: "project_file", id: file.id)
    assert call_tool_error?("read_item", type: "project_link", id: link.id)
  end

  private
    def call_tool(name, **arguments)
      post "/mcp", headers: @headers, as: :json,
        params: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: name, arguments: arguments } }
      assert_response :ok
      result = response.parsed_body.fetch("result")
      assert_not result["isError"], "#{name} failed: #{result.inspect}"
      JSON.parse(result.dig("content", 0, "text"))
    end

    def call_tool_error?(name, **arguments)
      post "/mcp", headers: @headers, as: :json,
        params: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: name, arguments: arguments } }
      assert_response :ok
      body = response.parsed_body
      body["error"].present? || body.dig("result", "isError") == true
    end
end
