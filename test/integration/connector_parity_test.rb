require "test_helper"

class ConnectorParityTest < ActionDispatch::IntegrationTest
  setup do
    @pat = members(:person)
    @agent = members(:pats_agent)
    @card = cards(:frame_walls)
    @project = projects(:alpha)
    @project.memberships.create!(member: @agent)
    @raw_token = connector_token_for(@pat)
    @token = ConnectorToken.find_by!(digest: AgentToken.digest_of(@raw_token))
    @headers = bearer(@raw_token)
  end

  test "POST /declined transitions handed-out work to failed with mapped or custom reason and records event" do
    {
      "no_mapping" => "connector has no folder mapping for this project",
      "agent_not_configured" => "connector has no command configured for this agent",
      "busy" => "connector is busy",
      "Disk is full" => "Disk is full",
      nil => "declined by connector"
    }.each do |reason, expected|
      request = WorkRequest.ask(agent: @agent, item: @card, by: @pat)
      get "/api/connector/work", params: { wait: 0 }, headers: @headers
      assert_response :ok
      claim = response.parsed_body["claim"]

      payload = { claim: claim }
      payload[:reason] = reason unless reason.nil?
      post "/api/connector/work/#{request.id}/declined", params: payload, headers: @headers, as: :json
      assert_response :ok
      assert_equal "failed", response.parsed_body["status"]
      assert_equal expected, response.parsed_body["reason"]
      assert_equal expected, request.reload.reason
      assert_not_nil request.ended_at
      assert Event.exists?(work_request_id: request.id, action: "work_failed", detail: expected)
    end
  end

  test "POST /declined returns 409 when not handed out or claim mismatches or already started" do
    request = WorkRequest.ask(agent: @agent, item: @card, by: @pat)
    post "/api/connector/work/#{request.id}/declined", params: { claim: "wrong", reason: "busy" }, headers: @headers, as: :json
    assert_response :conflict

    get "/api/connector/work", params: { wait: 0 }, headers: @headers
    claim = response.parsed_body["claim"]

    post "/api/connector/work/#{request.id}/declined", params: { claim: "wrong", reason: "busy" }, headers: @headers, as: :json
    assert_response :conflict

    post "/api/connector/work/#{request.id}/started", params: { claim: claim }, headers: @headers, as: :json
    assert_response :ok

    post "/api/connector/work/#{request.id}/declined", params: { claim: claim, reason: "busy" }, headers: @headers, as: :json
    assert_response :conflict
  end

  test "presence last_seen_at updates on every authenticated connector call and prefers X-Connector-Machine" do
    request = WorkRequest.ask(agent: @agent, item: @card, by: @pat)
    @token.update_columns(last_seen_at: 10.minutes.ago, machine_name: nil)

    get "/api/connector/work/#{request.id}", headers: @headers.merge(
      "X-Connector-Machine" => "studio-m2",
      "X-Cairn-Machine" => "old-name"
    )
    assert_response :ok
    assert @token.reload.online?
    assert_equal "studio-m2", @token.machine_name

    # Falls back to X-Cairn-Machine when X-Connector-Machine is absent
    @token.update_columns(last_seen_at: 10.minutes.ago)
    get "/api/connector/work/#{request.id}", headers: @headers.merge("X-Cairn-Machine" => "laptop-fallback")
    assert_response :ok
    assert @token.reload.online?
    assert_equal "laptop-fallback", @token.machine_name
  end

  test "exit codes 125, 126, and 127 map to plain-English failure reasons" do
    {
      125 => "failed to start the agent command (exit status 125)",
      126 => "the agent command is not executable (exit status 126)",
      127 => "the agent command was not found on the connector machine (exit status 127)"
    }.each do |code, expected|
      request = WorkRequest.ask(agent: @agent, item: @card, by: @pat)
      get "/api/connector/work", params: { wait: 0 }, headers: @headers
      claim = response.parsed_body["claim"]
      post "/api/connector/work/#{request.id}/started", params: { claim: claim }, headers: @headers, as: :json
      assert_response :ok

      post "/api/connector/work/#{request.id}/finished", params: { claim: claim, exit_status: code }, headers: @headers, as: :json
      assert_response :ok
      assert_equal "failed", response.parsed_body["status"]
      assert_equal code, response.parsed_body["exit_status"]
      assert_equal expected, response.parsed_body["reason"]
    end
  end

  test "connector endpoints reject request bodies larger than 64 KB with 413" do
    request = WorkRequest.ask(agent: @agent, item: @card, by: @pat)
    get "/api/connector/work", params: { wait: 0 }, headers: @headers
    claim = response.parsed_body["claim"]
    post "/api/connector/work/#{request.id}/started", params: { claim: claim }, headers: @headers, as: :json
    assert_response :ok

    huge_message = "a" * 70_000
    post "/api/connector/work/#{request.id}/progress",
      params: { claim: claim, message: huge_message },
      headers: @headers,
      as: :json
    assert_response :content_too_large
    assert_match(/64 KB/, response.parsed_body["error"])
  end

  test "connector rate limit is 600 per minute" do
    assert_equal 600, ConnectorAuthentication::RATE_LIMIT
  end
end
