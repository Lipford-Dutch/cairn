require "application_system_test_case"

# The [[ link prompt in Lexxy and quick-create actions in the command palette.
class LinksAndPaletteTest < ApplicationSystemTestCase
  setup do
    @pat = members(:person)
    @project = projects(:alpha)
  end

  test "typing [[ in the editor offers project items, filters as you type, and inserts a working link" do
    target_doc = Note.write(project: @project, by: @pat, title: "Timber truss spec", body: "<p>2x6 spruce</p>")
    sign_in @pat
    visit project_card_path(@project, cards(:frame_walls))

    within(".comment-form") do
      editor = find("lexxy-editor")
      type_in editor, "See [["
      assert_selector ".lexxy-prompt-menu--visible [role=option]", text: "Timber truss spec"
      type_in editor, "timber truss"
      within(".lexxy-prompt-menu--visible") do
        assert_selector "[role=option]", count: 1
        assert_selector "[role=option][aria-selected]", text: "Timber truss spec"
      end
      type_in editor, :enter
      assert_no_selector ".lexxy-prompt-menu--visible"
      click_on "Post"
    end

    assert_selector ".comment__body a.backlink-chip[href='#{project_note_path(@project, target_doc)}']", text: "Timber truss spec"
  end

  test "command palette quick-creates a card and a to-do and opens new doc and calendar" do
    other = Project.start(by: @pat, name: "Zeta Shed")
    other.pin!(by: @pat)
    sign_in @pat

    # On Alpha Build, New card puts Alpha Build first, lets you pick the board, and creates the card.
    visit project_path(@project)
    find("[data-command-palette-open]").click
    assert_selector "dialog.command-palette[open]"
    choose_action "New card"

    assert_selector ".command-palette__step-title", text: "New card · Choose a project"
    options = all("dialog.command-palette [role=option]")
    assert_includes options.first.text, "Alpha Build"
    assert_includes options.first.text, "Current project"
    options.first.click

    assert_selector ".command-palette__step-title", text: "New card · Alpha Build · Choose a board"
    find("dialog.command-palette [role=option]", text: "Build Board").click

    assert_selector ".command-palette__step-title", text: "New card · Alpha Build · Build Board"
    fill_in "Card title", with: "Hang the front door"
    click_on "Add card"

    assert_text "Hang the front door"
    assert_current_path project_board_path(@project, boards(:alpha_board))

    # New to-do creates a to-do in the chosen project and list.
    find("[data-command-palette-open]").click
    assert_selector "dialog.command-palette[open]"
    choose_action "New to-do"
    assert_selector ".command-palette__step-title", text: "New to-do · Choose a project"
    find("dialog.command-palette [role=option]", text: "Alpha Build").click
    assert_selector ".command-palette__step-title", text: "New to-do · Alpha Build · Choose a to-do list"
    find("dialog.command-palette [role=option]", text: "Punch list").click
    assert_selector ".command-palette__step-title", text: "New to-do · Alpha Build · Punch list"
    fill_in "To-do", with: "Buy door hinges"
    click_on "Add to-do"
    assert_no_selector "dialog.command-palette[open]"
    visit project_todo_list_path(@project, todo_lists(:punch))
    assert_text "Buy door hinges"

    # New doc opens the new-doc form in the project's Docs & Files.
    find("[data-command-palette-open]").click
    assert_selector "dialog.command-palette[open]"
    choose_action "New doc"
    assert_selector ".command-palette__step-title", text: "New doc · Choose a project"
    find("dialog.command-palette [role=option]", text: "Alpha Build").click
    assert_current_path new_project_note_path(@project)
    assert_selector "h1", text: "New doc"

    # Calendar is offered as a place in the palette.
    find("[data-command-palette-open]").click
    assert_selector "dialog.command-palette[open]"
    choose_action "Calendar"
    assert_current_path calendar_path
  end

  %i[hover press].each do |gesture|
    test "Calendar stays under the pointer when matches arrive during a #{gesture}" do
      sign_in @pat
      visit new_project_note_path(@project)
      find("[data-command-palette-open]").click
      option = find("dialog.command-palette [href='#{calendar_path}']")
      # Hold the filtered request until the pointer reaches the original link.
      page.execute_script(<<~JS)
        const frame = document.querySelector("#command_palette_results")
        const ready = () => document.body.dataset.matches = "ready"
        frame.addEventListener("turbo:before-frame-render", event => {
          if (event.defaultPrevented) ready()
          else frame.addEventListener("turbo:frame-render", ready, { once: true })
        }, { once: true })
        frame.addEventListener("turbo:before-fetch-request", event => {
          event.preventDefault()
          window.sendQuery = event.detail.resume
          document.body.dataset.matches = "waiting"
        }, { once: true })
      JS
      fill_in "command-palette-q", with: "calendar"
      # Hovering can start a separate Turbo prefetch for Calendar.
      assert_selector "body[data-matches=waiting]"
      action = page.driver.browser.action.move_to(option.native, duration: 0)
      action.pointer_down(:left) if gesture == :press
      action.perform
      page.execute_script("window.sendQuery()")
      assert_selector "body[data-matches=ready]"
      if gesture == :press
        page.driver.browser.action.release.perform
      else
        page.driver.browser.action.click.perform
      end
      assert_current_path calendar_path
    end
  end

  test "Enter opens the match for the query just typed" do
    sign_in @pat
    find("[data-command-palette-open]").click
    assert_selector "dialog.command-palette [role=option]", text: "New card"
    find("#command-palette-q").send_keys("calendar", :enter)
    assert_current_path calendar_path
  end

  private
    def choose_action(title)
      query = title.downcase
      fill_in "command-palette-q", with: query
      # All four actions are also in the unfiltered suggestions.
      assert_selector "dialog.command-palette [role=option]", text: "Search everything for “#{query}”"
      find("dialog.command-palette [role=option]", text: title).click
    end
end
