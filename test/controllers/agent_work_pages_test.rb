require "test_helper"

# Agent work on the web (M9): connector tokens and who may start an agent on
# the profile; the state of a request on its item, the note when an
# assignment started nothing, and cancelling.
class AgentWorkPagesTest < ActionDispatch::IntegrationTest
  setup do
    @pat, @sam, @agent = members(:person), members(:teammate), members(:pats_agent)
    @project, @card = projects(:alpha), cards(:frame_walls)
    @project.memberships.create!(member: @agent)
  end

  test "making a connector token shows it once; revoking it stops it" do
    sign_in_as @pat
    post connector_tokens_path, params: { connector_token: { name: "Laptop" } }
    assert_response :created
    assert_equal "no-store", response.headers["Cache-Control"]
    token = css_select("#connector-token").text.strip
    record = ConnectorToken.authenticate(token)
    assert_equal @pat, record.member

    get profile_path
    assert_select "#connectors", text: /Laptop/
    assert_not_includes response.body, token

    delete connector_token_path(record)
    assert_redirected_to profile_path
    assert_nil ConnectorToken.authenticate(token)
  end

  test "no one revokes another person's connector token" do
    record, token = ConnectorToken.issue!(@sam, name: "Sam's", by: @sam)
    sign_in_as @pat
    delete connector_token_path(record)
    assert_response :not_found
    assert ConnectorToken.authenticate(token)
  end

  test "an agent's owner allows and stops someone starting it; no one else can" do
    sign_in_as @pat
    get profile_path
    assert_select "##{ActionView::RecordIdentifier.dom_id(@agent, :starters)} select option", text: "Sam Teammate"

    post agent_starters_path(@agent), params: { starter: { member_id: @sam.id } }
    assert_redirected_to profile_path(anchor: "agents")
    assert Access.new(@sam).start?(@agent)

    delete agent_starter_path(@agent, @sam)
    assert_not Access.new(@sam).start?(@agent)

    sign_in_as @sam
    post agent_starters_path(@agent), params: { starter: { member_id: @sam.id } }
    assert_response :not_found
    assert_not Access.new(@sam).start?(@agent)
  end

  test "an assignment by someone not allowed says on the item that it started nothing" do
    sign_in_as @sam
    patch project_card_path(@project, @card), params: { card: { title: @card.title, assignee_ids: [ @agent.id ] } }
    assert_redirected_to project_card_path(@project, @card)
    assert_empty WorkRequest.all
    get project_card_path(@project, @card)
    assert_select "#agent-work", text: /Assigned, not started:.*only Pat Person, or someone they allow, can start Builder Bot/m
  end

  test "a to-do shows its request too, and its requester alone sees Cancel" do
    todo = todos(:nails)
    sign_in_as @pat
    patch project_todo_path(@project, todo), params: { todo: { title: todo.title, assignee_ids: [ @agent.id ] } }
    get project_todo_path(@project, todo)
    assert_select "#agent-work .work-status", text: "Queued, waiting for a connector"
    assert_select "#agent-work button", text: "Cancel"

    sign_in_as @sam
    get project_todo_path(@project, todo)
    assert_select "#agent-work .work-status", text: "Queued, waiting for a connector"
    assert_select "#agent-work button", count: 0
    post work_request_cancellation_path(todo.work_requests.sole)
    assert_response :forbidden
    assert todo.work_requests.sole.queued?
  end

  test "a request in a project you are not on is not found" do
    request = assign_agent(@card)
    sign_in_as members(:other)
    post work_request_cancellation_path(request)
    assert_response :not_found
    assert request.reload.queued?
  end

  test "the activity feed tells the request's story" do
    request = assign_agent(@card)
    WorkRequest.hand_out([ @agent.id ])
    request.reload.start!
    request.finish!(1)
    sign_in_as @pat
    get project_activity_path(@project)
    assert_select ".event", text: /Pat Person asked Builder Bot to work on Frame the walls/
    assert_select ".event", text: /Builder Bot \(Pat Person's agent\) failed at work on Frame the walls: ended with exit status 1/
  end
end
