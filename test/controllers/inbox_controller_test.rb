require "test_helper"

# The inbox on the web (v0.2): the list with its filters, the bell's frame,
# opening a notification and marking everything read.
class InboxControllerTest < ActionDispatch::IntegrationTest
  setup do
    @pat = members(:person)
    @sam = members(:teammate)
    @card = cards(:frame_walls)
    sign_in_as @sam
  end

  def notify(member, subject, kind: "assigned")
    Notification.create!(member: member, actor: @pat, subject: subject, kind: kind, title: subject.title,
      body: "Pat Person assigned this to you", path: "/projects/#{subject.project.id}/cards/#{subject.id}")
  end

  test "the inbox lists the member's notifications, unread marked, and the header counts them" do
    notify(@sam, @card)
    notify(@sam, cards(:hang_doors)).mark_read!
    get inbox_path
    assert_response :success
    assert_select "#inbox-list .inbox-item", 2
    assert_select "#inbox-list .inbox-item--unread", 1
    assert_select ".inbox-bell .inbox-count[data-count='1']"
    assert_select ".mobile-nav .inbox-count[data-count='1']"
    assert_select "turbo-cable-stream-source", 1
  end

  test "the filters narrow the list" do
    notify(@sam, @card)
    notify(@sam, cards(:hang_doors), kind: "mentioned")
    get inbox_path(filter: "mentions")
    assert_select "#inbox-list .inbox-item", 1
    assert_select ".inbox-filters a[aria-current=true]", "Mentions"
    get inbox_path(filter: "agents")
    assert_select "#inbox-list", 0
    assert_select "p.muted", "Nothing here yet."
  end

  test "the bell's frame shows the newest" do
    notify(@sam, @card)
    get inbox_path, headers: { "Turbo-Frame" => "inbox_popover" }
    assert_select "turbo-frame#inbox_popover .inbox-item", 1
    assert_select "header", 0
  end

  test "opening a notification marks it read and goes to its item" do
    notification = notify(@sam, @card)
    patch read_inbox_path(notification)
    assert_redirected_to project_card_path(projects(:alpha), @card)
    assert notification.reload.read?
  end

  test "marking all read" do
    2.times { notify(@sam, @card) }
    post read_all_inbox_path
    assert_redirected_to inbox_path
    assert_empty @sam.notifications.unread
  end
end
