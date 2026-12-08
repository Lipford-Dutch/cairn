require "test_helper"

class CalendarFeedTest < ActiveSupport::TestCase
  setup do
    @alpha = projects(:alpha)
    @beta = projects(:beta)
    @pat = members(:person)
    @quinn = members(:other)
  end

  test "issues a hashed token without storing plaintext and authenticates in constant time" do
    feed, token = CalendarFeed.issue!(member: @pat, project: @alpha)

    assert token.start_with?(CalendarFeed::PREFIX)
    assert_equal CalendarFeed.digest_of(token), feed.digest
    assert_not_equal token, feed.digest
    assert_equal feed, CalendarFeed.authenticate(token)
    assert_nil CalendarFeed.authenticate("cairncal_wrongtoken")
    assert_nil CalendarFeed.authenticate("")
  end

  test "rotating revokes the previous active feed and manual revoke invalidates token" do
    first_feed, first_token = CalendarFeed.issue!(member: @pat)
    second_feed, second_token = CalendarFeed.issue!(member: @pat)

    assert first_feed.reload.revoked?
    assert_nil CalendarFeed.authenticate(first_token)
    assert_equal second_feed, CalendarFeed.authenticate(second_token)

    second_feed.revoke!(by: @pat)
    assert_nil CalendarFeed.authenticate(second_token)
  end

  test "rejects feeds for removed members or members who lost project access" do
    _feed, token = CalendarFeed.issue!(member: @pat, project: @alpha)
    assert CalendarFeed.authenticate(token)

    @alpha.memberships.find_by!(member: @pat).destroy!
    assert_nil CalendarFeed.authenticate(token)

    _global_feed, global_token = CalendarFeed.issue!(member: @pat)
    @pat.remove!(by: members(:owner))
    assert_nil CalendarFeed.authenticate(global_token)
  end

  test "renders valid RFC 5545 VCALENDAR with events, RRULE, due dates, and strict access isolation" do
    CalendarEvent.schedule(
      project: @alpha, by: @pat, title: "Weekly sync, team; notes",
      starts_at: Time.zone.local(2026, 12, 10, 15, 0),
      ends_at: Time.zone.local(2026, 12, 10, 16, 0),
      location: "Room A, Floor 2",
      url: "https://example.com/sync",
      recurrence_rule: "weekly",
      recurrence_until: Date.new(2027, 1, 31),
      description: "<p>Bring updates</p>"
    )
    CalendarEvent.schedule(
      project: @alpha, by: @pat, title: "Holiday",
      starts_at: Time.zone.local(2026, 12, 25, 0, 0),
      ends_at: Time.zone.local(2026, 12, 25, 23, 59),
      all_day: true
    )
    CalendarEvent.schedule(
      project: @beta, by: @quinn, title: "Beta Private Event",
      starts_at: Time.zone.local(2026, 12, 10, 12, 0),
      ends_at: Time.zone.local(2026, 12, 10, 13, 0)
    )

    board = boards(:alpha_board)
    Card.create!(board: board, column: board.columns.first, created_by: @pat, title: "ICS Card", due_on: Date.new(2026, 12, 15), position: 97)
    list = TodoList.start(project: @alpha, by: @pat, name: "ICS List")
    list.add_todo(by: @pat, title: "ICS Todo", due_on: Date.new(2026, 12, 16))

    feed, _token = CalendarFeed.issue!(member: @pat)
    ics = feed.to_ics

    assert_includes ics, "BEGIN:VCALENDAR\r\n"
    assert_includes ics, "VERSION:2.0\r\n"
    assert_includes ics, "PRODID:-//Cairn//Calendar//EN\r\n"
    assert_includes ics, "END:VCALENDAR\r\n"
    assert_includes ics, "SUMMARY:Weekly sync\\, team\\; notes\r\n"
    assert_includes ics, "RRULE:FREQ=WEEKLY;UNTIL=20270131T235959Z\r\n"
    assert_includes ics, "DTSTART;VALUE=DATE:20261225\r\n"
    assert_includes ics, "DTEND;VALUE=DATE:20261226\r\n"
    assert_includes ics, "SUMMARY:[Card] ICS Card\r\n"
    assert_includes ics, "SUMMARY:[To-do] ICS Todo\r\n"
    assert_not_includes ics, "Beta Private Event"

    # Every physical line respects the 75-octet RFC 5545 limit
    ics.split("\r\n").each do |line|
      assert_operator line.bytesize, :<=, 75, "Line exceeded 75 octets: #{line.inspect}"
    end
  end
end
