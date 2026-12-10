require "test_helper"

# A read-only token changes nothing by any route: every API route that is
# not a GET, and every MCP tool, with arguments that would work for a full
# token. A route or tool added later is walked too.
class ReadOnlyTokenTest < ActionDispatch::IntegrationTest
  setup do
    agent = members(:pats_agent)
    @token = agent_token_on(projects(:alpha), read_only: true)
    agent_token_on(projects(:alpha)) # the same agent with a full token exists too
    @records = api_records(projects(:alpha), by: members(:person))
  end

  test "every API route that is not a GET is refused with 403 and changes nothing" do
    routes = api_routes.reject { |verb, _path, _operation| verb == "GET" }
    assert_operator routes.size, :>=, 70

    assert_no_change do
      routes.each do |verb, path, operation|
        url = path.gsub(%r{/([a-z_]+)/:[a-z_]+}) { "/#{$1}/#{@records.fetch($1).id}" }
        send verb.downcase, url, headers: bearer(@token).merge("Idempotency-Key" => "walk"), params: filler_for(operation), as: :json
        assert_response :forbidden, "#{verb} #{url}"
      end
    end
  end

  test "every MCP tool that writes is hidden and refused; those that read change nothing" do
    arguments = tool_arguments
    assert_equal Cairn::Mcp::TOOLS.map(&:name_value).sort, arguments.keys.sort, "every tool has arguments here"

    assert_no_change do
      Cairn::Mcp::TOOLS.each do |tool|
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
      (connection.tables - %w[ access_tokens ]).sort.to_h do |table|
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
