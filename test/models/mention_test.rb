require "test_helper"

class MentionTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @sam = members(:teammate)
  end

  test "a mention in a comment is recorded with who made it and where" do
    comment = cards(:frame_walls).comment(by: @pat, body: "<p>Over to #{mention(@sam)}</p>")
    mention = Mention.sole
    assert_equal [ comment, @sam, @pat, projects(:alpha) ], [ mention.source, mention.member, mention.mentioned_by, mention.project ]
    assert_equal [ @sam ], comment.mentioned_members
  end

  test "mentions in any formatted text are recorded, and follow edits" do
    card = cards(:frame_walls)
    assert card.revise(by: @pat, description: "<p>#{mention(@sam)} and #{mention(@sam)}</p>")
    assert_equal [ @sam ], Mention.where(source: card).map(&:member)

    todo = todos(:nails)
    assert todo.revise(by: @pat, notes: "<p>#{mention(@sam)}</p>")
    message = Message.write(project: projects(:alpha), by: @pat, title: "Hi", body: "<p>#{mention(@sam)}</p>")
    note = Note.write(project: projects(:alpha), by: @sam, title: "Doc", body: "<p>#{mention(@pat)}</p>")
    assert_equal 4, Mention.count
    assert_equal [ card, todo, message, note ].to_set, Mention.all.map(&:source).to_set

    assert card.revise(by: @pat, description: "<p>No one now</p>")
    assert_not Mention.exists?(source: card)
  end

  test "someone who cannot see the item is not recorded as mentioned" do
    comment = cards(:frame_walls).comment(by: @pat, body: "<p>#{mention(members(:other))} #{mention(members(:removed))}</p>")
    assert comment.persisted?
    assert_empty Mention.all
  end

  test "a mention in a draft, or in a comment on one, is recorded once it is published" do
    draft = messages(:pats_draft)
    assert draft.revise(by: @pat, body: "<p>Ask #{mention(@sam)}</p>")
    draft.comment(by: @pat, body: "<p>And #{mention(@sam)}</p>")
    assert_empty Mention.all

    assert draft.revise(by: @pat, publish: true)
    assert_equal 2, Mention.where(member: @sam).count
  end
end
