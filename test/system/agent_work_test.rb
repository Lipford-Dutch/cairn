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
end
