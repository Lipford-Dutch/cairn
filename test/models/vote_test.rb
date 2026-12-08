require "test_helper"

class VoteTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @sam = members(:teammate)
    @other = members(:other)
    @removed = members(:removed)
    @agent = members(:pats_agent)
    @card = cards(:frame_walls)
    @message = messages(:kickoff)
  end

  test "human project members can start a vote, cast and update ballots, and reach quorum" do
    vote = @card.start_vote(by: @pat, quorum: 2)
    assert vote.persisted?
    assert_equal 2, vote.quorum
    assert_equal "Vote 0/2", vote.summary_label
    assert_equal :open, vote.status

    ballot = vote.cast_ballot(by: @pat, choice: "approve", note: "  Looks solid  ")
    assert ballot.persisted?
    assert_equal "Looks solid", ballot.note
    assert_equal 1, vote.reload.approvals_count
    assert_equal "Vote 1/2", vote.summary_label
    assert_not vote.approved?

    vote.cast_ballot(by: @sam, choice: "approve")
    assert vote.reload.approved?
    assert_equal :approved, vote.status
    assert_equal "Vote 2/2", vote.summary_label

    # Updating an existing ballot changes choice without creating a duplicate.
    vote.cast_ballot(by: @sam, choice: "block", note: "Wait for permit")
    assert_equal 2, vote.ballots.count
    assert vote.reload.blocked?
    assert_not vote.approved?
    assert_equal :blocked, vote.status
  end

  test "closing a vote prevents further ballots until reopened" do
    vote = @message.start_vote(by: @pat, quorum: 2)
    vote.close!(by: @pat)
    assert vote.closed?
    assert_equal :closed, vote.status

    ballot = vote.cast_ballot(by: @sam, choice: "approve")
    assert_not ballot.persisted?
    assert_includes ballot.errors.full_messages.to_sentence, "closed"

    vote.reopen!(by: @sam)
    assert vote.open?
    assert vote.cast_ballot(by: @sam, choice: "discuss").persisted?
  end

  test "enforces Access#change? and restricts voting to active human project members" do
    projects(:alpha).memberships.create!(member: @agent)

    assert_raises(NotAllowed) { @card.start_vote(by: @other) }
    assert_raises(NotAllowed) { @card.start_vote(by: @removed) }
    assert_raises(NotAllowed) { @card.start_vote(by: @agent) }
    assert_raises(NotAllowed) { cards(:archived_card).start_vote(by: @pat) }

    vote = @card.start_vote(by: @pat, quorum: 2)
    assert Access.new(@agent).see?(vote), "agents can read vote state"
    assert_raises(NotAllowed) { vote.cast_ballot(by: @agent, choice: "approve") }
    assert_raises(NotAllowed) { vote.cast_ballot(by: @other, choice: "approve") }
    assert_raises(NotAllowed) { vote.cast_ballot(by: @removed, choice: "approve") }
  end
end
