require "application_system_test_case"

class MessagesTest < ApplicationSystemTestCase
  test "post, edit and pin a message" do
    sign_in members(:person)
    click_on "Alpha Build"
    within("#project-messages") { click_on "New message" }

    fill_in "Title", with: "Crane on Thursday"
    fill_in_rich_textarea "Body", with: "Keep the lot clear from 7."
    click_on "Post message"
    assert_text "Message posted."
    assert_selector "h1", text: "Crane on Thursday"
    assert_selector ".writing__body", text: "Keep the lot clear from 7."
    assert_selector ".byline", text: "By Pat Person"

    click_on "Edit"
    fill_in "Title", with: "Crane on Friday"
    fill_in_rich_textarea "Body", with: "Moved a day. Keep the lot clear from 7."
    click_on "Save changes"
    assert_text "Message saved."
    assert_selector "h1", text: "Crane on Friday"
    assert_selector ".writing__body", text: "Moved a day."
    assert_selector ".byline__edited", text: "Last edited by Pat Person"

    click_on "Pin to the top"
    assert_text "Message pinned."
    click_on "Messages", match: :first
    within("#pinned-messages") { assert_link "Crane on Friday" }
    assert_no_selector "#messages a", text: "Crane on Friday"
  end

  test "a draft is the author's alone until published" do
    sign_in members(:person)
    visit new_project_message_path(projects(:alpha))
    fill_in "Title", with: "Half an idea"
    fill_in_rich_textarea "Body", with: "Not ready."
    click_on "Save as draft"
    assert_text "Draft saved. Only you can see it."
    assert_selector ".badge--draft"
    assert_no_button "Pin to the top"
    sign_out

    sign_in members(:teammate)
    visit project_messages_path(projects(:alpha))
    assert_no_text "Half an idea"
    sign_out

    sign_in members(:person)
    visit project_messages_path(projects(:alpha))
    within("#message-drafts") { click_on "Half an idea" }
    assert_selector "h1", text: "Half an idea"
    click_on "Edit"
    click_on "Publish"
    assert_text "Message saved."
    assert_no_selector ".badge--draft"
  end
end
