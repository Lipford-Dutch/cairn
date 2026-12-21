require "test_helper"

# The Agents page (/agents): each agent's state, work and projects; changing
# one; adding one to all projects; and the old /connect address.
class AgentsPageTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  setup do
    @pat, @sam, @agent = members(:person), members(:teammate), members(:pats_agent)
    @alpha, @card = projects(:alpha), cards(:frame_walls)
    @alpha.memberships.create!(member: @agent)
    AgentToken.issue!(@agent)
  end

  test "it shows what each agent is doing, what waits for it, whether it is read-only and its projects" do
    started = WorkRequest.ask(agent: @agent, item: @card, by: @pat)
    handed = WorkRequest.hand_out([ @agent.id ])
    handed.start!(claim: handed.claim)
    queued = WorkRequest.ask(agent: @agent, item: todos(:nails), by: @pat)
    @agent.change_agent!(by: @pat, read_only: true)

    sign_in_as @pat
    get agents_path
    assert_response :ok
    assert_select "##{dom_id(@agent)}" do
      assert_select "h3", text: "Builder Bot"
      assert_select ".agent-card__facts", text: /Read-only/
      assert_select ".connector-presence--none", text: /No connector/
      assert_select "dd ##{dom_id(started, :agents)} a[href='#{started.path}']", text: started.title
      assert_select "##{dom_id(started, :agents)}", text: /Started/
      assert_select "dd ##{dom_id(queued, :agents)} a[href='#{queued.path}']", text: queued.title
      assert_select "##{dom_id(queued, :agents)}", text: /Queued, waiting for a connector/
      assert_select "dd a[href='#{project_path(@alpha)}']", text: @alpha.name
    end
  end

  test "an agent whose owner has no connector says No connector and when it was last active, not offline" do
    sign_in_as @pat
    get agents_path
    assert_select "##{dom_id(@agent)} .connector-presence--none", text: "No connector · Never used"
    assert_select "##{dom_id(@agent)} .connector-presence__dot", count: 0
    assert_select "##{dom_id(@agent)}", text: /Connector offline/, count: 0

    used = 1.hour.ago.change(usec: 0)
    @agent.agent_tokens.active.update_all(last_used_at: used)
    get agents_path
    assert_select "##{dom_id(@agent)} .connector-presence--none", text: /No connector/ do
      assert_select "span", text: /Last active/
      assert_select "time[datetime='#{used.iso8601}']"
    end
  end

  test "an agent whose owner has a connector that is not connected reads Connector offline" do
    ConnectorToken.issue!(@pat, name: "Laptop", by: @pat)
    sign_in_as @pat
    get agents_path
    assert_select "##{dom_id(@agent)} .connector-presence--offline", text: "Connector offline"
    assert_select "##{dom_id(@agent)} .connector-presence--none", count: 0
  end

  test "an agent that pulls its own work is shown pulling, not offline" do
    @agent.update!(work_asked_at: 2.minutes.ago)
    sign_in_as @pat
    get agents_path
    assert_select "##{dom_id(@agent)} .connector-presence--online", text: /Pulling, asked/
    assert_select "##{dom_id(@agent)} .connector-presence--none", count: 0
  end

  test "a person sees only their own agents; the install's owner sees everyone's, by owner" do
    sams, _token = Member.add_agent!(owner: @sam, by: @sam, name: "Sam's Bot")

    sign_in_as @pat
    get agents_path
    assert_select "##{dom_id(@agent)}"
    assert_select "##{dom_id(sams)}", count: 0

    sign_in_as members(:owner)
    get agents_path
    assert_select "h2", text: "All agents"
    assert_select "##{dom_id(@pat, :agents)}", text: "Pat Person's"
    assert_select "##{dom_id(@sam, :agents)}", text: "Sam Teammate's"
    assert_select "##{dom_id(@agent)}"
    assert_select "##{dom_id(sams)}"
    # The owner of Cairn manages anyone's agent but does not choose who starts it.
    assert_select "##{dom_id(@agent, :starters)}", count: 0
  end

  test "its owner renames it and makes it read-only in place; its token keeps working" do
    token = @agent.rotate_token!(by: @pat)
    sign_in_as @pat

    patch agent_path(@agent), params: { agent: { name: "Laptop Claude" } }
    assert_redirected_to agents_path(anchor: dom_id(@agent))
    assert_equal "Laptop Claude", @agent.reload.name
    assert_equal "Renamed to Laptop Claude.", flash[:notice]

    patch agent_path(@agent), params: { agent: { read_only: true } }
    assert AgentToken.authenticate(token).read_only?
    assert @agent.reload.read_only_token?
    get "/api/projects", headers: { "Authorization" => "Bearer #{token}" }
    assert_response :ok

    patch agent_path(@agent), params: { agent: { read_only: false } }
    assert_not AgentToken.authenticate(token).read_only?

    patch agent_path(@agent), params: { agent: { name: " " } }
    assert_redirected_to agents_path(anchor: dom_id(@agent))
    assert_equal "Laptop Claude", @agent.reload.name
  end

  test "no one else renames it or changes whether it is read-only" do
    sign_in_as @sam
    patch agent_path(@agent), params: { agent: { name: "Mine now", read_only: true } }
    assert_response :forbidden
    assert_equal "Builder Bot", @agent.reload.name
    assert_not @agent.read_only_token?
  end

  test "an agent added with All my projects is on every project you are on as a team member" do
    beta = projects(:beta)
    beta.memberships.create!(member: @pat)
    sign_in_as @pat
    get agents_path
    assert_select "#agent-form input[type=checkbox][name='agent[all_projects]']"
    # The project list is behind a closed "Choose projects" at first.
    assert_select "#agent-projects details#agent-projects-choose:not([open])" do
      assert_select "summary", text: "Choose projects"
      assert_select "input[name='agent[project_ids][]'][value='#{@alpha.id}']"
    end

    post agents_path, params: { agent: { name: "Everywhere Bot", all_projects: "1" } }
    assert_response :created
    agent = @pat.agents.find_by!(name: "Everywhere Bot")
    assert_equal [ @alpha, beta ].sort_by(&:id), agent.memberships.map(&:project).sort_by(&:id)
    assert_not projects(:archived).members.include?(agent)
  end

  test "the old Connect address goes to the Agents page, and the profile keeps only the person" do
    sign_in_as @pat
    get "/connect"
    assert_redirected_to "/agents#access-tokens"

    get profile_path
    assert_select "#agent-form, #connector-token-form, #access-token-form, #agents", count: 0
    assert_select "#name-form"
    assert_select "#password-form"
  end

  test "the dock and the command palette offer Agents" do
    sign_in_as @pat
    get projects_path
    assert_select ".dock__nav a[href='#{agents_path}']", text: "Agents"
    assert_select "#account-menu a[href='#{agents_path}']", count: 0
    assert_includes CommandPalette.new(@pat, "agen").items.map(&:title), "Agents"
  end
end
