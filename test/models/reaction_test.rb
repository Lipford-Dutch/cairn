require "test_helper"

class ReactionTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @sam = members(:teammate)
    @other = members(:other)
    @removed = members(:removed)
    @agent = members(:pats_agent)
    @card = cards(:frame_walls)
    @message = messages(:kickoff)
    @note = notes(:spec)
  end

  test "toggling reactions works across cards, messages, notes, and comments" do
    comment = @card.comment(by: @pat, body: "<p>Ready</p>")

    [ @card, @message, @note, comment ].each do |item|
      assert_equal :added, Reaction.toggle(reactable: item, by: @pat, emoji: "👍")
      assert_equal :added, Reaction.toggle(reactable: item, by: @sam, emoji: "👍")
      groups = item.reload.reaction_groups(for_member: @pat)
      assert_equal 1, groups.size
      assert_equal [ "👍", 2, true ], [ groups.first.emoji, groups.first.count, groups.first.reacted ]

      assert_equal :removed, Reaction.toggle(reactable: item, by: @pat, emoji: "👍")
      groups = item.reload.reaction_groups(for_member: @pat)
      assert_equal [ "👍", 1, false ], [ groups.first.emoji, groups.first.count, groups.first.reacted ]
    end
  end

  test "rejects emojis outside the allow-list" do
    result = Reaction.toggle(reactable: @card, by: @pat, emoji: "💩")
    assert_instance_of Reaction, result
    assert_not result.persisted?
    assert result.errors.key?(:emoji)
  end

  test "allows active agents on the project to react, and refuses non-members, removed members, and archived projects" do
    projects(:alpha).memberships.create!(member: @agent)
    assert_equal :added, Reaction.toggle(reactable: @card, by: @agent, emoji: "🚀")

    assert_raises(NotAllowed) { Reaction.toggle(reactable: @card, by: @other, emoji: "👍") }
    assert_raises(NotAllowed) { Reaction.toggle(reactable: @card, by: @removed, emoji: "👍") }
    assert_raises(NotAllowed) { Reaction.toggle(reactable: cards(:archived_card), by: @pat, emoji: "👍") }
    assert_raises(NotAllowed) { Reaction.toggle(reactable: messages(:pats_draft), by: @sam, emoji: "👍") }
  end
end
