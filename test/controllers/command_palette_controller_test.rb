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

  test "with nothing typed it offers the quick actions" do
    get command_palette_path
    assert_response :success
    %w[ Start\ a\ project What\ is\ next My\ assignments My\ bookmarks My\ notes Notifications ].each do |title|
      assert_select "a[role=option]", text: /#{title}/
    end
  end

  test "every page signed in has the palette, its trigger, the theme toggle and the dock" do
    get projects_path
    assert_select "dialog.command-palette input#command-palette-q[role=combobox]"
    assert_select "a.header-tools__jump[href=?][aria-keyshortcuts]", command_palette_path
    assert_select "header button.theme-toggle[aria-label^='Theme:']"
    assert_select ".dock details#account-menu"
    assert_select "nav.dock__nav a", 7
    assert_select "nav.dock__nav a", text: "Activity"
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
