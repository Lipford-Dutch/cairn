require "test_helper"

# Walks every /api route that names a record and asks for one in a project
# the agent is not on: each must be 404, so a route added later is checked
# too. (The web routes are walked by project_isolation_test.rb, the
# connector routes, which take a connector token, by connector_isolation_test.rb.)
class ApiIsolationTest < ActionDispatch::IntegrationTest
  setup do
    @headers = bearer(agent_token_on(projects(:alpha)))
    quinn = members(:other)
    beta = projects(:beta)
    card = cards(:beta_card)
    @records = {
      "projects" => beta, "boards" => boards(:beta_board), "cards" => card,
      "steps" => card.add_step(by: quinn, title: "Secret step"),
      "todo_lists" => todo_lists(:secret), "todos" => todo_lists(:secret).add_todo(by: quinn, title: "Secret todo"),
      "messages" => Message.write(project: beta, by: quinn, title: "Secret message", body: "<p>x</p>"),
      "notes" => Note.write(project: beta, by: quinn, title: "Secret note", body: "<p>x</p>"),
      "check_ins" => CheckIn.start(project: beta, by: quinn, question: "Secret check-in?")
    }
  end

  test "every API route naming a record is 404 for a project the agent is not on" do
    routes = Rails.application.routes.routes.filter_map do |route|
      path = route.path.spec.to_s.delete_suffix("(.:format)")
      [ route.verb, path ] if path.start_with?("/api/") && !path.start_with?("/api/connector/") && !path.include?("*") && path.include?(":")
    end
    assert_operator routes.size, :>=, 12

    routes.each do |verb, path|
      url = path.gsub(%r{/([a-z_]+)/:[a-z_]+}) { "/#{$1}/#{@records.fetch($1).id}" }
      send verb.downcase, url, headers: @headers, params: { title: "x", body: "x", completed: true }, as: :json
      assert_response :not_found, "#{verb} #{url}"
    end
  end
end
