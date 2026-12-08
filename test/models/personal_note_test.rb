require "test_helper"

# The private scratchpad (v0.2): a member's own notes, promoted into a
# project only where Access lets them change it.
class PersonalNoteTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @note = @pat.personal_notes.create!(title: "  Ideas  for the deck ", body: "Cedar or pine?\r\n\r\nAsk <Sam>\nabout it")
  end

  test "it needs a title and keeps text plain" do
    assert_equal "Ideas for the deck", @note.title
    assert_equal "Cedar or pine?\n\nAsk <Sam>\nabout it", @note.body
    assert_not @pat.personal_notes.new(title: " ").valid?
    assert_not @pat.personal_notes.new(title: "x", body: "a" * (PersonalNote::MAX_LENGTH + 1)).valid?
  end

  test "pinned notes come first" do
    pinned = @pat.personal_notes.create!(title: "Pinned", pinned: true)
    assert_equal [ pinned, @note ], @pat.personal_notes.pinned_first.to_a
  end

  test "promoting as a note publishes it in the project with the text escaped" do
    note = @note.promote!(project: projects(:alpha), as: "note")
    assert note.persisted?
    assert_not note.draft?
    assert_equal @pat, note.author
    assert_equal "Ideas for the deck", note.title
    html = note.body.body.to_html
    assert_includes html, "Ask &lt;Sam&gt;<br>about it"
    assert_not_includes html, "<Sam>"
    assert PersonalNote.exists?(@note.id), "the personal note stays"
  end

  test "promoting as a card puts it at the bottom of the board's first column" do
    board = boards(:alpha_board)
    card = @note.promote!(project: projects(:alpha), as: "card", board: board)
    assert card.persisted?
    assert_equal board.columns.first, card.column
    assert_equal card, board.columns.first.cards.order(:position).last
    assert_includes card.description.to_plain_text, "Cedar or pine?"
  end

  test "promoting into a project the member cannot change is refused" do
    assert_raises(NotAllowed) { @note.promote!(project: projects(:beta), as: "note") }
    assert_raises(NotAllowed) { @note.promote!(project: projects(:archived), as: "note") }
    assert_raises(NotAllowed) { @note.promote!(project: projects(:alpha), as: "card", board: boards(:beta_board)) }
    assert_raises(ArgumentError) { @note.promote!(project: projects(:alpha), as: "message") }
    assert_equal 0, Note.where(title: "Ideas for the deck").count
  end
end
