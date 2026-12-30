require "application_system_test_case"

# Profile pictures and details, the theme switcher on the profile page, and
# project folders on the projects page (v0.4.1).
class ProfileAndFoldersTest < ApplicationSystemTestCase
  WORD = "Supercalifragilisticexpialidocious" * 3

  setup { @pat = members(:person) }

  test "upload a picture, fill in the profile, and go back to initials" do
    sign_in @pat
    visit profile_path
    attach_file "Change your picture", file_fixture("photo.png")
    fill_in "Title", with: "Site lead"
    fill_in "Location", with: "Orlando"
    fill_in "Current status", with: "On site all week"
    click_on "Save profile"

    assert_text "Your profile is saved."
    assert_selector ".profile-card", text: "Site lead · Orlando"
    assert_selector ".profile-card", text: "On site all week"
    assert_selector "summary[aria-label='Account'] img.avatar__image"
    assert page.evaluate_script("document.querySelector('.profile-card img.avatar__image').naturalWidth > 0"),
      "the picture loads under Cairn's content security policy"

    click_on "Remove picture and show initials"
    assert_text "Your picture is removed."
    assert_no_selector "img.avatar__image"
    assert_selector ".profile-card .avatar[data-initials='PP']"
  end

  test "the theme in the top bar and in the account menu stay in step; the profile has none (D11)" do
    sign_in @pat
    visit profile_path
    assert_no_selector ".profile-theme, #theme-heading"
    find("header button.theme-toggle").click
    assert_equal "dark", page.evaluate_script("document.documentElement.dataset.theme")
    assert_selector ".account-menu__theme button[aria-pressed='true'][data-theme-mode='dark']", visible: :all

    open_menu "Account"
    within(".account-menu__theme") { click_on "System" }
    assert_nil page.evaluate_script("document.documentElement.dataset.theme")
    assert_selector "header button.theme-toggle[aria-label^='Theme: System']"
  end

  test "make a folder, move a project in, filter, rename and delete it" do
    sign_in @pat
    find("summary", text: "New folder").click
    fill_in "Folder name", with: "Client work"
    click_on "Add folder"
    assert_selector "h1", text: "Client work"
    assert_selector ".breadcrumb", text: "Projects"
    assert_text "No projects in this folder yet."

    within(".breadcrumb") { click_on "Projects" }
    within("#projects") do
      find(".project-item", text: "Alpha Build").hover
      open_menu "Move Alpha Build to a folder"
      select "Client work", from: "Move to folder"
      click_on "Move"
    end
    assert_text "Moved to Client work."
    within(".dock__nav") { click_on "Projects" }
    assert_selector ".folder-card", text: "Client work"
    assert_selector ".folder-card", text: "1 project"
    assert_no_selector "#projects", text: "Alpha Build"

    find(".projects-toolbar__input").fill_in with: "alpha"
    assert_selector ".folder-card", text: "Client work"
    find(".projects-toolbar__input").fill_in with: "nothing like it"
    assert_no_selector ".folder-card", text: "Client work"
    assert_text "No matching projects."
    find(".projects-toolbar__input").fill_in with: ""

    click_on "Grid"
    assert_selector "[data-projects-view='grid'] .folder-card"
    click_on "List"

    find(".folder-card__link", text: "Client work").click
    assert_selector "h1", text: "Client work"
    assert_selector "#projects", text: "Alpha Build"

    open_menu "Folder actions for Client work"
    fill_in "Rename folder", with: "Clients"
    click_on "Rename"
    assert_selector "h1", text: "Clients"

    open_menu "Folder actions for Clients"
    accept_question("Delete the folder Clients? Its projects stay, out of any folder.") { click_on "Delete folder" }
    assert_text "Its projects are still here."
    assert_no_selector ".folder-card"
    assert_selector "#projects", text: "Alpha Build"
  end

  test "the profile and folder pages fit a phone with long words" do
    @pat.update_columns(name: "Pat #{WORD}", title: WORD, location: WORD, status: WORD)
    @pat.avatar.attach(io: file_fixture("photo.png").open, filename: "pat.png")
    folder = ProjectFolder.make(by: @pat, name: "Folder #{WORD}")
    projects(:alpha).update_columns(name: "Alpha #{WORD}", project_folder_id: folder.id)
    ProjectFolder.make(by: @pat, name: "Empty #{WORD}")

    page.current_window.resize_to(360, 740)
    sign_in @pat
    [ profile_path, projects_path, projects_path(folder: folder.id), edit_project_path(projects(:alpha)) ].each do |path|
      visit path
      assert_selector "body"
      widths = page.evaluate_script("[document.documentElement.scrollWidth, window.innerWidth]")
      assert_operator widths[0], :<=, widths[1], "#{path} scrolls sideways on a phone"
    end
  end
end
