require "test_helper"

class CalendarEventTest < ActiveSupport::TestCase
  setup do
    @project = projects(:alpha)
    @pat = members(:person)
    @sam = members(:teammate)
    @quinn = members(:other)
  end

  test "schedules, revises, and removes an event with attendees and description" do
    event = CalendarEvent.schedule(
      project: @project,
      by: @pat,
      title: "Sprint kickoff",
      starts_at: Time.zone.local(2026, 12, 10, 10, 0),
      ends_at: Time.zone.local(2026, 12, 10, 11, 0),
      location: "Studio room",
      url: "https://meet.example.com/kickoff",
      description: "<p>Agenda for the week</p>",
      attendee_ids: [ @pat.id, @sam.id ]
    )

    assert event.persisted?
    assert_equal [ @pat.id, @sam.id ].sort, event.attendees.ids.sort
    assert_includes event.description.to_plain_text, "Agenda for the week"

    assert event.revise(by: @sam, title: "Updated kickoff", attendee_ids: [ @sam.id ])
    assert_equal "Updated kickoff", event.reload.title
    assert_equal [ @sam.id ], event.attendees.ids

    event.remove(by: @pat)
    assert_not CalendarEvent.exists?(event.id)
  end

  test "people added as attendees are told, once, and see it under Mine" do
    sam = members(:teammate)
    event = nil
    assert_difference -> { Notification.where(member: sam, subject_type: "CalendarEvent").count } do
      event = CalendarEvent.schedule(project: @project, by: @pat, title: "Inspection",
        starts_at: Time.zone.local(2026, 12, 10, 9), ends_at: Time.zone.local(2026, 12, 10, 10), attendee_ids: [ @pat.id, sam.id ])
    end
    assert_equal "Pat Person added you to this event", Notification.where(member: sam).last.body
    assert_equal 0, Notification.where(member: @pat, subject: event).count, "not the one who added them"

    assert_no_difference -> { Notification.where(member: sam).count } do
      event.revise(by: @pat, title: "Inspection, moved", attendee_ids: [ @pat.id, sam.id ])
    end
    event.revise(by: @pat, attendee_ids: [ @pat.id ])
    assert_difference -> { Notification.where(member: sam).count } do
      event.revise(by: sam, attendee_ids: [ @pat.id, sam.id ]) # sam adds themself: not told
      event.revise(by: @pat, attendee_ids: [ @pat.id ])
      event.revise(by: @pat, attendee_ids: [ @pat.id, sam.id ])
    end

    mine = Calendar::Grid.new(sam, start_date: Date.new(2026, 12, 6), filter: "mine")
    assert_includes mine.items_on(Date.new(2026, 12, 10)).map(&:record), event
    other = CalendarEvent.schedule(project: @project, by: @pat, title: "Not Sam's",
      starts_at: Time.zone.local(2026, 12, 10, 11), ends_at: Time.zone.local(2026, 12, 10, 12))
    assert_not_includes Calendar::Grid.new(sam, start_date: Date.new(2026, 12, 6), filter: "mine").items_on(Date.new(2026, 12, 10)).map(&:record), other
  end

  test "validates url scheme is http or https only" do
    base = {
      project: @project,
      by: @pat,
      title: "Link check",
      starts_at: Time.zone.local(2026, 12, 10, 10, 0),
      ends_at: Time.zone.local(2026, 12, 10, 11, 0)
    }

    %w[ javascript:alert(1) data:text/html,<script> ftp://files.example.com mailto:a@b.com not-a-url ].each do |bad_url|
      event = CalendarEvent.schedule(**base, url: bad_url)
      assert_not event.persisted?, "expected #{bad_url} to be rejected"
      assert_includes event.errors[:url].join, "http://"
    end

    %w[ http://example.com/meet https://example.com/meet?id=1 ].each do |good_url|
      event = CalendarEvent.schedule(**base, url: good_url)
      assert event.persisted?, "expected #{good_url} to be accepted"
    end
  end

  test "rejects ends_at before starts_at and non-project attendees" do
    event = CalendarEvent.schedule(
      project: @project,
      by: @pat,
      title: "Backwards",
      starts_at: Time.zone.local(2026, 12, 10, 12, 0),
      ends_at: Time.zone.local(2026, 12, 10, 11, 0)
    )
    assert_not event.persisted?
    assert_predicate event.errors[:ends_at], :any?

    off_project = CalendarEvent.schedule(
      project: @project,
      by: @pat,
      title: "Wrong attendee",
      starts_at: Time.zone.local(2026, 12, 10, 10, 0),
      ends_at: Time.zone.local(2026, 12, 10, 11, 0),
      attendee_ids: [ @quinn.id ]
    )
    assert_not off_project.persisted?
    assert_predicate off_project.errors[:attendees], :any?
  end

  test "enforces Access on schedule, revise, and remove" do
    assert_raises(NotAllowed) do
      CalendarEvent.schedule(
        project: @project,
        by: @quinn,
        title: "Unauthorized",
        starts_at: Time.zone.local(2026, 12, 10, 10, 0),
        ends_at: Time.zone.local(2026, 12, 10, 11, 0)
      )
    end

    assert_raises(NotAllowed) do
      CalendarEvent.schedule(
        project: projects(:archived),
        by: @pat,
        title: "Archived",
        starts_at: Time.zone.local(2026, 12, 10, 10, 0),
        ends_at: Time.zone.local(2026, 12, 10, 11, 0)
      )
    end
  end

  test "expands single, multi-day, daily, weekly, biweekly, monthly, and yearly recurrences" do
    multi = CalendarEvent.schedule(
      project: @project, by: @pat, title: "Offsite",
      starts_at: Time.zone.local(2026, 12, 10, 9, 0),
      ends_at: Time.zone.local(2026, 12, 12, 17, 0)
    )
    occs = multi.occurrences_between(Date.new(2026, 12, 1), Date.new(2026, 12, 31))
    assert_equal 1, occs.size
    assert_equal Date.new(2026, 12, 10), occs.first.start_date
    assert_equal Date.new(2026, 12, 12), occs.first.end_date

    daily = CalendarEvent.schedule(
      project: @project, by: @pat, title: "Standup",
      starts_at: Time.zone.local(2026, 12, 1, 9, 0),
      ends_at: Time.zone.local(2026, 12, 1, 9, 15),
      recurrence_rule: "daily",
      recurrence_until: Date.new(2026, 12, 4)
    )
    assert_equal (Date.new(2026, 12, 1)..Date.new(2026, 12, 4)).to_a,
      daily.occurrences_between(Date.new(2026, 12, 1), Date.new(2026, 12, 10)).map(&:start_date)

    biweekly = CalendarEvent.schedule(
      project: @project, by: @pat, title: "Retro",
      starts_at: Time.zone.local(2026, 12, 2, 14, 0),
      ends_at: Time.zone.local(2026, 12, 2, 15, 0),
      recurrence_rule: "biweekly"
    )
    assert_equal [ Date.new(2026, 12, 2), Date.new(2026, 12, 16), Date.new(2026, 12, 30) ],
      biweekly.occurrences_between(Date.new(2026, 12, 1), Date.new(2026, 12, 31)).map(&:start_date)

    monthly = CalendarEvent.schedule(
      project: @project, by: @pat, title: "Month end",
      starts_at: Time.zone.local(2027, 1, 31, 10, 0),
      ends_at: Time.zone.local(2027, 1, 31, 11, 0),
      recurrence_rule: "monthly"
    )
    assert_equal [ Date.new(2027, 1, 31), Date.new(2027, 2, 28), Date.new(2027, 3, 31) ],
      monthly.occurrences_between(Date.new(2027, 1, 1), Date.new(2027, 3, 31)).map(&:start_date)

    yearly = CalendarEvent.schedule(
      project: @project, by: @pat, title: "Renewal",
      starts_at: Time.zone.local(2026, 12, 15, 10, 0),
      ends_at: Time.zone.local(2026, 12, 15, 11, 0),
      recurrence_rule: "yearly"
    )
    assert_equal [ Date.new(2026, 12, 15), Date.new(2027, 12, 15) ],
      yearly.occurrences_between(Date.new(2026, 12, 1), Date.new(2028, 1, 1)).map(&:start_date)
  end

  test "supports comments, reactions, subscriptions, and search" do
    event = CalendarEvent.schedule(
      project: @project,
      by: @pat,
      title: "Granite review",
      starts_at: Time.zone.local(2026, 12, 14, 15, 0),
      ends_at: Time.zone.local(2026, 12, 14, 16, 0),
      description: "<p>Check quartz samples</p>"
    )

    comment = event.comment(by: @sam, body: "<p>Looks great</p>")
    assert comment.persisted?

    assert_equal :added, Reaction.toggle(reactable: event, by: @sam, emoji: "👍")
    assert_equal 1, event.reaction_groups(for_member: @sam).size

    assert event.subscribed_by?(@pat)
    Subscription.toggle(subscribable: event, by: @sam, subscribed: true)
    assert event.subscribed_by?(@sam)

    hits = Search.new(@pat, "granite", kind: "calendar_event").results
    assert_equal [ event ], hits.map(&:record)
    assert_empty Search.new(@quinn, "granite").results
  end

  test "refuses dates outside 1970 to 2100" do
    base = { project: @project, by: @pat, title: "Typo", starts_at: Time.zone.local(2026, 12, 10, 10, 0), ends_at: Time.zone.local(2026, 12, 10, 11, 0) }
    assert CalendarEvent.schedule(**base).persisted?

    { ends_at: Time.zone.local(20266, 12, 10, 11, 0), starts_at: Time.zone.local(202, 12, 10, 10, 0), recurrence_until: Date.new(20266, 12, 10) }.each do |field, value|
      event = CalendarEvent.schedule(**base, recurrence_rule: "weekly", field => value)
      assert_not event.persisted?, field
      assert_includes event.errors[field].join, "between 1970 and 2100"
    end
    assert CalendarEvent.schedule(**base, starts_at: Time.zone.local(2100, 12, 31, 10, 0), ends_at: Time.zone.local(2100, 12, 31, 23, 0)).persisted?
  end

  test "refuses an event longer than five years" do
    base = { project: @project, by: @pat, title: "Long", starts_at: Time.zone.local(2026, 12, 10, 10, 0) }
    assert CalendarEvent.schedule(**base, ends_at: Time.zone.local(2031, 12, 10, 10, 0)).persisted?

    event = CalendarEvent.schedule(**base, ends_at: Time.zone.local(2031, 12, 10, 10, 1))
    assert_not event.persisted?
    assert_includes event.errors[:ends_at].join, "5 years"
  end

  test "refuses a repeating event that outlasts its own repeat" do
    base = { project: @project, by: @pat, title: "Overlap", starts_at: Time.zone.local(2026, 12, 10, 10, 0) }
    event = CalendarEvent.schedule(**base, ends_at: Time.zone.local(2028, 12, 10, 10, 0), recurrence_rule: "daily")
    assert_not event.persisted?
    assert_includes event.errors[:ends_at].join, "before it repeats"

    assert CalendarEvent.schedule(**base, ends_at: Time.zone.local(2026, 12, 11, 10, 0), recurrence_rule: "daily").persisted?
    assert CalendarEvent.schedule(**base, ends_at: Time.zone.local(2026, 12, 10, 12, 0), all_day: true, recurrence_rule: "daily").persisted?
  end
end
