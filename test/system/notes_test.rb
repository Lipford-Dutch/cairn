require "application_system_test_case"

# Docs (the model is Note) live in Docs & Files: written from the hub card,
# listed and ordered there with the files and links.
class NotesTest < ApplicationSystemTestCase
  def item_titles
    all("#vault-items .vault-item__title").map(&:text)
  end

  test "write and edit a doc from the hub, and find it under All docs" do
    sign_in members(:person)
    click_on "Alpha Build"
    within("#project-vault") { click_on "New doc" }

    fill_in "Title", with: "Punch list rules"
    fill_in_rich_textarea "Body", with: "One line per item."
    click_on "Save doc"
    assert_text "Doc saved."
    assert_selector "h1", text: "Punch list rules"

    click_on "Edit"
    fill_in_rich_textarea "Body", with: "One line per item, with the room."
    click_on "Save changes"
    assert_selector ".writing__body", text: "with the room"
    assert_selector ".byline__edited", text: "Last edited by Pat Person"

    click_on "Docs & Files", match: :first
    assert_equal [ "Spec", "Decisions", "How-to", "Punch list rules" ], item_titles.first(4)

    visit project_path(projects(:alpha))
    within("#project-vault") { click_on "All docs" }
    assert_selector "nav.segmented a.segmented__option--active", text: "Docs"
    assert_includes item_titles, "Punch list rules"
  end

  test "a draft started in a folder shows in it, marked Draft, to its author" do
    folder = Folder.make(project: projects(:alpha), by: members(:person), name: "Specs")
    sign_in members(:person)
    visit project_folder_path(projects(:alpha), folder)
    find("summary", text: "+ New").click
    click_on "New doc"
    fill_in "Title", with: "Half-written spec"
    click_on "Save as draft"
    assert_text "Draft saved. Only you can see it."

    visit project_folder_path(projects(:alpha), folder)
    within("#vault-items") do
      assert_selector ".vault-item__title", text: "Half-written spec"
      assert_selector ".badge--draft", text: "Draft"
    end
  end
end
