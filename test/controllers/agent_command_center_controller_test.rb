require "test_helper"

class AgentCommandCenterControllerTest < ActionDispatch::IntegrationTest
  setup do
    @pat = members(:person)
    @sam = members(:teammate)
    @other = members(:other)
    @agent = members(:pats_agent)
    @project = projects(:alpha)
    @board = boards(:alpha_board)
    @doing = columns(:alpha_doing)
    @card = cards(:frame_walls)
    @project.memberships.find_or_create_by!(member: @agent)
  end

  test "configuring and removing column automation on a project you can change" do
    sign_in_as @pat

    get edit_project_column_automation_path(@project, @doing)
    assert_response :ok

    patch project_column_automation_path(@project, @doing),
      params: { column_automation: { auto_assign_agent_id: @agent.id, auto_enable_vote: "1" } }
    assert_redirected_to project_board_path(@project, @board)
    automation = @doing.reload.automation
    assert_equal @agent, automation.auto_assign_agent
    assert automation.auto_enable_vote?

    delete project_column_automation_path(@project, @doing)
    assert_redirected_to project_board_path(@project, @board)
    assert_nil @doing.reload.automation
  end

  test "column automation enforces project isolation" do
    sign_in_as @other
    get edit_project_column_automation_path(@project, @doing)
    assert_response :not_found

    patch project_column_automation_path(@project, @doing),
      params: { column_automation: { auto_enable_vote: "1" } }
    assert_response :not_found
  end

  test "re-run with note posts comment and queues new work request" do
    sign_in_as @pat
    @card.revise(by: @pat, assignee_ids: [ @agent.id ])
    req = @card.work_requests.last
    req.cancel!(by: @pat)

    assert_difference -> { @card.comments.count }, 1 do
      assert_difference -> { WorkRequest.count }, 1 do
        post project_work_requests_rerun_path(@project),
          params: { item_type: "card", item_id: @card.id, agent_id: @agent.id, note: "Please check edge cases" }
      end
    end
    assert_redirected_to project_card_path(@project, @card)
    assert_match(/Please check edge cases/, @card.comments.last.body.to_plain_text)
    assert_includes @card.work_requests.last.description, "Please check edge cases"
  end

  test "re-run refuses someone who cannot start the agent or is off the project" do
    @card.revise(by: @pat, assignee_ids: [ @agent.id ])
    @card.work_requests.last.cancel!(by: @pat)

    sign_in_as @sam
    post project_work_requests_rerun_path(@project),
      params: { item_type: "card", item_id: @card.id, agent_id: @agent.id, note: "Try it" }
    assert_response :forbidden

    sign_in_as @other
    post project_work_requests_rerun_path(@project),
      params: { item_type: "card", item_id: @card.id, agent_id: @agent.id, note: "Snooping" }
    assert_response :not_found
  end

  test "the Agents page shows connector online presence and MCP setup snippet without leaking tokens" do
    token_record, plain_token = ConnectorToken.issue!(@pat, name: "Laptop", by: @pat)
    token_record.record_presence!(machine_name: "omarchy")
    agent_token = AgentToken.issue!(@agent)

    sign_in_as @pat
    get agents_path
    assert_response :ok
    assert_match(/Online · omarchy/, response.body)
    assert_match(/MCP setup snippet/, response.body)
    assert_match(%r{/mcp}, response.body)
    assert_match(/&lt;YOUR_AGENT_TOKEN&gt;/, response.body)
    assert_no_match(/#{Regexp.escape(plain_token)}/, response.body)
    assert_no_match(/#{Regexp.escape(agent_token)}/, response.body)
  end

  test "Next page shows active agent runs and supports segmented filters without leaking other projects" do
    WorkRequest.ask(agent: @agent, item: @card, by: @pat)

    sign_in_as @pat
    get overview_path
    assert_response :ok
    assert_select "#active-agent-runs"
    assert_select "#active-agent-runs a", text: @card.title

    get overview_path(filter: "active_agents")
    assert_response :ok
    assert_select ".next-row", 1

    get overview_path(filter: "on_hold")
    assert_response :ok
    assert_select ".next-row", 0

    sign_in_as @other
    get overview_path
    assert_response :ok
    assert_select "#active-agent-runs", 0
  end
end
