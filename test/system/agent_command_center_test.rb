require "application_system_test_case"

class AgentCommandCenterSystemTest < ApplicationSystemTestCase
  setup do
    @pat = members(:person)
    @agent = members(:pats_agent)
    @project = projects(:alpha)
    @board = boards(:alpha_board)
    @doing = columns(:alpha_doing)
    @card = cards(:frame_walls)
    @project.memberships.find_or_create_by!(member: @agent)
  end

  test "live progress logs, connector presence, re-run with note, MCP snippet, and Next mission control" do
    token, = ConnectorToken.issue!(@pat, name: "Desk", by: @pat)
    token.record_presence!(machine_name: "omarchy")

    @card.revise(by: @pat, assignee_ids: [ @agent.id ])
    handed = WorkRequest.hand_out([ @agent.id ])
    handed.start!(claim: handed.claim)
    handed.log_progress!(message: "Read", claim: handed.claim, kind: "step")

    sign_in @pat

    # /next shows active agent runs and filter bar
    visit overview_path
    assert_selector "#active-agent-runs", text: @card.title
    click_link "Active agents"
    assert_selector ".next-row", text: @project.name

    # Card page shows Online · omarchy and live progress log
    visit project_card_path(@project, @card)
    assert_selector "#agent-work .connector-presence--online", text: "Online · omarchy"
    assert_selector "#agent-work .agent-work__log", text: "Read"

    logs = find("#agent-work .agent-work__logs")
    assert_in_delta 0, logs.evaluate_script("this.getBoundingClientRect().left - this.closest('.agent-work__request').getBoundingClientRect().left"), 0.5

    # Once finished, Re-run with note appears and works
    handed.finish!(0, claim: handed.claim)
    visit project_card_path(@project, @card)
    find(".agent-work__rerun-toggle").click
    fill_in "Note for #{@agent.name} (optional)", with: "Please also add tests"
    click_button "Re-run #{@agent.name}"
    assert_selector "#agent-work .work-status", text: "Queued", wait: 10
    assert_text "Please also add tests", wait: 10

    # The Agents page shows connector presence, and the MCP setup snippet under the agent's settings
    visit agents_path
    assert_selector "#connectors .connector-presence--online", text: "Online · omarchy"
    find("#settings_member_#{@agent.id} summary").click
    assert_selector "#mcp_setup_member_#{@agent.id} pre", text: "<YOUR_AGENT_TOKEN>"
  end
end
