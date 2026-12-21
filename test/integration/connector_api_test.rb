require "test_helper"

# The connector API end to end, with this test as the stand-in connector:
# Pat assigns Pat's agent a card on the web, and Pat's connector takes the
# request, reports it started and finished. Also failed, cancelled and
# timed-out requests, what exactly is sent, and who sees what.
class ConnectorApiTest < ActionDispatch::IntegrationTest
  setup do
    @pat, @sam, @agent = members(:person), members(:teammate), members(:pats_agent)
    @card = cards(:frame_walls)
    @project = projects(:alpha)
    @project.memberships.create!(member: @agent)
    @connector = bearer(connector_token_for(@pat))
  end

  test "assign, queued, handed out once, started, finished" do
    assign_on_the_web
    assert_equal "Queued, waiting for a connector", work_status_on_card

    get "/api/connector/work", params: { wait: 0 }, headers: @connector
    assert_response :ok
    id, claim = json.values_at("id", "claim")
    assert_equal [ "queued", true ], json.values_at("status", "handed_out")
    assert_match(/\A[1-9A-HJ-NP-Za-km-z]{24}\z/, claim)
    assert_equal({ "id" => @agent.id, "name" => "Builder Bot" }, json["agent"])
    assert_equal({ "kind" => "project", "id" => @project.id, "name" => "Alpha Build" }, json["scope"])
    assert_equal({ "id" => @pat.id, "name" => "Pat Person" }, json["requested_by"])
    assert_equal "Queued, taken by a connector", work_status_on_card

    get "/api/connector/work", params: { wait: 0 }, headers: @connector
    assert_response :no_content, "a request is handed to one connector only"

    post "/api/connector/work/#{id}/started", params: { claim: claim }, headers: @connector, as: :json
    assert_response :ok
    assert_equal "started", json["status"]
    assert_not json.key?("claim"), "the claim is given to the connector that took it, once"
    assert_match(/\AStarted/, work_status_on_card)

    post "/api/connector/work/#{id}/finished", params: { claim: claim, exit_status: 0 }, headers: @connector, as: :json
    assert_response :ok
    assert_equal [ "finished", 0 ], json.values_at("status", "exit_status")

    get "/api/connector/work/#{id}", headers: @connector
    assert_equal "finished", json["status"]
    assert_not json.key?("claim")
    assert_equal "Finished", work_status_on_card
    assert_equal %w[ work_requested work_started work_finished ], Event.where(work_request_id: id).order(:id).pluck(:action)
  end

  test "what is sent is the title, the description as plain text and the link, and nothing else of the item" do
    sign_in_as @pat
    patch project_card_path(@project, @card), params: { card: { title: "Frame the walls", due_on: "2030-01-02",
      description: "<p>Studs at <strong>16</strong> inches.</p><script>alert(1)</script>",
      assignee_ids: [ @sam.id, @agent.id ] } }
    @card.add_step(by: @pat, title: "Secret step text")
    @card.comment(by: @pat, body: "<p>Secret comment text</p>")

    get "/api/connector/work", headers: @connector
    url = "http://www.example.com/projects/#{@project.id}/cards/#{@card.id}"
    assert_equal %w[ id status agent scope source text requested_by requested_at handed_out started_at ended_at exit_status reason cancelled_by claim ],
      json.keys
    assert_equal({ "kind" => "card", "id" => @card.id, "title" => "Frame the walls", "url" => url }, json["source"])
    assert_equal "Frame the walls\n\nStuds at 16 inches.\n\n#{url}", json["text"]
    %w[ Secret <strong> script 2030 Sam ].each { |word| assert_not_includes response.body, word }
  end

  test "a non-zero exit status is failed and the item says so" do
    id = take_and_start
    post "/api/connector/work/#{id}/finished", params: { claim: @claim, exit_status: 2 }, headers: @connector, as: :json
    assert_equal [ "failed", 2, "ended with exit status 2" ], json.values_at("status", "exit_status", "reason")
    assert_equal "Failed: ended with exit status 2", work_status_on_card
  end

  test "a cancel on the item is seen by the connector, which cannot then report it" do
    id = take_and_start
    post work_request_cancellation_path(id)
    assert_redirected_to project_card_path(@project, @card)

    get "/api/connector/work/#{id}", headers: @connector
    assert_equal "cancelled", json["status"]
    post "/api/connector/work/#{id}/finished", params: { claim: @claim, exit_status: 0 }, headers: @connector, as: :json
    assert_response :conflict
    assert_equal "cancelled", json.dig("work", "status")
    assert_equal "Cancelled by Pat Person", work_status_on_card
  end

  test "unassigning the agent cancels; a cancelled request is never handed out" do
    assign_on_the_web
    patch project_card_path(@project, @card), params: { card: { title: "Frame the walls", assignee_ids: [ "" ] } }
    get "/api/connector/work", headers: @connector
    assert_response :no_content
  end

  test "a request taken and never started goes back once, then fails" do
    assign_on_the_web
    get "/api/connector/work", headers: @connector
    id = json["id"]
    travel WorkRequest::START_WITHIN + 1.second
    get "/api/connector/work", headers: @connector
    assert_equal id, json["id"], "handed out again after the time limit"
    travel WorkRequest::START_WITHIN + 1.second
    get "/api/connector/work", headers: @connector
    assert_response :no_content
    get "/api/connector/work/#{id}", headers: @connector
    assert_equal [ "failed", "no connector reported it started" ], json.values_at("status", "reason")
  end

  test "reports out of order are 409 with the request as it stands" do
    assign_on_the_web
    id = WorkRequest.last.id
    post "/api/connector/work/#{id}/started", params: { claim: "x" }, headers: @connector, as: :json
    assert_response :conflict, "not handed out yet"
    assert_equal "queued", json.dig("work", "status")
    post "/api/connector/work/#{id}/finished", params: { claim: "x", exit_status: 0 }, headers: @connector, as: :json
    assert_response :conflict
  end

  test "a late report from a connector that lost the hand-out is 409; the new holder's claim works" do
    assign_on_the_web
    get "/api/connector/work", headers: @connector
    id, stale = json.values_at("id", "claim")
    travel WorkRequest::START_WITHIN + 1.second
    get "/api/connector/work", headers: @connector
    fresh = json["claim"]
    assert_equal id, json["id"]

    post "/api/connector/work/#{id}/started", params: { claim: stale }, headers: @connector, as: :json
    assert_response :conflict
    assert_match(/claim does not match/, json["error"])
    post "/api/connector/work/#{id}/started", params: { claim: fresh }, headers: @connector, as: :json
    assert_response :ok
    post "/api/connector/work/#{id}/finished", params: { claim: stale, exit_status: 0 }, headers: @connector, as: :json
    assert_response :conflict
    assert_equal "started", json.dig("work", "status")
  end

  test "input is checked as the agent API checks it" do
    id = take_and_start
    { nil => "exit_status is required.", "0" => "exit_status must be a whole number.", "zero" => "exit_status must be a whole number.",
      1.5 => "exit_status must be a whole number.", true => "exit_status must be a whole number.",
      [ 0 ] => "exit_status must be a whole number.", 2**31 => "exit_status must be a whole number that fits in 32 bits." }.each do |bad, error|
      post "/api/connector/work/#{id}/finished", params: { claim: @claim, exit_status: bad }, headers: @connector, as: :json
      assert_response :unprocessable_entity, bad.inspect
      assert_equal error, json["error"]
    end
    post "/api/connector/work/#{id}/finished", params: { exit_status: 0 }, headers: @connector, as: :json
    assert_equal [ 422, "claim is required." ], [ response.status, json["error"] ]
    post "/api/connector/work/#{id}/finished", params: { claim: 5, exit_status: 0 }, headers: @connector, as: :json
    assert_equal [ 422, "claim must be text." ], [ response.status, json["error"] ]

    { "-1" => "wait must be 0 or more.", "soon" => "wait must be a whole number.", "2.5" => "wait must be a whole number." }.each do |bad, error|
      get "/api/connector/work", params: { wait: bad }, headers: @connector
      assert_equal [ 422, error ], [ response.status, json["error"] ], bad
    end
    %w[ abc 1.0 1.json ].each do |bad|
      get "/api/connector/work/#{bad}", headers: @connector
      assert_response :not_found, bad
    end
    get "/api/connector/work/#{id}.0", headers: @connector
    assert_response :not_found, "an id like 1.0 is not read as 1"
  end

  test "a wait above the cap, of any size, is taken as 25 seconds" do
    api = Cairn::Work::ConnectorApi.new(ConnectorToken.issue!(@pat, name: "Laptop", by: @pat).first, base_url: "http://cairn.test")
    slept = []
    api.define_singleton_method(:sleep) { |seconds| slept << seconds }
    api.define_singleton_method(:clock) { slept.sum }
    [ "26", 10**40, "9" * 400 ].each do |wait|
      slept.clear
      assert_nil api.next_work(wait)
      assert_equal 25, slept.sum, wait.to_s.first(10)
    end
  end

  test "a server told to stop ends a wait at its next pass" do
    api = Cairn::Work::ConnectorApi.new(ConnectorToken.issue!(@pat, name: "Desktop", by: @pat).first, base_url: "http://cairn.test")
    slept = []
    api.define_singleton_method(:sleep) { |seconds| slept << seconds && Cairn::Work::Waiting.stop! }
    api.define_singleton_method(:clock) { slept.sum }
    assert_nil api.next_work(25)
    assert_equal [ 1 ], slept, "one second, not twenty-five"
  ensure
    Cairn::Work::Waiting.instance_variable_set(:@stopping, false)
  end

  test "the connector routes are limited per token, with Retry-After" do
    other = bearer(connector_token_for(@pat, name: "Desktop"))
    ConnectorAuthentication::RATE_LIMIT.times { get "/api/connector/work", headers: @connector }
    assert_response :no_content

    get "/api/connector/work", headers: @connector
    assert_response :too_many_requests
    assert_equal "60", response.headers["Retry-After"]
    get "/api/connector/work/1", headers: @connector
    assert_response :too_many_requests, "every connector route shares the count"

    get "/api/connector/work", headers: other
    assert_response :no_content
  end

  test "the wait is a bounded poll that ends when work arrives or the time is up" do
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    get "/api/connector/work", params: { wait: 1 }, headers: @connector
    assert_response :no_content
    assert_in_delta 1.0, Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, 0.9

    # Work that arrives while it waits is handed out at the next poll.
    api = Cairn::Work::ConnectorApi.new(ConnectorToken.issue!(@pat, name: "Laptop", by: @pat).first, base_url: "http://cairn.test")
    card, pat, agent = @card, @pat, @agent
    api.define_singleton_method(:sleep) { |_seconds| WorkRequest.ask(agent: agent, item: card, by: pat) }
    assert_equal "Frame the walls", api.next_work(25)[:source][:title]
  end

  test "a connector token sees only its own person's work" do
    assign_on_the_web
    quinn = bearer(connector_token_for(members(:other)))
    id = WorkRequest.last.id
    get "/api/connector/work", headers: quinn
    assert_response :no_content
    get "/api/connector/work/#{id}", headers: quinn
    assert_response :not_found
    post "/api/connector/work/#{id}/started", params: { claim: "x" }, headers: quinn, as: :json
    assert_response :not_found
    assert_not WorkRequest.find(id).handed_out?
  end

  test "an agent token is refused here, and a connector token on the agent API and MCP" do
    agent_token = bearer(AgentToken.issue!(@agent))
    get "/api/connector/work", headers: agent_token
    assert_response :unauthorized
    get "/api/connector/work"
    assert_response :unauthorized

    get "/api/projects", headers: @connector
    assert_response :unauthorized
    post "/mcp", headers: @connector, params: { jsonrpc: "2.0", id: 1, method: "tools/list" }, as: :json
    assert_response :unauthorized
  end

  test "a revoked connector token stops working" do
    token = connector_token_for(@pat, name: "Old")
    @pat.connector_tokens.find_by!(name: "Old").revoke!(by: @pat)
    get "/api/connector/work", headers: bearer(token)
    assert_response :unauthorized
  end

  private
    def assign_on_the_web
      sign_in_as @pat
      patch project_card_path(@project, @card), params: { card: { title: @card.title, assignee_ids: [ @agent.id ] } }
      assert_redirected_to project_card_path(@project, @card)
      assert WorkRequest.where(item: @card).sole.queued?
    end

    def take_and_start
      assign_on_the_web
      get "/api/connector/work", headers: @connector
      id, @claim = json.values_at("id", "claim")
      post "/api/connector/work/#{id}/started", params: { claim: @claim }, headers: @connector, as: :json
      assert_response :ok
      id
    end

    def work_status_on_card
      get project_card_path(@project, @card)
      css_select("#agent-work .work-status").text.squish
    end

    def json
      response.parsed_body
    end
end
