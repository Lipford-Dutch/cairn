require "application_system_test_case"

class VaultTest < ApplicationSystemTestCase
  def open_new_menu(choice)
    find("details.vault-new > summary").click
    within("details.vault-new[open]") { click_on choice }
  end

  def item_titles
    all("#vault-items .vault-item__title").map(&:text)
  end

  test "folders, a multi-file upload, a link, grid and list, and the filter" do
    sign_in members(:person)
    click_on "Alpha Build"
    within("#project-vault") { click_on "Docs & Files" }
    assert_selector "h1", text: "Docs & Files"

    open_new_menu "New folder"
    fill_in "Name", with: "Drawings"
    click_on "Create folder"
    assert_text "Folder made."
    within("#vault-folders") { click_on "Drawings" }
    assert_selector "h1", text: "Drawings"

    open_new_menu "Upload files"
    attach_file "files", [ file_fixture("photo.png").to_s, file_fixture("notes.txt").to_s ], make_visible: true
    assert_selector ".vault-upload__chosen li", count: 2
    click_on "Upload"
    assert_text "Uploaded 2 files."
    assert_selector "#vault-items .vault-item--file", count: 2
    assert_selector "#vault-items img.vault-item__image"
    assert_selector "#vault-items .vault-item__badge", text: "TXT"

    open_new_menu "Add link"
    fill_in "Address", with: "javascript:alert(document.cookie)"
    fill_in "Title", with: "Sneaky"
    click_on "Create link"
    assert_selector ".form-errors", text: "http:// or https://"
    fill_in "Address", with: "https://example.com/atlas"
    fill_in "Title", with: "Survey atlas"
    click_on "Create link"
    assert_text "Link added."
    assert_selector "#vault-items .vault-item--link", text: "Survey atlas"

    assert_selector ".vault[data-vault-view=grid]"
    click_on "List"
    assert_selector ".vault[data-vault-view=list]"
    assert_selector "#vault-items .vault-item__icon", visible: true, minimum: 3
    visit current_path
    assert_selector ".vault[data-vault-view=list]"

    find("input[aria-label='Filter docs and files']").fill_in with: "atlas"
    assert_selector "#vault-items .vault-item", visible: true, count: 1
    find("input[aria-label='Filter docs and files']").fill_in with: "nothing like this"
    assert_text "Nothing matches the filter."

    click_on "Grid"
    assert_selector ".vault[data-vault-view=grid]"
  end

  %w[network http].each do |failure|
    test "restore Vault order after a #{failure} save failure" do
      sign_in members(:person)
      visit project_vault_path(projects(:alpha))
      original = item_titles
      execute_script(<<~JS, failure)
        const failure = arguments[0]
        const fetch = window.fetch
        window.fetch = (url, options) => {
          if (options?.method !== "PATCH") return fetch(url, options)
          window.fetch = fetch
          if (failure === "network") return Promise.reject(new TypeError("Failed to fetch"))
          return Promise.resolve(new Response(null, { status: 422 }))
        }
      JS

      find_button("Move How-to").send_keys(:arrow_up)
      assert_selector "[role=alert]", text: "Could not save the new order."
      assert_equal original, item_titles
      assert_empty browser_console_log.select { |entry| entry.message.include?("Uncaught") }
    end
  end

  test "reorder docs with the keyboard, and move one into a folder" do
    project = projects(:alpha)
    Folder.make(project: project, by: members(:person), name: "Archive")
    sign_in members(:person)
    visit project_vault_path(project)
    assert_equal [ "Spec", "Decisions", "How-to", "Pat draft note" ], item_titles

    find_button("Move How-to").send_keys(:arrow_up)
    assert_selector "#vault-items li:nth-child(2) .vault-item__title", text: "How-to"
    visit current_path
    assert_equal [ "Spec", "How-to", "Decisions", "Pat draft note" ], item_titles

    find("#vault-items .vault-item", text: "Spec").hover
    open_menu "Actions for Spec"
    within("details[open]") do
      select "Archive", from: "Move to"
      click_on "Move"
    end
    assert_text "Moved Spec."
    assert_selector "h1", text: "Archive"
    assert_equal [ "Spec" ], item_titles
  end

  test "a doc's history shows what changed and restores a version" do
    sign_in members(:person)
    visit new_project_note_path(projects(:alpha))
    fill_in "Title", with: "Slab spec"
    fill_in_rich_textarea "Body", with: "Four inch slab."
    click_on "Create doc"
    assert_text "Doc saved."

    click_on "Edit"
    fill_in_rich_textarea "Body", with: "Six inch slab."
    click_on "Save"
    assert_selector ".writing__body", text: "Six inch slab."

    click_on "History (1)"
    assert_selector "#note-versions li", count: 2
    click_on "Version from"
    assert_selector ".note-diff__line--removed", text: "Four inch slab."
    assert_selector ".note-diff__line--added", text: "Six inch slab."
    accept_question("Restore this version? The current version is kept in the history.") { click_on "Restore this version" }
    assert_text "Restored the version"
    assert_selector ".writing__body", text: "Four inch slab."
    assert_selector "a.writing__history-link", text: "History (2)"
  end

  test "files and links offer one delete, doc previews are readable, and link tiles are compact" do
    project = projects(:alpha)
    pat = members(:person)
    notes(:spec).revise(by: pat, body: "<p>Use <code>M12</code> anchors, see the caption.</p>")
    link = ProjectLink.add(project: project, by: pat, url: "https://example.com/specs", title: "Supplier specs")
    file = upload_to_project(project, "notes.txt", by: pat)
    sign_in pat

    visit project_vault_path(project)
    smallest = page.evaluate_script(<<~JS)
      Math.min(...[ ...document.querySelectorAll(".vault-item__preview *") ].map((e) => parseFloat(getComputedStyle(e).fontSize)))
    JS
    assert_operator smallest, :>=, 13
    link_height = find("##{ActionView::RecordIdentifier.dom_id(link)} .vault-item__thumb").evaluate_script("this.getBoundingClientRect().height")
    doc_height = find("##{ActionView::RecordIdentifier.dom_id(notes(:spec))} .vault-item__thumb").evaluate_script("this.getBoundingClientRect().height")
    assert_operator link_height, :<, doc_height / 2

    [ project_project_file_path(project, file), project_project_link_path(project, link) ].each do |path|
      visit path
      open_menu
      within("details[open]") do
        assert_selector ".menu__item", text: "Move to trash"
        assert_no_selector ".menu__item", text: /Delete/
      end
    end
    accept_question("Move Supplier specs to trash? It can be restored for 30 days.") { within("details[open]") { click_on "Move to trash" } }
    assert_text "Moved to trash"
    assert link.reload.trashed?
  end
end
