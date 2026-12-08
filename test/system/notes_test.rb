require "application_system_test_case"

class NotesTest < ApplicationSystemTestCase
  def note_titles
    all("#notes .writing-item__title").map(&:text)
  end

  test "write, edit and reorder notes" do
    sign_in members(:person)
    click_on "Alpha Build"
    within("#project-messages") { click_on "New note" }

    fill_in "Title", with: "Punch list rules"
    fill_in_rich_textarea "Body", with: "One line per item."
    click_on "Save note"
    assert_text "Note saved."
    assert_selector "h1", text: "Punch list rules"

    click_on "Edit"
    fill_in_rich_textarea "Body", with: "One line per item, with the room."
    click_on "Save changes"
    assert_selector ".writing__body", text: "with the room"
    assert_selector ".byline__edited", text: "Last edited by Pat Person"

    click_on "Notes", match: :first
    assert_equal [ "Spec", "Decisions", "How-to", "Punch list rules" ], note_titles

    find_button("Move Punch list rules").send_keys(:arrow_up)
    assert_selector "#notes li:nth-child(3) .writing-item__title", text: "Punch list rules"
    find_button("Move Spec").send_keys(:arrow_down)
    assert_selector "#notes li:nth-child(1) .writing-item__title", text: "Decisions"
    assert_equal [ "Decisions", "Spec", "Punch list rules", "How-to" ], note_titles

    visit current_path
    assert_equal [ "Decisions", "Spec", "Punch list rules", "How-to" ], note_titles
  end
end
