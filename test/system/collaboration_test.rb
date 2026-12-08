require "application_system_test_case"

class CollaborationTest < ApplicationSystemTestCase
  test "voting on a card shows progress on the card and summary on the board tile" do
    sign_in members(:person)
    card = cards(:frame_walls)
    visit project_card_path(projects(:alpha), card)

    assert_no_selector ".vote-panel"
    find(".page-heading .menu__toggle").click
    find(".menu__vote > summary").click
    click_on "Start vote"
    assert_selector ".vote-panel__progress", text: "0 of 2 approved"

    fill_in "Optional note (e.g. ship after tests pass)", with: "Looks ready to frame"
    click_on "Approve"
    assert_selector ".vote-panel__progress", text: "1 of 2 approved"
    assert_selector ".vote-panel__ballot", text: "Looks ready to frame"

    visit project_board_path(projects(:alpha), boards(:alpha_board))
    within("##{dom_id(card)}") do
      assert_selector ".vote-summary", text: "Vote 1/2"
    end
  end

  test "adding reactions on a message and toggling subscribe/mute on a card" do
    sign_in members(:person)
    message = messages(:kickoff)
    visit project_message_path(projects(:alpha), message)

    within("##{dom_id(message, :reactions)}") do
      find(".reactions-picker__trigger").click
      click_on "🚀"
      assert_selector ".reactions-bar__btn--active", text: "🚀"
      assert_selector ".reactions-bar__count", text: "1"
    end

    card = cards(:frame_walls)
    visit project_card_path(projects(:alpha), card)
    within("##{dom_id(card, :subscription)}") do
      assert_button "Subscribed"
      click_button "Subscribed"
      assert_button "Muted"
    end
  end

  test "creating and attaching a label on a card and filtering messages by category" do
    sign_in members(:person)
    card = cards(:frame_walls)
    visit project_card_path(projects(:alpha), card)

    within("##{dom_id(card, :label_picker)}") do
      find(".label-picker__trigger").click
      fill_in "new_label_name", with: "Priority"
      select "Coral", from: "new_label_color"
      click_on "Create & add"
    end

    within("##{dom_id(card, :labels)}") do
      assert_selector ".card-label--coral", text: "Priority"
    end

    visit new_project_message_path(projects(:alpha))
    fill_in "Title", with: "Roof decision"
    select "Decision", from: "Category"
    fill_in_rich_textarea "Body", with: "Standing seam metal."
    click_on "Post message"

    assert_selector ".byline__notified", text: /Notified \d+ (person|people)/

    visit project_messages_path(projects(:alpha))
    within(".category-filter") { click_on "Decision" }
    assert_link "Roof decision"
  end
end
