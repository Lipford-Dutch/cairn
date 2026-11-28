require "test_helper"

# A read-only token changes nothing by any route: every API route that is
# not a GET, and every MCP tool, with arguments that would work for a full
# token. A route or tool added later is walked too.
class ReadOnlyTokenTest < ActionDispatch::IntegrationTest
  setup do
    agent = members(:pats_agent)
    @token = agent_token_on(projects(:alpha), read_only: true)
    agent_token_on(projects(:alpha)) # the same agent with a full token exists too
    card = cards(:frame_walls)
    @records = { "boards" => boards(:alpha_board), "cards" => card, "steps" => steps(:layout),
      "todo_lists" => todo_lists(:punch), "todos" => todos(:nails),
      "messages" => Message.write(project: projects(:alpha), by: members(:person), title: "Kickoff", body: "<p>Hi</p>"),
      "notes" => Note.write(project: projects(:alpha), by: members(:person), title: "Spec", body: "<p>Hi</p>") }
    @body = { title: "Changed", body: "Changed", completed: !steps(:layout).completed?, column_id: columns(:alpha_done).id, position: 0 }
  end

  test "every API route that is not a GET is refused with 403 and changes nothing" do
    routes = Rails.application.routes.routes.filter_map do |route|
      path = route.path.spec.to_s.delete_suffix("(.:format)")
      [ route.verb, path ] if path.start_with?("/api/") && route.verb != "GET"
    end
    assert_operator routes.size, :>=, 10

    assert_no_change do
      routes.each do |verb, path|
        url = path.gsub(%r{/([a-z_]+)/:[a-z_]+}) { "/#{$1}/#{@records.fetch($1).id}" }
        send verb.downcase, url, headers: bearer(@token), params: @body, as: :json
        assert_response :forbidden, "#{verb} #{url}"
      end
    end
  end

  test "every MCP tool that writes is hidden and refused; those that read change nothing" do
    arguments = {
      "create_card" => { board_id: boards(:alpha_board).id, title: "Changed" },
      "move_card" => { card_id: cards(:frame_walls).id, column_id: columns(:alpha_done).id },
      "update_step" => { step_id: steps(:layout).id, completed: false },
      "complete_todo" => { todo_id: todos(:nails).id },
      "add_comment" => { type: "card", id: cards(:frame_walls).id, body: "Changed" },
      "list_projects" => {}, "my_assignments" => {},
      "read_project" => { project_id: projects(:alpha).id },
      "read_item" => { type: "card", id: cards(:frame_walls).id },
      "search" => { query: "frame" }
    }
    assert_equal Pmb::Mcp::TOOLS.map(&:name_value).sort, arguments.keys.sort, "every tool has arguments here"

    assert_no_change do
      Pmb::Mcp::TOOLS.each do |tool|
        post "/mcp", headers: bearer(@token).merge("Accept" => "application/json, text/event-stream"), as: :json,
          params: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: tool.name_value, arguments: arguments.fetch(tool.name_value) } }
        body = response.parsed_body
        refused = body["error"].present? || body.dig("result", "isError")
        assert_equal tool.writes?, refused.present?, "#{tool.name_value}: #{body.inspect[0, 200]}"
      end
    end
  end

  private
    # Every row of every table but the tokens' own (whose last use is noted).
    def snapshot
      connection = ActiveRecord::Base.connection
      (connection.tables - %w[ agent_tokens ]).sort.to_h do |table|
        [ table, connection.select_rows("SELECT * FROM #{connection.quote_table_name(table)} ORDER BY 1").hash ]
      end
    end

    def assert_no_change
      before = snapshot
      yield
      after = snapshot
      assert_equal before, after, "changed: #{before.keys.reject { |table| before[table] == after[table] }.join(", ")}"
    end
end
