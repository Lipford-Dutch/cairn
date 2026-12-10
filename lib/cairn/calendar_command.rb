# `bin/cairn calendar rezone --from ZONE [--apply]`: for an install whose time
# zone has been set or changed (CAIRN_TIME_ZONE). Events already saved are
# moments, worked out from what was typed in the old zone; this moves each to
# the same date and time by the clock in the new one, so 10:00 is 10:00 again
# and an all-day event is on its own day. Without --apply it only lists what
# would change. The zone last applied is kept with the data, so the same move
# is not made twice.
module Cairn
  class CalendarCommand
    USAGE = <<~TEXT
      Usage:
        bin/cairn calendar rezone --from ZONE [--apply]

      After setting CAIRN_TIME_ZONE, moves saved events to the same date and time
      by the clock in the new zone. ZONE is the old one: UTC if it was never set.
      Without --apply, only shows what would move.
    TEXT
    RECORD = "cairn_calendar_zone".freeze

    def initialize(argv, stdout: $stdout, stderr: $stderr)
      @argv, @stdout, @stderr = argv.dup, stdout, stderr
    end

    # Returns the exit status.
    def run
      apply = @argv.delete("--apply")
      return usage_error unless @argv.size == 3 && @argv.first(2) == %w[ rezone --from ]

      from = ActiveSupport::TimeZone[@argv.last]
      return refuse("#{@argv.last} is not a time zone, such as UTC or America/New_York") unless from
      return refuse("Cairn's time zone is already #{here}; set CAIRN_TIME_ZONE first") if from.tzinfo.identifier == here
      return refuse("Events have already been moved to #{here}") if record[RECORD] == here

      CalendarEvent.transaction do
        CalendarEvent.order(:id).each { |event| rezone(event, from, apply) }
        record[RECORD] = here if apply
      end
      @stdout.puts apply ? "Moved to #{here}" : "Nothing changed yet. Add --apply to move these to #{here}; back up first."
      0
    end

    private
      def rezone(event, from, apply)
        starts_at, ends_at = [ event.starts_at, event.ends_at ].map { |time| same_clock(time, from) }
        @stdout.puts "#{event.title}: #{stamp(event.starts_at)} becomes #{stamp(starts_at)}"
        event.update_columns(starts_at: starts_at, ends_at: ends_at, updated_at: Time.current) if apply
      end

      def same_clock(time, from)
        old = time.in_time_zone(from)
        Time.zone.local(old.year, old.month, old.day, old.hour, old.min, old.sec + old.subsec)
      end

      def stamp(time)
        time.in_time_zone.strftime("%Y-%m-%d %H:%M")
      end

      def here
        Time.zone.tzinfo.identifier
      end

      # Rails' own small table of facts about the database.
      def record
        ActiveRecord::Base.connection_pool.internal_metadata
      end

      def refuse(message)
        @stderr.puts message
        1
      end

      def usage_error
        @stderr.puts USAGE
        2
      end
  end
end
