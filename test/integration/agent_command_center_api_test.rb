require "test_helper"

class AgentCommandCenterApiTest < ActionDispatch::IntegrationTest
  setup do
    @pat = members(:person)
    @other = members(:other)
    @agent = members(:pats_agent)
    @project = projects(:alpha)
    @card = cards(:frame_walls)
    @project.memberships.find_or_create_by!(member: @agent)
    @token_record, @plain_token = ConnectorToken.issue!(@pat, name: "Omarchy", by: @pat)
    @connector = bearer(@plain_token)
    @other_connector = bearer(connector_token_for(@other))
  end

  test "GET /api/connector/work records presence and machine_name from header or param" do
    get "/api/connector/work", params: { wait: 0 }, headers: @connector.merge("X-Cairn-Machine" => "omarchy")
    assert_response :no_content
    @token_record.reload
    assert @token_record.online?
    assert_equal "omarchy", @token_record.machine_name

    get "/api/connector/work", params: { wait: 0, machine: "studio-mac" }, headers: @connector
    assert_response :no_content
    assert_equal "studio-mac", @token_record.reload.machine_name
  end

  test "POST /api/connector/work/:id/progress records logs, checks claim/state/owner/access, and keeps Shapes intact" do
    WorkRequest.ask(agent: @agent, item: @card, by: @pat)

    get "/api/connector/work", params: { wait: 0 }, headers: @connector
    assert_response :ok
    assert_equal %w[ id status agent scope source text requested_by requested_at handed_out started_at ended_at exit_status reason cancelled_by claim ],
      response.parsed_body.keys
    id, claim = response.parsed_body.values_at("id", "claim")

    # Queued (not started) -> 409
    post "/api/connector/work/#{id}/progress", params: { claim: claim, message: "Too early" }, headers: @connector, as: :json
    assert_response :conflict

    post "/api/connector/work/#{id}/started", params: { claim: claim }, headers: @connector, as: :json
    assert_response :ok

    # Wrong claim -> 409
    post "/api/connector/work/#{id}/progress", params: { claim: "wrong", message: "Bad claim" }, headers: @connector, as: :json
    assert_response :conflict

    # Another owner -> 404
    post "/api/connector/work/#{id}/progress", params: { claim: claim, message: "Snooping" }, headers: @other_connector, as: :json
    assert_response :not_found

    # Invalid kind / blank message -> 422
    post "/api/connector/work/#{id}/progress", params: { claim: claim, message: "   " }, headers: @connector, as: :json
    assert_response :unprocessable_entity
    post "/api/connector/work/#{id}/progress", params: { claim: claim, message: "Hi", kind: "unknown" }, headers: @connector, as: :json
    assert_response :unprocessable_entity

    # Valid progress -> 201
    post "/api/connector/work/#{id}/progress", params: { claim: claim, kind: "tool", message: "Running test suite" },
      headers: @connector, as: :json
    assert_response :created
    assert_equal "tool", response.parsed_body["kind"]
    assert_equal "Running test suite", response.parsed_body["message"]

    # Rechecks access: if agent is taken off project, request cancels and progress returns 409
    @project.memberships.find_by!(member: @agent).destroy!
    post "/api/connector/work/#{id}/progress", params: { claim: claim, message: "After removal" }, headers: @connector, as: :json
    assert_response :conflict
    assert_equal "cancelled", WorkRequest.find(id).status
  end
end
