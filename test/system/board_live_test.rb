require "application_system_test_case"

# Two people on one board: what one does appears for the other without a reload.
class BoardLiveTest < ApplicationSystemTestCase
  include ActionView::RecordIdentifier

  setup do
    @project = projects(:alpha)
    @board = boards(:alpha_board)
  end

  def titles_in(name)
    find(".board-column", text: name) { |section| section.find("h2").text == name }.all(".card-tile__title").map(&:text)
  end

  test "a move, a new card and an edit in one session appear in the other" do
    sign_in members(:person)
    visit project_board_path(@project, @board)
    assert_selector ".card-tile", text: "Frame the walls"

    using_session(:owner) do
      sign_in members(:owner)
      visit project_board_path(@project, @board)
      find_button("Move Frame the walls").send_keys(:arrow_right)
      assert_selector "[aria-live]", text: "Moved Frame the walls to Doing", visible: :all
    end

    assert_selector ".board-column:nth-of-type(2) .card-tile", text: "Frame the walls", wait: 10
    assert_equal [ "Hang the doors" ], titles_in("To do")
    assert_equal [ "Frame the walls", "Pour the footing" ], titles_in("Doing")

    using_session(:owner) do
      within(find(".board-column", text: "Done") { |s| s.find("h2").text == "Done" }) do
        find("summary", text: "+ Add card").click
        fill_in "New card in Done", with: "Order the windows"
        click_on "Add card"
      end
      assert_selector ".card-tile", text: "Order the windows"
      cards(:hang_doors).revise(by: members(:owner), title: "Hang the front door")
    end

    assert_selector ".card-tile", text: "Order the windows", wait: 10
    assert_selector ".card-tile", text: "Hang the front door", wait: 10
  end

  test "open details menus and inline add inputs stay open across live morph refreshes" do
    sign_in members(:person)
    visit project_board_path(@project, @board)
    assert_selector ".card-tile", text: "Frame the walls"

    within(find(".board-column", text: "To do") { |s| s.find("h2").text == "To do" }) do
      find("summary", text: "+ Add card").click
      fill_in "New card in To do", with: "Draft card in progress"
    end
    find("#account-menu summary").click
    assert_selector "#account-menu[open]"

    using_session(:owner) do
      sign_in members(:owner)
      visit project_board_path(@project, @board)
      cards(:hang_doors).revise(by: members(:owner), title: "Hang the porch door")
    end

    assert_selector ".card-tile", text: "Hang the porch door", wait: 10
    assert_selector "#account-menu[open]"
    within(find(".board-column", text: "To do") { |s| s.find("h2").text == "To do" }) do
      assert_selector "details.column-add[open]"
      assert_equal "Draft card in progress", find_field("New card in To do").value
    end
  end

  test "a change by someone else keeps an open drawer, its typed comment, collapsed columns and the filter" do
    cards(:hang_doors).revise(by: members(:person), on_hold: true)
    cards(:frame_walls).revise(by: members(:person), on_hold: true)
    sign_in members(:person)
    visit project_board_path(@project, @board)
    assert_selector ".card-tile", text: "Frame the walls"

    click_on "Collapse Done"
    assert_selector ".board-column--collapsed", count: 1
    click_on "On hold"
    assert_no_selector ".card-tile", text: "Pour the footing"
    click_on "Frame the walls"
    editor = find("#card-drawer lexxy-editor")
    type_in editor, "Half a thought"
    assert_includes editor_value(editor), "Half a thought"

    using_session(:owner) do
      sign_in members(:owner)
      visit project_board_path(@project, @board)
      find_button("Move Pour the footing").send_keys(:arrow_right)
      assert_selector "[aria-live]", text: "Moved Pour the footing to Done", visible: :all
    end

    # The card arrives in the collapsed Done column, and the filter still hides it.
    assert_selector "##{dom_id(columns(:alpha_done))} .card-tile", text: "Pour the footing", visible: :all, wait: 10
    assert_no_selector ".card-tile", text: "Pour the footing"
    assert_equal [ "Frame the walls", "Hang the doors" ], all(".card-tile__title").map(&:text)
    assert_selector "button[aria-pressed='true']", text: "On hold"
    assert_equal "1", Rack::Utils.parse_query(URI(page.current_url).query)["hold"]

    assert_selector "#card-drawer h1", text: "Frame the walls"
    assert_includes editor_value(find("#card-drawer lexxy-editor")), "Half a thought"
    assert_selector ".board-column--collapsed", count: 1
    assert_selector ".board-column--collapsed h2", text: "Done", visible: :all
  end
end
