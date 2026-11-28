require "test_helper"

class NoteTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @sam = members(:teammate)
    @alpha = projects(:alpha)
  end

  def order
    @alpha.notes.published.ordered.map(&:title)
  end

  test "a new note joins the end of the list" do
    Note.write(project: @alpha, by: @sam, title: "Glossary", body: "<p>Terms</p>")
    assert_equal [ "Spec", "Decisions", "How-to", "Glossary" ], order
  end

  test "a draft joins the end when it is published" do
    draft = notes(:pats_draft_note)
    Note.write(project: @alpha, by: @sam, title: "Glossary")
    draft.revise(by: @pat, publish: true)
    assert_equal [ "Spec", "Decisions", "How-to", "Glossary", "Pat draft note" ], order
  end

  test "move a note up and down; at either end it stays" do
    notes(:howto).move!(:up, by: @sam)
    assert_equal [ "Spec", "How-to", "Decisions" ], order
    notes(:howto).move!("up", by: @pat)
    assert_equal [ "How-to", "Spec", "Decisions" ], order
    notes(:howto).move!(:up, by: @pat)
    assert_equal [ "How-to", "Spec", "Decisions" ], order
    notes(:spec).move!(:down, by: @pat)
    assert_equal [ "How-to", "Decisions", "Spec" ], order
    notes(:spec).move!(:down, by: @pat)
    assert_equal [ "How-to", "Decisions", "Spec" ], order
    assert_equal [ 0, 1, 2 ], @alpha.notes.published.ordered.map(&:position)
  end

  test "moving needs a direction, a published note and someone who may change it" do
    assert_raises(ArgumentError) { notes(:spec).move!("sideways", by: @pat) }
    assert_raises(NotAllowed) { notes(:pats_draft_note).move!(:up, by: @pat) }
    assert_raises(NotAllowed) { notes(:spec).move!(:down, by: members(:other)) }
    assert_raises(NotAllowed) { notes(:old_note).move!(:up, by: @pat) }
  end

  test "revise records the last editor" do
    notes(:spec).revise(by: @sam, body: "<p>Spec v2</p>")
    assert_equal @sam, notes(:spec).reload.last_edited_by
    assert notes(:spec).edited?
  end
end
