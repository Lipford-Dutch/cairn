require "application_system_test_case"

# Browser checks for the trustworthy inbox package (P4): read-on-open,
# grouped rows with project and count, More paging, New message settings row,
# Notify when published above Post with Everyone/No one, comment edit/delete
# in Activity, and trashed items in Activity.
class InboxTest < ApplicationSystemTestCase
  setup do
    @pat = members(:person)
    @sam = members(:teammate)
    @alpha = projects(:alpha)
    @card = cards(:frame_walls)
  end

  test "grouped inbox rows show project and count, opening clears all, and opening an item directly clears its badge" do
    c1 = @card.comment(by: @pat, body: "<p>First update</p>")
    c2 = @card.comment(by: @pat, body: "<p>Second update</p>")
    Notification.create!(member: @sam, actor: @pat, subject: @card, kind: "assigned",
      title: @card.title, body: "Pat Person assigned this card to you", path: project_card_path(@alpha, @card))
    Notification.create!(member: @sam, actor: @pat, subject: c1, kind: "commented",
      title: @card.title, body: "Pat Person commented: First update", path: project_card_path(@alpha, @card, anchor: dom_id(c1)))
    Notification.create!(member: @sam, actor: @pat, subject: c2, kind: "commented",
      title: @card.title, body: "Pat Person commented: Second update", path: project_card_path(@alpha, @card, anchor: dom_id(c2)))

    sign_in @sam
    assert_selector ".inbox-bell .inbox-count", text: "3"

    visit inbox_path
    assert_selector "#inbox-list .inbox-item", count: 1
    within("#inbox-list .inbox-item") do
      assert_selector ".inbox-item__count", text: "3"
      assert_selector ".inbox-item__project", text: "Alpha Build"
      assert_text "Pat Person commented: Second update"
      click_on @card.title
    end

    assert_current_path project_card_path(@alpha, @card)
    assert_no_selector ".inbox-bell .inbox-count", visible: true
    assert_empty @sam.notifications.unread

    # Direct open of an item without going through the inbox clears its notifications.
    todo = todos(:nails)
    Notification.create!(member: @sam, actor: @pat, subject: todo, kind: "assigned",
      title: todo.title, body: "Pat Person assigned this to-do to you", path: project_todo_path(@alpha, todo))
    visit project_path(@alpha)
    assert_selector ".inbox-bell .inbox-count", text: "1"

    visit project_todo_path(@alpha, todo)
    assert_no_selector ".inbox-bell .inbox-count", visible: true
    assert_empty @sam.notifications.unread
  end

  test "inbox More link reaches past the first 100 notifications" do
    102.times do |i|
      Notification.create!(member: @sam, actor: @pat, subject: @card, kind: "commented",
        title: @card.title, body: "Update #{i}", path: project_card_path(@alpha, @card))
    end

    sign_in @sam
    visit inbox_path
    assert_link "More"
    click_on "More"
    assert_selector "#inbox-list .inbox-item", count: 1
    assert_no_link "More"
  end

  test "message form places Notify when published above Post with Everyone, No one and a live count" do
    sign_in @pat
    visit new_project_message_path(@alpha)

    assert_selector ".notify-picker__legend", text: "Notify when published"
    assert_selector ".notify-picker__count", text: /\A\d+ (person|people) will be told\z/

    picker_bottom = page.evaluate_script("document.querySelector('.notify-picker').getBoundingClientRect().bottom")
    post_top = page.evaluate_script("document.querySelector('.composer__footer input[type=submit].button:not(.button--secondary)').getBoundingClientRect().top")
    assert_operator picker_bottom, :<=, post_top + 1, "Notify when published must sit above the Post button"

    within(".notify-picker") do
      click_on "No one"
      assert_selector ".notify-picker__count", text: "No one will be told"
      assert_no_selector "input[type=checkbox]:checked"

      click_on "Everyone"
      assert_selector ".notify-picker__count", text: /\A\d+ (person|people) will be told\z/
      assert_selector "input[type=checkbox]:checked"

      click_on "No one"
    end

    fill_in "Title", with: "Quiet announcement"
    fill_in_rich_textarea "Body", with: "No pings sent."
    click_on "Post message"
    assert_text "Message posted."
    assert_no_selector ".byline__notified"
  end

  test "notification settings includes New message on by default" do
    sign_in @sam
    visit notification_settings_path
    assert_selector "th", text: "A new message is posted"
    assert_checked_field "preferences_posted_push"
    assert_checked_field "preferences_posted_email"
  end

  test "editing and deleting a comment updates Activity, and trashed items show without a link" do
    comment = @card.comment(by: @pat, body: "<p>Secret hunter2</p>")
    sign_in @pat

    visit project_activity_path(@alpha)
    assert_text "Secret hunter2"

    assert comment.revise(by: @pat, body: "<p>Clean update</p>")
    visit project_activity_path(@alpha)
    assert_text "Clean update"
    assert_no_text "Secret hunter2"

    comment.remove(by: @pat)
    visit project_activity_path(@alpha)
    assert_no_text "Clean update"

    @card.trash!(by: @pat)
    visit project_activity_path(@alpha)
    assert_selector ".event__item--trashed", text: @card.title
    assert_no_selector ".event a.event__item", text: @card.title
    assert_text "(in trash)"
  end
end
