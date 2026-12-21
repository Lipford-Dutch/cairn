require "application_system_test_case"

# The Agents page in a browser: reached from the account menu, it shows an
# agent's work, its settings change it, and adding one to all projects works.
class AgentsPageSystemTest < ApplicationSystemTestCase
  include ActionView::RecordIdentifier

  setup do
    @pat, @agent, @alpha = members(:person), members(:pats_agent), projects(:alpha)
    @alpha.memberships.create!(member: @agent)
    @token = AgentToken.issue!(@agent)
  end

  test "the account menu opens it, and it shows what the agent is doing" do
    WorkRequest.ask(agent: @agent, item: cards(:frame_walls), by: @pat)
    sign_in @pat
    find("summary[aria-label='Account']").click
    within("#account-menu") { click_link "Agents" }

    assert_selector "h1", text: "Agents"
    within("##{dom_id(@agent)}") do
      assert_text "Can read and change"
      assert_text "No connector"
      assert_no_text "Connector offline"
      assert_link cards(:frame_walls).title
      assert_text "Queued, waiting for a connector"
      assert_link @alpha.name
      click_link cards(:frame_walls).title
    end
    assert_current_path project_card_path(@alpha, cards(:frame_walls))
  end

  test "its settings rename it, make it read-only and let others start it" do
    sign_in @pat
    visit agents_path
    within("##{dom_id(@agent)}") do
      find("summary", text: "Settings").click
      fill_in "Name", with: "Laptop Claude"
      click_button "Rename"
    end
    assert_text "Renamed to Laptop Claude."
    assert_selector "##{dom_id(@agent)} h3", text: "Laptop Claude"

    within("##{dom_id(@agent)}") do
      find("summary", text: "Settings").click
      click_button "Make it read-only"
    end
    assert_text "Laptop Claude is read-only."
    assert_selector "##{dom_id(@agent)} .agent-card__facts", text: "Read-only"
    assert AgentToken.authenticate(@token).read_only?

    within("##{dom_id(@agent)}") do
      find("summary", text: "Settings").click
      select "Sam Teammate", from: "Also allow"
      click_button "Allow"
    end
    assert_text "Sam Teammate may now start Laptop Claude."
    assert Access.new(members(:teammate)).start?(@agent.reload)
  end

  test "adding an agent to all projects shows its token, then it is listed" do
    sign_in @pat
    visit agents_path
    within("#agent-form") do
      fill_in "Agent name", with: "Everywhere Bot"
      assert_selector "details#agent-projects-choose:not([open])"
      assert_no_field @alpha.name
      check "All my projects (1)"
      assert_no_selector "summary", text: "Choose projects"
      click_button "Add agent"
    end
    assert_selector "h1", text: "Everywhere Bot is ready"
    assert_selector "#agent-token"
    click_link "Back to Agents"

    agent = @pat.agents.find_by!(name: "Everywhere Bot")
    within("##{dom_id(agent)}") { assert_link @alpha.name }
  end

  test "the old Connect address leads here" do
    sign_in @pat
    visit "/connect"
    assert_current_path agents_path
    assert_selector "#access-tokens h2", text: "Your personal access tokens"
    assert_selector "#connect h2", text: "How to connect"
  end
end
