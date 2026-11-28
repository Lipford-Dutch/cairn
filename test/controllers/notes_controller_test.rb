require "test_helper"

class NotesControllerTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  setup do
    @alpha = projects(:alpha)
    sign_in_as members(:person)
  end

  def order
    css_select("#notes > li").map { |li| li["id"] }
  end

  test "notes are listed in their order, with the member's drafts apart" do
    get project_notes_path(@alpha)
    assert_response :success
    assert_equal [ notes(:spec), notes(:decisions), notes(:howto) ].map { dom_id(_1) }, order
    assert_select "#note-drafts ##{dom_id(notes(:pats_draft_note))}"
  end

  test "write a note, edit it, and see who edited it" do
    post project_notes_path(@alpha), params: { note: { title: "Glossary", body: "<ul><li>Sill</li></ul>" } }
    note = Note.order(:id).last
    assert_redirected_to project_note_path(@alpha, note)

    sign_in_as members(:teammate)
    patch project_note_path(@alpha, note), params: { note: { title: "Glossary", body: "<ul><li>Sill plate</li></ul>" } }
    follow_redirect!
    assert_select ".writing__body li", "Sill plate"
    assert_select ".byline__edited", /Last edited by Sam Teammate/
  end

  test "reorder with the move buttons" do
    patch project_note_position_path(@alpha, notes(:howto)), params: { direction: "up" }
    assert_redirected_to project_notes_path(@alpha, anchor: dom_id(notes(:howto)))
    get project_notes_path(@alpha)
    assert_equal [ notes(:spec), notes(:howto), notes(:decisions) ].map { dom_id(_1) }, order

    patch project_note_position_path(@alpha, notes(:howto)), params: { direction: "sideways" }
    assert_response :bad_request
  end

  test "an archived project's notes can be read but not reordered or edited" do
    project = projects(:archived)
    get project_notes_path(project)
    assert_response :success
    assert_select "#notes button", count: 0
    patch project_note_position_path(project, notes(:old_note)), params: { direction: "up" }
    assert_response :forbidden
    patch project_note_path(project, notes(:old_note)), params: { note: { title: "Changed" } }
    assert_response :forbidden
  end
end
