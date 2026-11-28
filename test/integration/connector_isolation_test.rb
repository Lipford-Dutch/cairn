require "test_helper"

# Walks every /api/connector route that names a request with a connector
# token of someone who does not own its agent: each must be 404, and the
# request is left as it was. A route added later is walked too.
class ConnectorIsolationTest < ActionDispatch::IntegrationTest
  test "every connector route naming a request is 404 for another person's connector" do
    projects(:alpha).memberships.create!(member: members(:pats_agent))
    request = WorkRequest.ask(agent: members(:pats_agent), item: cards(:frame_walls), by: members(:person))
    WorkRequest.hand_out([ request.agent_id ])
    request.reload.start!(claim: request.claim)
    headers = bearer(connector_token_for(members(:teammate)))

    routes = Rails.application.routes.routes.filter_map do |route|
      path = route.path.spec.to_s.delete_suffix("(.:format)")
      [ route.verb, path ] if path.start_with?("/api/connector/") && path.include?(":")
    end
    assert_operator routes.size, :>=, 3

    routes.each do |verb, path|
      send verb.downcase, path.sub(":id", request.id.to_s), headers: headers, params: { exit_status: 0 }, as: :json
      assert_response :not_found, "#{verb} #{path}"
    end
    assert request.reload.started?
  end
end
