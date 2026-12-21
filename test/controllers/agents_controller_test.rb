require "test_helper"

# People adding and revoking their own agents on their profile, the owner
# revoking anyone's, and adding an agent to a project.
class AgentsControllerTest < ActionDispatch::IntegrationTest
  setup { @pat = members(:person) }

  test "the Agents page lists your agents and a form to add one" do
    sign_in_as @pat
    get agents_path
    assert_response :ok
    assert_select "#agents", text: /Builder Bot/
    assert_select "#agent-form input[name='agent[name]']"
  end

  test "adding an agent shows its token once" do
    sign_in_as @pat
    assert_difference -> { @pat.agents.count } do
      post agents_path, params: { agent: { name: "Laptop Claude", read_only: "1" } }
    end
    assert_response :created
    token = css_select("#agent-token").text.strip
    agent = @pat.agents.find_by!(name: "Laptop Claude")
    assert_equal agent, AgentToken.authenticate(token).agent
    assert AgentToken.authenticate(token).read_only?

    get agents_path
    assert_not_includes response.body, token
  end

  test "an agent with no name is refused" do
    sign_in_as @pat
    assert_no_difference -> { Member.count } do
      post agents_path, params: { agent: { name: "" } }
    end
    assert_redirected_to agents_path
  end

  test "its owner revokes it" do
    sign_in_as @pat
    delete agent_path(members(:pats_agent))
    assert_response :see_other
    assert_not members(:pats_agent).reload.active?
  end

  test "the install's owner revokes anyone's agent from the members page" do
    sign_in_as members(:owner)
    get members_path
    assert_select "##{ActionView::RecordIdentifier.dom_id(members(:pats_agent))}", text: /Builder Bot · Pat Person/
    delete agent_path(members(:pats_agent))
    assert_not members(:pats_agent).reload.active?
  end

  test "someone else cannot revoke it, and a person is not an agent" do
    sign_in_as members(:teammate)
    delete agent_path(members(:pats_agent))
    assert_response :forbidden
    assert members(:pats_agent).reload.active?

    delete agent_path(members(:person))
    assert_response :not_found
  end

  test "its owner adds it to a project; others are not offered it and cannot add it" do
    alpha = projects(:alpha)
    sign_in_as members(:teammate)
    get project_people_path(alpha)
    assert_select "#project-members select option", text: /Builder Bot/, count: 0
    post project_memberships_path(alpha), params: { membership: { member_id: members(:pats_agent).id } }
    assert_response :not_found
    assert_not alpha.memberships.exists?(member: members(:pats_agent))

    sign_in_as @pat
    get project_people_path(alpha)
    assert_select "#project-members select option", text: "Builder Bot · Pat Person"
    post project_memberships_path(alpha), params: { membership: { member_id: members(:pats_agent).id } }
    assert_includes alpha.members.reload, members(:pats_agent)
    get project_people_path(alpha)
    assert_select "#project-members", text: /Builder Bot · Pat Person/
  end

  test "an agent's comment shows whose agent it is" do
    projects(:alpha).memberships.create!(member: members(:pats_agent))
    cards(:frame_walls).comment(by: members(:pats_agent), body: "<p>Framing done</p>")

    sign_in_as members(:teammate)
    get project_card_path(projects(:alpha), cards(:frame_walls))
    assert_select ".comment", text: /Builder Bot · Pat Person/
  end
end
