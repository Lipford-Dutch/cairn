require "test_helper"

# The in-app inbox (v0.2): every notification lands in it, unread until read,
# filtered, narrowed to what Access still lets the member see, and its count
# broadcast to the member's own stream.
class NotificationInboxTest < ActiveSupport::TestCase
  include ActionCable::TestHelper
  include Turbo::Streams::StreamName

  setup do
    @pat = members(:person)
    @sam = members(:teammate)
  end

  def notify(member, subject, kind: "assigned", actor: @pat)
    Notification.create!(member: member, actor: actor, subject: subject, kind: kind, title: subject.title,
      body: "Something happened", path: "/projects/#{subject.project.id}")
  end

  test "a notice lands in the inbox even when the member hears about it nowhere else" do
    NotificationPreference.choose(@sam, "assigned" => { "push" => "0", "email" => "0" })
    perform_enqueued_jobs { cards(:frame_walls).revise(by: @pat, assignee_ids: [ @sam.id ]) }

    notification = @sam.notifications.sole
    assert_equal "assigned", notification.kind
    assert_not notification.read?
    assert_not notification.email_pending
    assert_equal 1, Notification.unread_count(@sam)
  end

  test "reading one and reading all" do
    first = notify(@sam, cards(:frame_walls))
    second = notify(@sam, todos(:nails))
    mine = notify(@pat, cards(:hang_doors), actor: @sam)

    first.mark_read!
    assert first.reload.read?
    assert_equal [ second ], @sam.notifications.unread.to_a
    Notification.mark_all_read!(@sam)
    assert_empty @sam.notifications.unread
    assert_not mine.reload.read?, "only the member's own are marked"
  end

  test "the count and the list leave out what the member can no longer see" do
    notify(@sam, cards(:frame_walls))
    notify(@sam, notes(:spec))
    assert_equal 2, Notification.unread_count(@sam)

    memberships(:sam_on_alpha).destroy
    assert_equal 0, Notification.unread_count(@sam)
    assert_empty Notification::Inbox.new(@sam).notifications
  end

  test "a notification on a deleted item is left out" do
    notification = notify(@sam, cards(:frame_walls))
    notification.update_columns(subject_id: 0)
    assert_empty Notification::Inbox.new(@sam).notifications
  end

  test "filters: all, mentions and agents" do
    agent = members(:pats_agent)
    assigned = notify(@sam, cards(:frame_walls))
    mentioned = notify(@sam, cards(:hang_doors), kind: "mentioned")
    by_agent = notify(@sam, cards(:pour_footing), kind: "commented", actor: agent)
    work = notify(@sam, todos(:nails), kind: "work", actor: nil)

    assert_equal [ work, by_agent, mentioned, assigned ], Notification::Inbox.new(@sam).notifications
    assert_equal [ mentioned ], Notification::Inbox.new(@sam, filter: "mentions").notifications
    assert_equal [ work, by_agent ], Notification::Inbox.new(@sam, filter: "agents").notifications
    assert_equal "all", Notification::Inbox.new(@sam, filter: "anything").filter
    assert_equal "all", Notification::Inbox.new(@sam, filter: [ "agents" ]).filter
  end

  test "a new notification and reading broadcast the count to the member's stream" do
    stream = stream_name_from(Notification.stream(@sam))
    assert_broadcasts(stream, 1) { @notification = notify(@sam, cards(:frame_walls)) }
    assert_includes JSON.parse(broadcasts(stream).last), %(data-count="1")
    assert_includes JSON.parse(broadcasts(stream).last), %(targets=".inbox-count")

    assert_broadcasts(stream, 1) { @notification.mark_read! }
    assert_includes JSON.parse(broadcasts(stream).last), %(data-count="0")
    assert_no_broadcasts(stream_name_from(Notification.stream(@pat))) { Notification.mark_all_read!(@sam) }
  end

  test "a path that leaves Cairn is never followed" do
    notification = notify(@sam, cards(:frame_walls))
    notification.update_columns(path: "//evil.example/x")
    assert_equal "/", notification.safe_path
    notification.update_columns(path: "https://evil.example/x")
    assert_equal "/", notification.safe_path
  end
end
