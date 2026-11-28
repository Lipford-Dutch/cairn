require "test_helper"

# Mentions of you, each still visible to you.
class MentionInboxTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @sam = members(:teammate)
  end

  test "lists where you were mentioned, newest first" do
    comment = cards(:frame_walls).comment(by: @pat, body: "<p>Over to #{mention(@sam)}</p>")
    assert todos(:nails).revise(by: @pat, notes: "<p>#{mention(@sam)} has the nails</p>")
    assert_equal [ todos(:nails), comment ], Mention::Inbox.new(@sam).mentions.map(&:source)
    assert_empty Mention::Inbox.new(@pat).mentions
  end

  test "a mention in a project you have left is not listed" do
    cards(:frame_walls).comment(by: @pat, body: "<p>Over to #{mention(@sam)}</p>")
    projects(:alpha).remove_member!(@sam, by: @pat)
    assert_empty Mention::Inbox.new(@sam).mentions
  end
end
