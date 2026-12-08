require "test_helper"

class NoteRevisionTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @sam = members(:teammate)
    @note = Note.write(project: projects(:alpha), by: @pat, title: "Pour plan", body: "<p>Day one: forms</p>")
  end

  test "editing a published note keeps the version it replaces" do
    assert_difference -> { @note.revisions.count } do
      assert @note.revise(by: @sam, title: "Pour plan", body: "<p>Day one: forms</p><p>Day two: pour</p>")
    end
    revision = @note.revisions.last
    assert_equal "Pour plan", revision.title
    assert_equal "Day one: forms", revision.body_plain
    assert_includes revision.body_html, "Day one: forms"
    assert_equal @pat, revision.editor
    assert_equal @note.published_at.to_i, revision.created_at.to_i

    @note.revise(by: @pat, title: "Pour schedule")
    assert_equal 2, @note.revisions.count
    assert_equal @sam, @note.revisions.last.editor
  end

  test "an edit that changes nothing, and a draft, keep no version" do
    assert_no_difference -> { NoteRevision.count } do
      @note.revise(by: @pat, title: "Pour plan")
      draft = Note.write(project: projects(:alpha), by: @pat, title: "Draft", body: "<p>a</p>", draft: true)
      draft.revise(by: @pat, title: "Draft 2", body: "<p>b</p>")
      draft.revise(by: @pat, publish: true)
    end
  end

  test "an edit that fails keeps no version" do
    assert_no_difference -> { NoteRevision.count } do
      assert_not @note.revise(by: @pat, title: "")
    end
  end

  test "restoring a version brings it back and keeps the one it replaces" do
    @note.revise(by: @sam, title: "Pour plan v2", body: "<p>Rewritten</p>")
    old = @note.revisions.last
    assert old.restore!(by: @pat)
    @note.reload
    assert_equal "Pour plan", @note.title
    assert_equal "Day one: forms", @note.body.to_plain_text
    assert_equal 2, @note.revisions.count
    assert_equal "Pour plan v2", @note.revisions.last.title
  end

  test "only those who may change the note restore it" do
    @note.revise(by: @pat, title: "Changed")
    assert_raises(NotAllowed) { @note.revisions.last.restore!(by: members(:other)) }
  end

  test "an agent's edit through the API keeps a version too" do
    token = agent_token_on(projects(:alpha))
    agent = AgentToken.authenticate(token).agent
    assert_difference -> { @note.revisions.count } do
      @note.revise(by: agent, body: "<p>Agent was here</p>")
    end
  end

  test "the diff marks kept, removed and added lines" do
    lines = NoteRevision::Diff.lines("a\nb\nc", "a\nc\nd")
    assert_equal [ [ :kept, "a" ], [ :removed, "b" ], [ :kept, "c" ], [ :added, "d" ] ], lines.map { |l| [ l.change, l.text ] }
    assert_equal [ :added ], NoteRevision::Diff.lines("", "x").map(&:change)
    assert NoteRevision::Diff.new("a", "b").changed?
    assert_not NoteRevision::Diff.new("a\r\n", "a").changed?
  end
end
