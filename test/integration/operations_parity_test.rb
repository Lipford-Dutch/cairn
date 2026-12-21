require "test_helper"

# The catalog (Cairn::Operations) keeps up with the web: every web route that
# writes is covered by an operation or exempt with a reason, and what is made
# from the catalog agrees with it.
class OperationsParityTest < ActionDispatch::IntegrationTest
  Operations = Cairn::Operations

  test "every web route that writes has an operation or a documented exemption" do
    covered = Operations.all.flat_map(&:covers)
    missing = web_writes - covered - Operations::Exemptions::ALL.keys
    assert_empty missing, "add an operation that covers these, or say in Operations::Exemptions why not"
  end

  test "nothing is covered or exempt that is no longer a route, or both" do
    covered = Operations.all.flat_map(&:covers)
    assert_empty (covered | Operations::Exemptions::ALL.keys) - web_writes
    assert_empty covered & Operations::Exemptions::ALL.keys
    assert Operations::Exemptions::ALL.values.all?(&:present?)
  end

  test "no operation votes, makes a token or an agent, or shows anything to clients" do
    people_only = %w[ votes#create votes#update ballots#create ballots#update agents#create access_tokens#create client_visibilities#update share_links#create ]
    assert_empty people_only & Operations.all.flat_map(&:covers)
    assert_empty Operations.all.map(&:name).grep(/vote|ballot|token/)
  end

  test "every operation is declared whole" do
    assert_equal Operations.all.map(&:name).uniq, Operations.all.map(&:name)
    Operations.all.each do |operation|
      assert_includes %w[ read write manage start_agents ], operation.scope, operation.name
      assert operation.routes.any? || operation.tool, "#{operation.name} can be called somehow"
      operation.params.each { |name, schema| assert schema[:description].present?, "#{operation.name} says what #{name} is" }
      operation.routes.each do |route|
        in_path = route.path.scan(/:([a-z_]+)/).flatten.map(&:to_sym)
        assert_empty in_path - operation.params.keys, "#{operation.name} #{route.path}"
        assert_equal operation.reads?, route.verb == "GET", "#{operation.name} reads by GET alone"
      end
    end
  end

  test "the OpenAPI document describes every route the API has" do
    get "/api/openapi.json", headers: bearer(agent_token_on(projects(:alpha)))
    assert_response :ok
    document = response.parsed_body
    assert_equal "3.1.0", document["openapi"]

    described = document["paths"].flat_map { |path, verbs| verbs.keys.map { |verb| [ verb.upcase, "/api#{path}" ] } }
    routed = api_routes.reject { |_verb, path, _operation| path.end_with?("SKILL.md", "openapi.json") }
      .map { |verb, path, _operation| [ verb, path.gsub(/:([a-z_]+)/, '{\1}') ] }
    assert_equal routed.sort, described.sort
    ids = document["paths"].values.flat_map(&:values).map { |operation| operation["operationId"] }
    assert_equal ids.uniq, ids
    refs = response.body.scan(%r{#/components/schemas/([A-Za-z]+)}).flatten.uniq
    assert_empty refs - document.dig("components", "schemas").keys
  end

  test "every tool's result fits the output schema it declares" do
    agent_token_on(projects(:alpha))
    api = Cairn::AgentApi.new(members(:pats_agent), base_url: "http://test")
    members(:pats_agent).update!(create_project: true)
    # These refuse an agent whatever it sends: it holds no claim, may not start
    # agents and cancels nothing (AgentWorkVisibilityTest runs them).
    tools = Cairn::Mcp::TOOLS.reject { |tool| tool.name_value.in?(%w[ report_work start_work cancel_work ]) }
    tools.each do |tool|
      response = tool.call(server_context: { agent_api: api }, **tool_arguments.fetch(tool.name_value).deep_dup)
      assert_not response.error?, "#{tool.name_value}: #{response.content}"
      assert_nothing_raised { tool.output_schema.validate_result(response.structured_content) }
    end
  end

  test "each item read fits its schema" do
    agent = members(:pats_agent)
    agent_token_on(projects(:alpha))
    records = api_records(projects(:alpha), by: members(:person))
    api = Cairn::AgentApi.new(agent, base_url: "http://test")
    { "boards" => "board", "cards" => "card", "todos" => "todo", "todo_lists" => "todo_list", "messages" => "message", "notes" => "note" }.each do |key, type|
      result = api.read_item(type, records.fetch(key).id)
      schema = Operations::Schemas::ALL.fetch(type.in?(%w[ message note ]) ? :writing : type.to_sym)
      assert_nothing_raised { MCP::Tool::OutputSchema.new(schema).validate_result(result.as_json) }
    end
  end

  private
    def web_writes
      Rails.application.routes.routes.filter_map do |route|
        controller = route.defaults[:controller]
        next if route.verb.in?([ "", "GET", "HEAD" ]) || controller.nil?
        next if controller == "mcp" || controller.start_with?("api/", "rails/", "active_storage/", "action_mailbox/", "turbo/")

        "#{controller}##{route.defaults[:action]}"
      end.uniq
    end
end
