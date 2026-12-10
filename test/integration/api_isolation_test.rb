require "test_helper"

# Walks every /api route that names a record and asks for one in a project
# the agent is not on: each must be 404, so a route added later is checked
# too. (The web routes are walked by project_isolation_test.rb, the
# connector routes, which take a connector token, by connector_isolation_test.rb.)
class ApiIsolationTest < ActionDispatch::IntegrationTest
  setup do
    @headers = bearer(agent_token_on(projects(:alpha)))
    @records = api_records(projects(:beta), by: members(:other))
  end

  test "every API route naming a record is 404 for a project the agent is not on" do
    routes = api_routes.select { |_verb, path, _operation| path.include?(":") }
    assert_operator routes.size, :>=, 90

    routes.each do |verb, path, operation|
      url = path.gsub(%r{/([a-z_]+)/:[a-z_]+}) { "/#{$1}/#{@records.fetch($1).id}" }
      send verb.downcase, url, headers: @headers, params: (filler_for(operation) unless verb == "GET"), as: :json
      assert_response :not_found, "#{verb} #{url}"
    end
  end
end
