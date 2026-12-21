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

  test "grouped rows show project and count, opening clears all, and More reaches past 100" do
    c1 = @card.comment(by: @pat, body: "<p>First comment</p>")
    c2 = @card.comment(by: @pat, body: "<p>Latest comment</p>")
    n1 = notify(@sam, @card)
    n2 = Notification.create!(member: @sam, actor: @pat, subject: c1, kind: "commented", title: @card.title,
      body: "Pat Person commented: First comment", path: project_card_path(projects(:alpha), @card, anchor: dom_id(c1)))
    n3 = Notification.create!(member: @sam, actor: @pat, subject: c2, kind: "commented", title: @card.title,
      body: "Pat Person commented: Latest comment", path: project_card_path(projects(:alpha), @card, anchor: dom_id(c2)))

    get inbox_path
    assert_response :success
    assert_select "#inbox-list .inbox-item", 1
    assert_select ".inbox-item__count", text: "3"
    assert_select ".inbox-item__project", text: "Alpha Build"
    assert_select ".inbox-item__body", text: "Pat Person commented: Latest comment"

    patch read_inbox_path(n3)
    assert_redirected_to project_card_path(projects(:alpha), @card, anchor: dom_id(c2))
    assert n1.reload.read?
    assert n2.reload.read?
    assert n3.reload.read?

    101.times { notify(@sam, cards(:hang_doors)) }
    get inbox_path
    assert_select "a", text: "More"
    more_href = css_select(".inbox-more a").first["href"]
    get more_href
    assert_response :success
    assert_select "#inbox-list .inbox-item", minimum: 1
  end

  test "opening any item marks that member's unread notifications about it read" do
    alpha = projects(:alpha)
    event = CalendarEvent.schedule(project: alpha, by: @pat, title: "Site walk", starts_at: 1.day.from_now, ends_at: 1.day.from_now + 1.hour)
    check_in = check_ins(:weekly_alpha)
    file = ProjectFile.upload(project: alpha, by: @pat, files: [ fixture_file_upload("photo.png", "image/png") ]).first
    link = ProjectLink.add(project: alpha, by: @pat, title: "Docs", url: "https://example.test/docs")

    items = [
      [ @card, project_card_path(alpha, @card) ],
      [ todos(:nails), project_todo_path(alpha, todos(:nails)) ],
      [ messages(:kickoff), project_message_path(alpha, messages(:kickoff)) ],
      [ notes(:spec), project_note_path(alpha, notes(:spec)) ],
      [ event, project_calendar_event_path(alpha, event) ],
      [ check_in, project_check_in_path(alpha, check_in) ],
      [ file, project_project_file_path(alpha, file) ],
      [ link, project_project_link_path(alpha, link) ]
    ]

    items.each do |item, path|
      notice = Notification.create!(member: @sam, actor: @pat, subject: item, kind: "mentioned",
        title: item.try(:title) || item.question, body: "Look here", path: path)
      other = Notification.create!(member: @pat, actor: @sam, subject: item, kind: "mentioned",
        title: item.try(:title) || item.question, body: "Other member", path: path)

      get path
      assert_response :success, "opening #{item.class.name}"
      assert notice.reload.read?, "expected #{item.class.name} notification to be marked read on open"
      assert_not other.reload.read?, "must not mark another member's notification read"
      assert_select ".inbox-bell .inbox-count[data-count='0']"
    end
  end

  test "activity shows a trashed item's title without a link, marked (in trash)" do
    card = cards(:frame_walls)
    card.comment(by: @pat, body: "<p>Before trash</p>")
    card.trash!(by: @pat)

    get project_activity_path(projects(:alpha))
    assert_response :success
    assert_select ".event__item--trashed", text: card.title
    assert_select ".event a.event__item", text: card.title, count: 0
    assert_select ".event", text: /\(in trash\)/
  end
end
