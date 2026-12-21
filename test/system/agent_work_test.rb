require "application_system_test_case"

# A request's state on its card updates live as a connector reports on it.
class AgentWorkTest < ApplicationSystemTestCase
  test "assign the agent, then watch the card go from queued to started to finished" do
    pat, agent, card = members(:person), members(:pats_agent), cards(:frame_walls)
    projects(:alpha).memberships.create!(member: agent)
    sign_in pat
    visit project_card_path(projects(:alpha), card)

    card.revise(by: pat, assignee_ids: [ agent.id ])
    assert_selector "#agent-work .work-status", text: "Queued, waiting for a connector", wait: 10

    request = WorkRequest.hand_out([ agent.id ])
    request.start!(claim: request.claim)
    assert_selector "#agent-work .work-status", text: "Started", wait: 10
    assert_button "Cancel"

    request.finish!(0, claim: request.claim)
    assert_selector "#agent-work .work-status", text: "Finished", wait: 10
    assert_no_button "Cancel"
  end

  # Review D24: an agent with no connector that takes its own work (next_work)
  # is shown pulling, not "Connector offline", and what it took as taken by
  # the agent. Its times read in the reader's zone, like other times.
  test "an agent that pulls its own work is shown pulling, and its work as taken by the agent" do
    pat, agent, card = members(:person), members(:pats_agent), cards(:frame_walls)
    projects(:alpha).memberships.create!(member: agent)
    card.revise(by: pat, assignee_ids: [ agent.id ])
    agent.update!(work_asked_at: 3.minutes.ago)
    sign_in pat
    visit project_card_path(projects(:alpha), card)

    assert_selector "#agent-work .work-status", text: "Queued, waiting for the agent to ask"
    assert_selector "#agent-work .connector-presence--online", text: "Pulling, asked 3m ago"
    assert_no_text "Connector offline"
    assert_no_text "waiting for a connector"
    assert_selector "#agent-work .agent-work__meta time", text: "Just now"

    AgentToken.issue!(agent)
    Cairn::AgentApi.new(agent).next_work
    visit project_card_path(projects(:alpha), card)
    assert_selector "#agent-work .work-status", text: "Queued, taken by the agent"
    assert_selector "#agent-work .connector-presence--online", text: "Pulling, asked Just now"
  end

  test "the Agents page's connector and agent hints link to the docs site" do
    sign_in members(:person)
    visit agents_path
    assert_link "Starting agent work", href: "https://lipford-dutch.github.io/cairn/STARTING-AGENT-WORK/"
    assert_link "Connect an agent", href: "https://lipford-dutch.github.io/cairn/CONNECT-AN-AGENT/"
    assert_no_text "docs/STARTING-AGENT-WORK.md"
  end
end
