require "test_helper"

class MessageTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @sam = members(:teammate)
    @alpha = projects(:alpha)
  end

  test "write posts a message with a formatted body" do
    message = Message.write(project: @alpha, by: @pat, title: "  Pour   day ", body: "<p>Concrete at <em>7</em></p>")
    assert message.persisted?
    assert_equal "Pour day", message.title
    assert_not message.draft?
    assert_equal @pat, message.author
    assert_match "<em>7</em>", message.body.to_s
  end

  test "write needs a title and someone who may change the project" do
    assert Message.write(project: @alpha, by: @pat, title: " ").errors.key?(:title)
    assert Message.write(project: @alpha, by: @pat, title: "x" * 201).errors.key?(:title)
    assert_raises(NotAllowed) { Message.write(project: @alpha, by: members(:other), title: "In") }
    assert_raises(NotAllowed) { Message.write(project: projects(:archived), by: @pat, title: "Late") }
  end

  test "a draft is published once, by its author" do
    draft = Message.write(project: @alpha, by: @pat, title: "Later", draft: true)
    assert draft.draft?
    assert_raises(NotAllowed) { draft.revise(by: @sam, publish: true) }

    assert draft.revise(by: @pat, publish: true)
    assert_not draft.reload.draft?
    published_at = draft.published_at
    draft.revise(by: @pat, publish: true, title: "Later still")
    assert_equal published_at, draft.reload.published_at
  end

  test "revise records who last edited and when, and keeps no history" do
    message = messages(:kickoff)
    assert_not message.edited?
    travel_to 1.hour.from_now do
      assert message.revise(by: @sam, title: "Kickoff moved", body: "<p>Tuesday now</p>")
    end
    message.reload
    assert_equal @sam, message.last_edited_by
    assert_in_delta 1.hour.from_now, message.edited_at, 5.seconds
    assert_equal @pat, message.author
    assert_match "Tuesday", message.body.to_s
    assert_not message.revise(by: @sam, title: "")
  end

  test "saving with nothing changed is not an edit" do
    message = messages(:kickoff)
    assert message.revise(by: @sam, title: "Kickoff", body: message.body.body.to_html)
    assert_not message.reload.edited?
  end

  test "an archived project's messages are read-only" do
    assert_raises(NotAllowed) { messages(:old_news).revise(by: @pat, title: "New") }
    assert_raises(NotAllowed) { messages(:old_news).pin!(by: @pat) }
  end

  test "pin and unpin, by anyone who may change the project, but never a draft" do
    message = messages(:kickoff)
    message.pin!(by: @sam)
    assert message.reload.pinned?
    assert_includes @alpha.messages.pinned, message
    message.unpin!(by: @pat)
    assert_not message.reload.pinned?

    assert_raises(NotAllowed) { message.pin!(by: members(:other)) }
    assert_raises(NotAllowed) { messages(:pats_draft).pin!(by: @pat) }
  end

  test "listed newest first" do
    newer = Message.write(project: @alpha, by: @pat, title: "Newest")
    assert_equal [ newer, messages(:kickoff), messages(:rules) ], @alpha.messages.published.newest_first.to_a
  end
end
