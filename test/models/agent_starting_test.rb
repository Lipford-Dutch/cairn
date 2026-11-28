require "test_helper"

# Who may start an agent by assigning it: its owner, and people its owner
# allows by name (Access#start?). Only its owner keeps the list.
class AgentStartingTest < ActiveSupport::TestCase
  setup { @pat, @sam, @agent = members(:person), members(:teammate), members(:pats_agent) }

  test "its owner starts it; no one else does until allowed by name" do
    assert Access.new(@pat).start?(@agent)
    assert_not Access.new(@sam).start?(@agent)
    assert_not Access.new(members(:owner)).start?(@agent), "not even the install's owner"

    @agent.allow_to_start!(@sam, by: @pat)
    assert Access.new(@sam).start?(@agent)
    @agent.disallow_to_start!(@sam, by: @pat)
    assert_not Access.new(@sam).start?(@agent)
  end

  test "only its owner chooses who may start it" do
    assert_raises(NotAllowed) { @agent.allow_to_start!(@sam, by: @sam) }
    assert_raises(NotAllowed) { @agent.allow_to_start!(@sam, by: members(:owner)) }
    assert_not Access.new(@sam).start?(@agent)
  end

  test "only active people can be allowed" do
    other_agent = Member.add_agent!(owner: @sam, name: "Sam's bot", by: @sam).first
    assert_raises(ActiveRecord::RecordInvalid) { @agent.allow_to_start!(other_agent, by: @pat) }
    assert_raises(ActiveRecord::RecordInvalid) { @agent.allow_to_start!(members(:removed), by: @pat) }
  end

  test "an allowed member who is removed, or a revoked agent, starts nothing" do
    @agent.allow_to_start!(@sam, by: @pat)
    @sam.update!(removed_at: Time.current)
    assert_not Access.new(@sam).start?(@agent)

    @agent.revoke!(by: @pat)
    assert_not Access.new(@pat).start?(@agent.reload)
  end
end
