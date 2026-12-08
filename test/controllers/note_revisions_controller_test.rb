require "test_helper"

class NoteRevisionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @project = projects(:alpha)
    @pat = members(:person)
    @note = Note.write(project: @project, by: @pat, title: "Pour plan", body: "<p>Day one: forms</p>")
    @note.revise(by: members(:teammate), body: "<p>Day one: forms</p><p>Day two: pour</p>")
    @revision = @note.revisions.last
  end

  test "the note links to its history" do
    sign_in_as @pat
    get project_note_path(@project, @note)
    assert_select "a.writing__history-link[href=?]", project_note_revisions_path(@project, @note), /History \(1\)/
  end

  test "the history lists versions and a version shows what changed" do
    sign_in_as members(:teammate)
    get project_note_revisions_path(@project, @note)
    assert_response :success
    assert_select "#note-versions li", 2
    assert_select "##{dom_id(@revision)} button", "Restore this version"

    get project_note_revision_path(@project, @note, @revision)
    assert_response :success
    assert_select ".note-diff__line--added", /Day two: pour/
    assert_select ".note-diff__line--kept", /Day one: forms/
    assert_select ".writing__body", /Day one: forms/
  end

  test "restore a version in one click" do
    sign_in_as @pat
    post restore_project_note_revision_path(@project, @note, @revision)
    assert_redirected_to project_note_path(@project, @note)
    assert_equal "Day one: forms", @note.reload.body.to_plain_text
    assert_equal 2, @note.revisions.count
  end

  test "someone who cannot change the note cannot restore, and other projects find nothing" do
    archived = notes(:old_note)
    archived.update_columns(title: "Old note")
    NoteRevision.create!(note: archived, editor: @pat, title: "Older", body_html: "<p>x</p>", body_plain: "x", created_at: 6.days.ago)
    sign_in_as @pat
    post restore_project_note_revision_path(projects(:archived), archived, archived.revisions.last)
    assert_response :forbidden
    get project_note_revisions_path(projects(:archived), archived)
    assert_select "button", { text: "Restore this version", count: 0 }

    sign_in_as members(:other)
    get project_note_revisions_path(@project, @note)
    assert_response :not_found
    post restore_project_note_revision_path(@project, @note, @revision)
    assert_response :not_found
  end

  test "a draft has no history page, and a revision of another note is not found" do
    sign_in_as @pat
    get project_note_revisions_path(@project, notes(:pats_draft_note))
    assert_response :not_found
    get project_note_revision_path(@project, notes(:spec), @revision)
    assert_response :not_found
  end
end
