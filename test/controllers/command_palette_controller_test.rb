require "test_helper"

# The command palette on the web (v0.2): the results frame the dialog loads,
# and the plain page behind it.
class CommandPaletteControllerTest < ActionDispatch::IntegrationTest
  setup do
    @pat = members(:person)
    sign_in_as @pat
  end

  test "the results frame lists matches as options" do
    get command_palette_path(q: "build"), headers: { "Turbo-Frame" => "command_palette_results" }
    assert_response :success
    assert_select "turbo-frame#command_palette_results [role=listbox]" do
      assert_select "a[role=option][href=?]", project_path(projects(:alpha)), text: /Alpha Build/
      assert_select "a[role=option][href=?]", project_board_path(projects(:alpha), boards(:alpha_board)), text: /Build Board/
      assert_select "a[role=option][aria-selected=true]", 1
    end
  end

  # Browsers code such letters; what lies between may not.
  test "letters that arrive uncoded are found, and named as a browser writes them" do
    get command_palette_path, env: { "QUERY_STRING" => "q=Zo\xC3\xAB".b }
    assert_response :success
    assert_select "a[role=option]", text: /Search everything for “Zoë”/
    assert_select "turbo-frame[data-answers='/jump?q=Zo%C3%AB'] [data-results-for='/jump?q=Zo%C3%AB']"
  end

  test "what is not text at all is a bad request, and a null character is left out" do
    [ "q=Zo\xC3".b, "q=Zo%C3" ].each do |query|
      get command_palette_path, env: { "QUERY_STRING" => query }
      assert_response :bad_request
    end
    get command_palette_path(q: "bui\0ld")
    assert_select "a[role=option]", text: /Build Board/
  end

  test "with nothing typed it offers the quick actions and create actions" do
    get command_palette_path
    assert_response :success
    [ "New card", "New to-do", "New doc", "New message", "Start a project", "What is next",
      "My assignments", "Calendar", "My bookmarks", "My notes", "Notifications" ].each do |title|
      assert_select "a[role=option]", text: /#{title}/
    end
  end

  test "quick-create steps render project pickers, board/list pickers and inline forms" do
    alpha = projects(:alpha)
    get command_palette_path(create: "doc", project_id: alpha.id), headers: { "Turbo-Frame" => "command_palette_results" }
    assert_response :success
    assert_select ".command-palette__step-title", text: "New doc · Choose a project"
    assert_select "a[role=option][href=?]", new_project_note_path(alpha), text: /Alpha Build/

    get command_palette_path(create: "card", project_id: alpha.id, target_project_id: alpha.id, board_id: boards(:alpha_board).id),
      headers: { "Turbo-Frame" => "command_palette_results" }
    assert_response :success
    assert_select "form[action=?]", project_column_cards_path(alpha, columns(:alpha_todo))
    assert_select "input[name='card[title]']"

    get command_palette_path(create: "todo", project_id: alpha.id, target_project_id: alpha.id, todo_list_id: todo_lists(:punch).id),
      headers: { "Turbo-Frame" => "command_palette_results" }
    assert_response :success
    assert_select "form[action=?]", project_todo_list_todos_path(alpha, todo_lists(:punch))
    assert_select "input[name='todo[title]']"
  end

  test "every page signed in has the palette, its trigger, the theme toggle and the dock" do
    get projects_path
    assert_select "dialog.command-palette input#command-palette-q[role=combobox]"
    assert_select "a.header-tools__jump[href=?][aria-keyshortcuts]", command_palette_path
    assert_select "header button.theme-toggle[aria-label^='Theme:']"
    assert_select ".dock details#account-menu"
    # Mentions is the inbox's filter, and
    # My notes and Bookmarks are in the account menu.
    assert_equal %w[ Projects Next Mine Calendar Agents Activity ], css_select("nav.dock__nav a").map { |link| link.text.squish }
    assert_select "#account-menu a", text: "My notes"
    assert_select "#account-menu a", text: "Bookmarks"
    assert_select "#account-menu a", text: "Mentions", count: 0
    assert_select "nav.dock__nav a[aria-current=page]", "Projects"
    assert_select ".dock button[aria-label='Keyboard shortcuts']"
  end

  test "signed out, the palette asks for sign-in and the sign-in page has no tools" do
    sign_out
    get command_palette_path(q: "alpha")
    assert_redirected_to new_session_path
    get new_session_path
    assert_select ".header-tools", 0
    assert_select ".dock", 0
  end
end
