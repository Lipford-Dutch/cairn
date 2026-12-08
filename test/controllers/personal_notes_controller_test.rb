require "test_helper"

# The scratchpad on the web (v0.2): writing, reading, editing, deleting and
# promoting a member's own notes.
class PersonalNotesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @pat = members(:person)
    sign_in_as @pat
  end

  test "writing, reading, editing and deleting a note" do
    get new_personal_note_path
    assert_response :success

    post personal_notes_path, params: { personal_note: { title: "Deck", body: "Cedar <b>or</b> pine", pinned: "1" } }
    note = @pat.personal_notes.sole
    assert_redirected_to personal_note_path(note)
    assert note.pinned?

    get personal_note_path(note)
    assert_select "h1", "Deck"
    assert_select ".personal-note p", "Cedar <b>or</b> pine"
    assert_select "select#project_id option", text: "Alpha Build"
    assert_select "select#project_id option", text: "Old Job", count: 0
    assert_select "select#board_id option", text: "Alpha Build · Build Board"

    get personal_notes_path
    assert_select "#personal-notes a", "Deck"

    patch personal_note_path(note), params: { personal_note: { title: "Deck plans" } }
    assert_equal "Deck plans", note.reload.title

    delete personal_note_path(note)
    assert_redirected_to personal_notes_path
    assert_not PersonalNote.exists?(note.id)
  end

  test "an invalid note is shown again with its errors" do
    post personal_notes_path, params: { personal_note: { title: "" } }
    assert_response :unprocessable_entity
    assert_select ".form-errors"
  end

  test "promoting into a project as a note or a card" do
    note = @pat.personal_notes.create!(title: "Order lumber", body: "Two pallets")
    post promote_personal_note_path(note), params: { as: "note", project_id: projects(:alpha).id }
    promoted = Note.find_by!(title: "Order lumber")
    assert_redirected_to project_note_path(projects(:alpha), promoted)

    post promote_personal_note_path(note), params: { as: "card", board_id: boards(:alpha_board).id }
    card = Card.find_by!(title: "Order lumber")
    assert_redirected_to project_card_path(projects(:alpha), card)
    assert PersonalNote.exists?(note.id)
  end
end
