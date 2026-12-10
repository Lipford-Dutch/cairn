require "test_helper"

# Agent work taken and reported on without a connector.
class WorkPullTest < ActionDispatch::IntegrationTest
  setup do
    @agent = members(:pats_agent)
    @token = agent_token_on(projects(:alpha))
    @card = cards(:frame_walls)
  end

  test "an agent takes its work, starts it and finishes it" do
    assert_nil take["work"]
    request = assign_agent(@card)
    work = take["work"]
    assert_equal [ request.id, "queued" ], work.values_at("id", "status")
    assert work["claim"].present?
    assert_nil take["work"], "handed out once"

    assert_equal "started", report(work, "started")["status"]
    report work, "progress", message: "Half way"
    assert_equal "finished", report(work, "finished", message: "Done")["status"]
    assert_equal 0, request.reload.exit_status
    report work, "finished", expect: :conflict
  end

  test "what is handed out says nothing of a program, a folder or a command" do
    assign_agent(@card)
    assert_empty take["work"].keys.map(&:to_s) & %w[ command args path folder cwd flags env ]
  end

  test "it can decline, or fail" do
    assign_agent(@card)
    assert_equal "failed", report(take["work"], "declined", message: "No time")["status"]
    assign_agent(cards(:hang_doors))
    work = take["work"]
    report work, "failed", exit_status: 0, expect: :unprocessable_entity
    report work, "finished", exit_status: 3, expect: :unprocessable_entity
    assert_equal "failed", report(work, "failed", message: "Broke")["status"]
  end

  test "only with the claim, and only its own" do
    request = assign_agent(@card)
    work = take["work"]
    report work.merge("claim" => "wrong"), "started", expect: :conflict
    assert request.reload.queued?

    other = Member.create!(kind: "agent", name: "Other Bot", owned_by: members(:person))
    @token = agent_token_on(projects(:alpha), agent: other)
    report work, "started", expect: :not_found
    assert_nil take["work"]
  end

  test "a read-only token takes nothing" do
    assign_agent(@card)
    @token = agent_token_on(projects(:alpha), read_only: true)
    post "/api/work/next", headers: bearer(@token), as: :json
    assert_response :forbidden
  end

  test "work whose asker may no longer start the agent is not handed out" do
    assign_agent(@card)
    projects(:alpha).memberships.find_by!(member: members(:person)).destroy!
    assert_nil take["work"]
  end

  test "a person's token with start_agents takes their agents' work, and nobody else's" do
    @token = personal_token(members(:person), "start_agents")
    request = assign_agent(@card)
    theirs = Member.create!(kind: "agent", name: "Sam's Bot", owned_by: members(:teammate))
    projects(:alpha).memberships.create!(member: theirs)
    assign_agent(cards(:hang_doors), agent: theirs, by: members(:teammate))

    assert_equal request.id, take["work"]["id"]
    assert_nil take["work"]
  end

  test "an MCP client does the same" do
    request = assign_agent(@card)
    work = tool("next_work").dig("structuredContent", "work")
    assert_equal request.id, work["id"]
    tool "report_work", work_request_id: work["id"], claim: work["claim"], status: "finished", message: "Done"
    assert request.reload.finished?
    assert tool("report_work", work_request_id: work["id"], claim: work["claim"], status: "finished")["isError"]
  end

  private
    def take
      post "/api/work/next", headers: bearer(@token), as: :json
      assert_response :ok
      response.parsed_body
    end

    def report(work, status, expect: :ok, **more)
      post "/api/work/#{work["id"]}/report", headers: bearer(@token), params: { claim: work["claim"], status: status, **more }, as: :json
      assert_response expect, response.body
      response.parsed_body
    end

    def tool(name, **arguments)
      post "/mcp", headers: bearer(@token).merge("Accept" => "application/json, text/event-stream"), as: :json,
        params: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: name, arguments: arguments } }
      response.parsed_body["result"]
    end
end
