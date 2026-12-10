require "test_helper"

# bin/cairn calendar rezone, run in-process.
class CairnCalendarCommandTest < ActiveSupport::TestCase
  setup do
    @zone = Time.zone
    Time.zone = "UTC"
    @meeting = schedule("Meeting", "2026-07-10T10:00", "2026-07-10T11:00")
    @holiday = schedule("Holiday", "2026-12-25", "2026-12-25", all_day: true)
    Time.zone = "America/New_York"
  end

  teardown { Time.zone = @zone }

  def schedule(title, from, to, **rest)
    CalendarEvent.schedule(project: projects(:alpha), by: members(:person), title: title, starts_at: from, ends_at: to, **rest)
  end

  def calendar(*argv)
    out, err = StringIO.new, StringIO.new
    status = Cairn::CalendarCommand.new(argv, stdout: out, stderr: err).run
    [ status, out.string, err.string ]
  end

  # Found again, not reloaded: a record keeps the zone it was typed in.
  def saved(event)
    CalendarEvent.find(event.id)
  end

  test "without --apply it says what would move and moves nothing" do
    status, out, = calendar("rezone", "--from", "UTC")
    assert_equal 0, status
    assert_includes out, "Meeting: 2026-07-10 06:00 becomes 2026-07-10 10:00"
    assert_equal Time.utc(2026, 7, 10, 10), saved(@meeting).starts_at
  end

  test "--apply puts events back at their own date and time, once" do
    status, out, = calendar("rezone", "--from", "UTC", "--apply")
    assert_equal 0, status, out
    assert_equal Time.utc(2026, 7, 10, 14), saved(@meeting).starts_at
    assert_equal Time.utc(2026, 7, 10, 15), saved(@meeting).ends_at
    assert_equal [ Date.new(2026, 12, 25) ] * 2, [ saved(@holiday).starts_at.to_date, saved(@holiday).ends_at.to_date ]

    status, _, err = calendar("rezone", "--from", "UTC", "--apply")
    assert_equal 1, status
    assert_includes err, "already been moved"
    assert_equal Time.utc(2026, 7, 10, 14), saved(@meeting).starts_at

    Time.zone = "Europe/Paris"
    assert_equal 0, calendar("rezone", "--from", "America/New_York", "--apply").first
    assert_equal Time.utc(2026, 7, 10, 8), saved(@meeting).starts_at
  end

  test "refuses a zone that is not one, or is already Cairn's, and prints usage otherwise" do
    assert_equal 1, calendar("rezone", "--from", "Mars/Olympus").first
    assert_equal 1, calendar("rezone", "--from", "America/New_York").first
    [ [], %w[ rezone ], %w[ rezone --from ], %w[ rezone --from UTC extra ] ].each do |argv|
      status, _, err = calendar(*argv)
      assert_equal 2, status
      assert_match(/Usage:/, err)
    end
  end
end
