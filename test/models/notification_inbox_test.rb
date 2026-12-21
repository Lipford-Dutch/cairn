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
    title = subject.is_a?(Comment) ? subject.commentable.title : subject.title
    Notification.create!(member: member, actor: actor, subject: subject, kind: kind, title: title,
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

  test "unread_count costs a fixed, small number of queries at 1 and at 100 unread" do
    card = cards(:frame_walls)
    first_comment = card.comment(by: @pat, body: "<p>First</p>")
    notify(@sam, first_comment, kind: "commented")

    count_queries = ->(&block) do
      queries = 0
      callback = ->(_name, _start, _finish, _id, payload) do
        queries += 1 unless payload[:cached] || payload[:name] == "SCHEMA"
      end
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record", &block)
      queries
    end

    queries_at_1 = count_queries.call { assert_equal 1, Notification.unread_count(@sam) }

    99.times do |i|
      comment = card.comment(by: @pat, body: "<p>Update #{i}</p>")
      notify(@sam, comment, kind: "commented")
    end

    queries_at_100 = count_queries.call { assert_equal 100, Notification.unread_count(@sam) }
    assert_operator queries_at_100, :<=, queries_at_1 + 2, "expected fixed query count (1 unread=#{queries_at_1}, 100 unread=#{queries_at_100})"
    assert_operator queries_at_100, :<=, 12
  end

  test "new message posts use the posted kind, not mentioned, and are on by default" do
    message = Message.write(project: projects(:alpha), by: @pat, title: "Weekly update", body: "<p>Hello</p>", notify_member_ids: [ @sam.id ])
    perform_enqueued_jobs

    notice = @sam.notifications.sole
    assert_equal "posted", notice.kind
    assert_empty Notification::Inbox.new(@sam, filter: "mentions").notifications
    assert_equal [ notice ], Notification::Inbox.new(@sam).notifications

    pref = @sam.notification_preference("posted")
    assert pref.push
    assert pref.email
  end

  test "inbox groups notifications by item, shows project, and pages past 100" do
    card = cards(:frame_walls)
    c1 = card.comment(by: @pat, body: "<p>One</p>")
    c2 = card.comment(by: @pat, body: "<p>Two</p>")
    n1 = notify(@sam, card, kind: "assigned")
    n2 = notify(@sam, c1, kind: "commented")
    n3 = notify(@sam, c2, kind: "commented")

    entries = Notification::Inbox.new(@sam).entries
    assert_equal 1, entries.size
    entry = entries.sole
    assert_equal n3, entry.latest
    assert_equal 3, entry.count
    assert_equal projects(:alpha), entry.project
    assert entry.unread?
    assert_equal [ n3, n2, n1 ], entry.notifications

    # Paging past 100
    102.times { |i| notify(@sam, todos(:nails), kind: "commented") }
    page1 = Notification::Inbox.new(@sam)
    assert_equal 100, page1.notifications.size
    assert_not_nil page1.older

    page2 = Notification::Inbox.new(@sam, before: page1.older)
    assert_equal 5, page2.notifications.size
    assert_nil page2.older
  end

  test "trashed items are excluded from the inbox and unread count" do
    card = cards(:frame_walls)
    comment = card.comment(by: @pat, body: "<p>Ping</p>")
    notify(@sam, card)
    notify(@sam, comment, kind: "commented")
    assert_equal 2, Notification.unread_count(@sam)

    card.trash!(by: @pat)
    assert_equal 0, Notification.unread_count(@sam)
    assert_empty Notification::Inbox.new(@sam).notifications
    assert_empty Notification::Inbox.new(@sam).entries
  end
end
