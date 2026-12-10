# Cairn's time zone as an RFC 5545 VTIMEZONE, for the times in Calendar::Ics
# that name it: every clock change from the first such time until YEARS_AHEAD
# from now, listed by date (RDATE) rather than as a rule.
class Calendar::IcsTimeZone
  YEARS_AHEAD = 10
  UTC_NAMES = %w[ UTC Etc/UTC Etc/UCT Etc/Universal Etc/Zulu Etc/GMT GMT ].freeze

  # Is Cairn's zone anything but UTC, in which times are simply written as Z?
  def self.needed?
    UTC_NAMES.exclude?(id)
  end

  def self.id
    Time.zone.tzinfo.identifier
  end

  def initialize(from:)
    @zone = Time.zone.tzinfo
    @from = [ from.utc.to_time, Time.utc(CalendarEvent::YEARS.first) ].max
  end

  def lines
    [ "BEGIN:VTIMEZONE", "TZID:#{self.class.id}", *opening, *changes, "END:VTIMEZONE" ]
  end

  private
    # The offset in force at the start, before the first change.
    def opening
      offset = @zone.period_for_utc(@from).offset
      observance(offset, offset, [ @zone.utc_to_local(@from) ])
    end

    def changes
      upcoming = @zone.transitions_up_to([ @from, Time.current.utc.to_time ].max + YEARS_AHEAD.years, @from)
      upcoming.group_by { |change| [ change.previous_offset, change.offset ] }.flat_map do |(before, after), list|
        observance(before, after, list.map(&:local_end_at))
      end
    end

    # Starts are local times by the clock being left, as RFC 5545 has it.
    def observance(before, after, starts)
      kind = after.dst? ? "DAYLIGHT" : "STANDARD"
      first, *rest = starts.map { |time| time.strftime("%Y%m%dT%H%M%S") }
      [ "BEGIN:#{kind}", "DTSTART:#{first}", *rest.map { |start| "RDATE:#{start}" },
        "TZOFFSETFROM:#{utc_offset(before)}", "TZOFFSETTO:#{utc_offset(after)}", "TZNAME:#{after.abbreviation}", "END:#{kind}" ]
    end

    def utc_offset(offset)
      seconds = offset.observed_utc_offset
      format("%s%02d%02d", seconds.negative? ? "-" : "+", *(seconds.abs / 60).divmod(60))
    end
end
