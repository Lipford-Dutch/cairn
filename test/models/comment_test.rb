require "test_helper"

class CommentTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @pat = members(:person)
    @sam = members(:teammate)
  end

  def items
    [ cards(:frame_walls), todos(:nails), messages(:kickoff), notes(:spec) ]
  end

  test "each of the four kinds of item takes comments, newest last" do
    items.each do |item|
      first = item.comment(by: @pat, body: "<p>First</p>")
      second = item.comment(by: @sam, body: "<p>Second</p>")
      assert first.persisted?, "#{item.class}: #{first.errors.full_messages}"
      assert_equal [ first, second ], item.reload.comments.to_a
      assert_equal item.project, first.project
    end
  end

  test "an empty comment is refused" do
    comment = cards(:frame_walls).comment(by: @pat, body: "<p> </p>")
    assert_not comment.persisted?
    assert_includes comment.errors[:body], "can't be blank"
  end

  test "only someone who can change the item comments" do
    assert_raises(NotAllowed) { cards(:beta_card).comment(by: @pat, body: "<p>Hi</p>") }
    assert_raises(NotAllowed) { cards(:archived_card).comment(by: @pat, body: "<p>Hi</p>") }
    assert_raises(NotAllowed) { messages(:pats_draft).comment(by: @sam, body: "<p>Hi</p>") }
    assert messages(:pats_draft).comment(by: @pat, body: "<p>Note to self</p>").persisted?
  end

  test "no comments on a to-do in an archived list" do
    list = todo_lists(:punch)
    list.archive!(by: @pat)
    assert_raises(NotAllowed) { list.todos.first.comment(by: @pat, body: "<p>Hi</p>") }
  end

  test "the author edits and deletes their own comment; no one else does" do
    comment = cards(:frame_walls).comment(by: @pat, body: "<p>Studs at 16</p>")
    assert_not comment.edited?

    assert_raises(NotAllowed) { comment.revise(by: @sam, body: "<p>Taken</p>") }
    assert_raises(NotAllowed) { comment.revise(by: members(:owner), body: "<p>Taken</p>") }
    assert_raises(NotAllowed) { comment.remove(by: @sam) }

    assert comment.revise(by: @pat, body: "<p>Studs at 24</p>")
    assert comment.reload.edited?
    assert_includes comment.body.to_plain_text, "Studs at 24"

    comment.remove(by: @pat)
    assert_not Comment.exists?(comment.id)
  end

  test "saving a comment unchanged does not mark it edited" do
    comment = cards(:frame_walls).comment(by: @pat, body: "<p>Same</p>")
    assert comment.revise(by: @pat, body: comment.body.body.to_html)
    assert_not comment.reload.edited?
  end

  test "a comment on a draft is seen by the draft's author alone" do
    comment = messages(:pats_draft).comment(by: @pat, body: "<p>Private</p>")
    assert Access.new(@pat).see?(comment)
    assert_not Access.new(@sam).see?(comment)
    assert_not Access.new(members(:owner)).see?(comment)
  end

  test "deleting an item removes its comments, their mentions and every file" do
    card = cards(:frame_walls)
    on_card = upload_file("photo.png", by: @pat)
    on_comment = upload_file("notes.txt", by: @pat)
    assert card.revise(by: @pat, description: "<p>Plan</p>#{embed(on_card)}")
    comment = card.comment(by: @pat, body: "<p>See #{mention(@sam)}</p>#{embed(on_comment)}")
    assert comment.persisted?, comment.errors.full_messages.to_sentence
    paths = [ on_card, on_comment ].map { |blob| blob.service.path_for(blob.key) }
    assert paths.all? { |path| File.exist?(path) }

    perform_enqueued_jobs { card.destroy! }

    assert_not Comment.exists?(comment.id)
    assert_not Mention.exists?(source: comment)
    assert_not ActionText::RichText.exists?(record: comment)
    assert_not ActiveStorage::Blob.exists?(on_card.id)
    assert_not ActiveStorage::Blob.exists?(on_comment.id)
    assert paths.none? { |path| File.exist?(path) }
  end

  test "deleting a comment removes its files" do
    blob = upload_file("notes.txt", by: @pat)
    comment = messages(:kickoff).comment(by: @pat, body: embed(blob))
    perform_enqueued_jobs { comment.remove(by: @pat) }
    assert_not ActiveStorage::Blob.exists?(blob.id)
  end

  test "editing a comment updates its activity excerpt and deleting removes the text" do
    comment = cards(:frame_walls).comment(by: @pat, body: "<p>The password is hunter2</p>")
    event = Event.find_by!(comment_id: comment.id)
    assert_equal "The password is hunter2", event.detail

    assert comment.revise(by: @pat, body: "<p>Redacted note</p>")
    assert_equal "Redacted note", event.reload.detail

    comment.remove(by: @pat)
    assert_nil event.reload.detail
  end

  test "a comment cannot be posted to an item in the trash" do
    card = cards(:frame_walls)
    card.trash!(by: @pat)
    assert_raises(NotAllowed) { card.comment(by: @pat, body: "<p>Too late</p>") }

    todo = todos(:nails)
    todo.trash!(by: @pat)
    assert_raises(NotAllowed) { todo.comment(by: @pat, body: "<p>Too late</p>") }

    message = messages(:kickoff)
    message.trash!(by: @pat)
    assert_raises(NotAllowed) { message.comment(by: @pat, body: "<p>Too late</p>") }
  end
end
