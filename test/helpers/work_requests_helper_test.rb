require "test_helper"

# How agent work reads on its item: an agent that pulls its own work is shown
# as pulling, not as missing a connector (review D24), and times are <time>
# tags the page shows in the reader's own zone.
class WorkRequestsHelperTest < ActionView::TestCase
  include ApplicationHelper, DocsHelper, MembersHelper, WorkTestHelper

  setup do
    @agent = members(:pats_agent)
    @request = assign_agent(cards(:frame_walls))
  end

  test "an agent with no connector and no pulling is waiting for a connector" do
    assert_equal "Queued, waiting for a connector", work_status(@request)
    assert_dom_equal %(<span class="connector-presence connector-presence--none"><span>No connector · Never used</span></span>),
      agent_presence_badge(@agent)

    ConnectorToken.issue!(@agent.owned_by, name: "Laptop", by: @agent.owned_by)
    assert_dom_equal %(<span class="connector-presence connector-presence--offline"><span class="connector-presence__dot" aria-hidden="true"></span>Connector offline</span>),
      agent_presence_badge(@agent)
  end

  test "an agent that pulls its work is shown pulling, and what it took as taken by the agent" do
    asked = 2.minutes.ago.change(usec: 0)
    @agent.update!(work_asked_at: asked)
    assert_equal "Queued, waiting for the agent to ask", work_status(@request.reload)

    badge = Nokogiri::HTML5.fragment(agent_presence_badge(@agent.reload))
    assert_equal "Pulling, asked #{l(asked, format: :cairn)}", badge.text
    assert badge.at_css(".connector-presence--online")
    assert_equal asked.iso8601, badge.at_css("time")["datetime"]

    taken = WorkRequest.hand_out([ @agent.id ], by_agent: true)
    assert_equal "Queued, taken by the agent", work_status(taken)

    @agent.update!(work_asked_at: 1.day.ago)
    assert Nokogiri::HTML5.fragment(agent_presence_badge(@agent)).at_css(".connector-presence--offline"), "an old ask is not online"
  end

  test "a connector's hand-out still reads as taken by a connector, and started work shows a local time" do
    taken = WorkRequest.hand_out([ @agent.id ])
    assert_equal "Queued, taken by a connector", work_status(taken)

    taken.start!(claim: taken.claim)
    status = Nokogiri::HTML5.fragment(work_status(taken.reload))
    assert_equal taken.started_at.iso8601, status.at_css("time")["datetime"]
    assert_match(/\AStarted /, status.text)
  end

  test "the docs address is the site's, or CAIRN_DOCS_URL" do
    assert_equal "https://lipford-dutch.github.io/cairn/STARTING-AGENT-WORK/", docs_url("STARTING-AGENT-WORK")
    ENV["CAIRN_DOCS_URL"] = "https://docs.example.com/cairn"
    assert_equal "https://docs.example.com/cairn/CONNECT-AN-AGENT/", docs_url("CONNECT-AN-AGENT")
  ensure
    ENV.delete("CAIRN_DOCS_URL")
  end
end
