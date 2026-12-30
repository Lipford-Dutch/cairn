require "application_system_test_case"

class WorkflowToolsTest < ApplicationSystemTestCase
  include ActionView::RecordIdentifier

  setup do
    @alpha = projects(:alpha)
    @punch = todo_lists(:punch)
    sign_in members(:person)
  end

  test "add a group to a list and a to-do inside it, then delete the group" do
    visit project_todo_list_path(@alpha, @punch)
    find("summary", text: "+ Add a group").click
    fill_in "Group name", with: "Kitchen"
    click_on "Add group"
    assert_selector "h3", text: "Kitchen"
    group = @punch.todo_groups.sole

    within "##{dom_id(group)}" do
      fill_in "Add a to-do to Kitchen", with: "Hang cabinets\n"
      assert_selector ".todo__title", text: "Hang cabinets"
    end

    open_menu "Group options for Kitchen"
    accept_question("Delete the group Kitchen? Its to-dos stay on the list, ungrouped.") { click_on "Delete group" }
    assert_no_selector "h3", text: "Kitchen"
    within "##{dom_id(@punch, :todos)}" do
      assert_selector ".todo__title", text: "Hang cabinets"
    end
  end

  test "select to-dos and mark them done from the bulk bar" do
    visit project_todo_list_path(@alpha, @punch)
    assert_no_selector "#todos-bulk-form", visible: true
    click_on "Select"
    check "Select Buy nails"
    check "Select Fit the trim"
    within "#todos-bulk-form" do
      assert_text "2 selected"
      click_on "Mark done"
    end
    assert_text "2 to-dos updated."
    assert todos(:nails).reload.completed?
    assert todos(:trim).reload.completed?
    assert_not todos(:paint).reload.completed?
  end

  test "clearing the selection hides the bar and the checkboxes" do
    visit project_todo_list_path(@alpha, @punch)
    click_on "Select"
    check "Select Buy nails"
    assert_selector "#todos-bulk-form", visible: true
    within("#todos-bulk-form") { click_on "Clear" }
    assert_no_selector "#todos-bulk-form", visible: true
    assert_no_selector ".bulk-select__box", visible: true
  end

  test "select cards on a board and move them together" do
    visit project_board_path(@alpha, boards(:alpha_board))
    click_on "Select"
    check "Select Frame the walls"
    check "Select Hang the doors"
    within "#cards-bulk-form" do
      assert_text "2 selected"
      select "Doing", from: "Move to column"
      click_on "Move"
    end
    assert_text "2 cards updated."
    within "##{dom_id(columns(:alpha_doing))}" do
      assert_selector ".card-tile", text: "Frame the walls"
      assert_selector ".card-tile", text: "Hang the doors"
    end
  end

  test "put a card on hold and set it to repeat from its rail" do
    card = cards(:frame_walls)
    visit project_card_path(@alpha, card)
    select "Repeats weekly", from: "Repeats"
    assert_selector "#card-recurrence option[selected]", text: "Repeats weekly", visible: :all
    check "Put on hold"
    assert_selector ".hold-form--on"
    fill_in "Reason", with: "Waiting on lumber"
    click_on "Save reason"
    assert_field "Reason", with: "Waiting on lumber"

    visit project_board_path(@alpha, boards(:alpha_board))
    within "##{dom_id(card)}" do
      assert_selector ".hold-note", text: "On hold"
    end
  end

  test "move a to-do to another list from its menu" do
    visit project_todo_path(@alpha, todos(:nails))
    open_menu
    click_on "Move or duplicate"
    select "Later", from: "Destination list"
    click_on "Move or duplicate"
    assert_text "To-do moved."
    assert_equal todo_lists(:later), todos(:nails).reload.todo_list
  end
end
