require "test_helper"

# Calendar::Ics in a zone with summer time: every time it writes is the right
# moment in UTC, or a local time naming a zone the file defines.
class Calendar::IcsTimeZoneTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @zone = Time.zone
    Time.zone = "America/New_York"
  end

  teardown { Time.zone = @zone }

  def schedule(title, from, to, **rest)
    CalendarEvent.schedule(project: projects(:alpha), by: @pat, title: title, starts_at: from, ends_at: to, **rest)
      .tap { |event| assert event.persisted?, event.errors.full_messages.to_sentence }
  end

  def ics
    CalendarFeed.issue!(member: @pat).first.to_ics
  end

  test "an event once is written in UTC, not local time marked Z" do
    schedule("Once", "2026-12-10T15:00", "2026-12-10T16:00")
    assert_includes ics, "DTSTART:20261210T200000Z\r\nDTEND:20261210T210000Z\r\n"
    assert_not_includes ics, "VTIMEZONE"
  end

  test "an all-day event keeps its own date" do
    schedule("Holiday", "2026-12-25T00:00", "2026-12-25T00:00", all_day: true)
    assert_includes ics, "DTSTART;VALUE=DATE:20261225\r\nDTEND;VALUE=DATE:20261226\r\n"
  end

  test "a repeating event keeps its local time across the clock change, with the zone defined" do
    schedule("Standup", "2026-10-05T09:00", "2026-10-05T09:15", recurrence_rule: "weekly", recurrence_until: Date.new(2026, 12, 31))
    text = ics
    assert_includes text, "DTSTART;TZID=America/New_York:20261005T090000\r\nDTEND;TZID=America/New_York:20261005T091500\r\n"
    # The whole of 31 December in New York, in UTC as RFC 5545 asks.
    assert_includes text, "RRULE:FREQ=WEEKLY;UNTIL=20270101T045959Z\r\n"

    zone = text[/BEGIN:VTIMEZONE.*END:VTIMEZONE/m]
    assert_includes zone, "TZID:America/New_York\r\n"
    assert_match(/BEGIN:STANDARD\r\nDTSTART:20261101T020000\r\n(RDATE:\d{8}T\d{6}\r\n)+TZOFFSETFROM:-0400\r\nTZOFFSETTO:-0500\r\nTZNAME:EST\r\nEND:STANDARD/, zone)
    assert_match(/BEGIN:DAYLIGHT\r\nDTSTART:20270314T020000\r\n(RDATE:\d{8}T\d{6}\r\n)+TZOFFSETFROM:-0500\r\nTZOFFSETTO:-0400\r\nTZNAME:EDT\r\nEND:DAYLIGHT/, zone)
    assert_operator text.index("END:VTIMEZONE"), :<, text.index("BEGIN:VEVENT")
  end

  test "a zone that never changes its clocks is defined too" do
    Time.zone = "Asia/Kolkata"
    schedule("Standup", "2026-10-05T09:00", "2026-10-05T09:15", recurrence_rule: "daily")
    text = ics
    assert_includes text, "DTSTART;TZID=Asia/Kolkata:20261005T090000\r\n"
    assert_includes text, "BEGIN:STANDARD\r\nDTSTART:20261005T090000\r\nTZOFFSETFROM:+0530\r\nTZOFFSETTO:+0530\r\nTZNAME:IST\r\nEND:STANDARD"
  end

  test "in UTC a repeating event stays in UTC" do
    Time.zone = "UTC"
    schedule("Standup", "2026-10-05T09:00", "2026-10-05T09:15", recurrence_rule: "weekly")
    assert_includes ics, "DTSTART:20261005T090000Z\r\n"
    assert_not_includes ics, "VTIMEZONE"
  end

  test "a repeating all-day event stays on one day when the clocks change" do
    event = schedule("Rota", "2027-03-01T00:00", "2027-03-01T00:00", all_day: true, recurrence_rule: "daily")
    event.occurrences_between(Date.new(2027, 3, 1), Date.new(2027, 3, 20)).each do |occurrence|
      assert_equal occurrence.start_date, occurrence.end_date
    end
  end
end
