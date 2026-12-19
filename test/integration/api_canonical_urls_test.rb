require "test_helper"

# Where a thing is in Cairn: always a path relative to the install, and, when
# CAIRN_URL says where the install is, its absolute address too, over the
# HTTP API and MCP alike. A project link's and a calendar event's own url
# stays where it points; their address in Cairn is web_url.
class ApiCanonicalUrlsTest < ActionDispatch::IntegrationTest
  include ActionDispatch::TestProcess::FixtureFile

  BASE = "https://cairn.example.org".freeze

  setup do
    @token = agent_token_on(projects(:alpha))
    @project = projects(:alpha)
    @card = cards(:frame_walls)
    @id = 0
  end

  test "with CAIRN_URL set, a url sits beside every path" do
    with_env("CAIRN_URL" => "#{BASE}/") do
      card = api(:get, "cards/#{@card.id}")
      assert_equal "/projects/#{@project.id}/cards/#{@card.id}", card["path"]
      assert_equal "#{BASE}#{card["path"]}", card["url"]

      todo = api(:get, "todos/#{todos(:nails).id}")
      assert_equal "#{BASE}#{todo["path"]}", todo["url"]

      link = api(:post, "projects/#{@project.id}/links", url: "https://example.com/plans", title: "Plans")
      assert_equal "https://example.com/plans", link["url"], "a link's url is where it points"
      assert_match %r{\A/projects/#{@project.id}/\S+/#{link["id"]}\z}, link["path"]
      assert_equal "#{BASE}#{link["path"]}", link["web_url"]

      event = api(:post, "projects/#{@project.id}/calendar_events", title: "Pour", starts_at: "2027-01-05T09:00", ends_at: "2027-01-05T10:00",
        url: "https://meet.example.com/pour")
      assert_equal "https://meet.example.com/pour", event["url"], "an event's url is where it points"
      assert_equal "#{BASE}#{event["path"]}", event["web_url"]

      file = api(:post, "projects/#{@project.id}/files", multipart: true, files: [ fixture_file_upload("notes.txt", "text/plain") ])
      file = file["data"]&.first || file
      assert_equal "#{BASE}#{file["download_path"]}", file["download_url"]
      assert_equal "#{BASE}#{file["path"]}", file["url"]

      api(:post, "cards/#{@card.id}/comments", body: "On it.")
      feed = api(:get, "events", after: 0)["data"]
      assert feed.any?
      feed.each { |happened| assert_equal "#{BASE}#{happened["item"]["path"]}", happened["item"]["url"] }

      read = call_tool("read_item", type: "card", id: @card.id)
      assert_equal [ card["path"], card["url"] ], read.values_at("path", "url")
      home = call_tool("read_project", project_id: @project.id)
      assert_equal "#{BASE}/projects/#{@project.id}", home["url"]
      read_link = call_tool("read_item", type: "project_link", id: link["id"])
      assert_equal [ "https://example.com/plans", link["web_url"] ], read_link.values_at("url", "web_url")
    end
  end

  test "with CAIRN_URL unset, or not an address, only paths, as before" do
    [ nil, "", "cairn.example.org", "ftp://cairn.example.org" ].each do |setting|
      with_env("CAIRN_URL" => setting) do
        card = api(:get, "cards/#{@card.id}")
        assert_equal "/projects/#{@project.id}/cards/#{@card.id}", card["path"]
        assert_not card.key?("url"), setting.inspect

        read = call_tool("read_item", type: "card", id: @card.id)
        assert_equal card["path"], read["path"]
        assert_not read.key?("url")
      end
    end

    with_env("CAIRN_URL" => nil) do
      link = api(:post, "projects/#{@project.id}/links", url: "https://example.com/plans")
      assert_equal "https://example.com/plans", link["url"]
      assert_not link.key?("web_url")
    end
  end

  test "an install under a path keeps it in its addresses" do
    with_env("CAIRN_URL" => "https://example.org/cairn") do
      assert_equal "https://example.org/cairn/projects/#{@project.id}/cards/#{@card.id}", api(:get, "cards/#{@card.id}")["url"]
    end
  end

  test "the OpenAPI document and MCP output schemas describe url beside path" do
    get "/api/openapi.json", headers: bearer(@token)
    schema = response.parsed_body.dig("components", "schemas", "Card")
    assert_equal "uri", schema.dig("properties", "url", "format")
    assert_includes schema["required"], "path"
    assert_not_includes schema["required"], "url"

    tool = rpc("tools/list")["tools"].find { |found| found["name"] == "update_card" }
    assert_equal "uri", tool.dig("outputSchema", "properties", "url", "format")
    assert_not_includes tool.dig("outputSchema", "required"), "url"
  end

  private
    def api(verb, path, multipart: false, **params)
      if multipart
        send verb, "/api/#{path}", headers: bearer(@token), params: params
      else
        send verb, "/api/#{path}", headers: bearer(@token), params: params, as: :json
      end
      assert_includes [ 200, 201 ], response.status, response.body
      response.parsed_body
    end

    def rpc(method, **params)
      post "/mcp", headers: bearer(@token).merge("Accept" => "application/json, text/event-stream"), as: :json,
        params: { jsonrpc: "2.0", id: @id += 1, method: method, params: params }
      assert_response :ok
      response.parsed_body["result"]
    end

    def call_tool(name, **arguments)
      result = rpc("tools/call", name: name, arguments: arguments)
      assert_not result["isError"], result.inspect
      JSON.parse(result["content"].first["text"])
    end
end
