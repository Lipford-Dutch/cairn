require "test_helper"

# Agents as members (Member::Agency): who adds and revokes them, what they
# can reach, and that their work is theirs.
class AgentTest < ActiveSupport::TestCase
  setup do
    @pat, @owner, @quinn = members(:person), members(:owner), members(:other)
  end

  test "a person adds their own agent, with no email or password, and gets its token once" do
    agent, token = Member.add_agent!(owner: @pat, by: @pat, name: "Pat's Claude")

    assert agent.agent?
    assert_equal @pat, agent.owned_by
    assert_nil agent.email_address
    assert_nil agent.password_digest
    assert_not agent.owner?
    assert_match(/\Acairn_[1-9A-HJ-NP-Za-km-z]{43}\z/, token)
    assert_equal agent, AgentToken.authenticate(token).agent
  end

  test "a token issued before the rename, with the pmb_ prefix, still works: only its digest is looked up" do
    agent, _ = Member.add_agent!(owner: @pat, by: @pat, name: "Older agent")
    old_token = "pmb_" + SecureRandom.base58(43)
    AgentToken.create!(agent: agent, digest: AgentToken.digest_of(old_token))
    assert_equal agent, AgentToken.authenticate(old_token).agent
  end

  test "the install's owner may add an agent for someone; nobody else may" do
    agent, _ = Member.add_agent!(owner: @pat, by: @owner, name: "Helper")
    assert_equal @pat, agent.owned_by

    assert_raises(NotAllowed) { Member.add_agent!(owner: @pat, by: @quinn, name: "Sneaky") }
    assert_raises(NotAllowed) { Member.add_agent!(owner: members(:pats_agent), by: @owner, name: "Agent of an agent") }
    assert_raises(NotAllowed) { Member.add_agent!(owner: members(:removed), by: @owner, name: "Orphan") }
  end

  test "an agent has a name and an owner who is a person" do
    assert_raises(ActiveRecord::RecordInvalid) { Member.add_agent!(owner: @pat, by: @pat, name: " ") }
    assert_not Member.new(kind: "agent", name: "No owner").valid?
    assert_not Member.new(kind: "agent", name: "Mailer", owned_by: @pat, email_address: "a@example.com").valid?
  end

  test "an agent shows whose it is" do
    assert_equal "Builder Bot (Pat Person's agent)", members(:pats_agent).display_name
    assert_equal "Pat Person", @pat.display_name
  end

  test "its owner or the install's owner revokes it; then its tokens stop working" do
    agent, token = Member.add_agent!(owner: @pat, by: @pat, name: "Bot")
    assert_raises(NotAllowed) { agent.revoke!(by: @quinn) }
    assert AgentToken.authenticate(token)

    agent.revoke!(by: @pat)
    assert_not agent.reload.active?
    assert_nil AgentToken.authenticate(token)

    other, other_token = Member.add_agent!(owner: @pat, by: @pat, name: "Bot two")
    other.revoke!(by: @owner)
    assert_nil AgentToken.authenticate(other_token)
  end

  test "removing a person revokes their agents" do
    _, token = Member.add_agent!(owner: @pat, by: @pat, name: "Bot")
    @pat.remove!(by: @owner)

    assert_nil AgentToken.authenticate(token)
    assert_not members(:pats_agent).reload.active?
  end

  test "only its owner or the install's owner adds an agent to a project" do
    agent = members(:pats_agent)
    alpha = projects(:alpha)

    assert_raises(NotAllowed) { alpha.add_member!(agent, by: members(:teammate)) }
    assert_not_includes alpha.addable_members(by: members(:teammate)), agent
    assert_includes alpha.addable_members(by: @pat), agent

    alpha.add_member!(agent, by: @pat)
    assert_includes alpha.members, agent
  end

  test "an agent sees only the projects it is on, and cannot start one" do
    agent = members(:pats_agent)
    access = Access.new(agent)
    assert_empty access.projects

    projects(:alpha).memberships.create!(member: agent)
    access = Access.new(agent)
    assert_equal [ projects(:alpha) ], access.projects.to_a
    assert access.change?(cards(:frame_walls))
    assert_not access.see?(cards(:beta_card))
    assert_not access.create_project?
    assert_raises(NotAllowed) { Project.start(by: agent, name: "Mine") }
  end

  test "an agent acting through a read-only token changes nothing" do
    agent = members(:pats_agent)
    projects(:alpha).memberships.create!(member: agent)
    agent.read_only = true

    access = Access.new(agent)
    assert access.see?(cards(:frame_walls))
    assert_not access.change?(cards(:frame_walls))
    assert_raises(NotAllowed) { cards(:frame_walls).comment(by: agent, body: "<p>Hi</p>") }
  end

  test "what an agent does is attributed to it, not its owner" do
    agent = members(:pats_agent)
    projects(:alpha).memberships.create!(member: agent)

    comment = cards(:frame_walls).comment(by: agent, body: "<p>Done framing</p>")
    todos(:nails).complete!(by: agent)
    card = columns(:alpha_todo).add_card(by: agent, title: "Agent card")

    assert_equal agent, comment.author
    assert_equal agent, todos(:nails).reload.completed_by
    assert_equal agent, card.created_by
  end
end
