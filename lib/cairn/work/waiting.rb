module Cairn
  module Work
    # How many connectors may wait at once in this server process. A wait
    # holds one Puma thread, so the default leaves one thread for pages:
    # RAILS_MAX_THREADS (3 by default) less one. CAIRN_CONNECTOR_WAITS sets it.
    #
    # When the server is told to stop (SIGTERM, see config/puma.rb), waits end
    # at their next pass, within a second, so a stop is not held up by a
    # connector's 25-second wait.
    module Waiting
      SLOTS = Integer(ENV.fetch("CAIRN_CONNECTOR_WAITS") { [ Integer(ENV.fetch("RAILS_MAX_THREADS", 3)) - 1, 1 ].max })
      SEMAPHORE = Concurrent::Semaphore.new(SLOTS)

      @stopping = false

      # Only sets a flag, so it is safe to call from a signal handler.
      def self.stop!
        @stopping = true
      end

      def self.stopping?
        @stopping
      end

      # Puma's own TERM handler stays; this one marks waits to end first.
      def self.end_waits_on_term
        previous = Signal.trap("TERM") do
          stop!
          previous.respond_to?(:call) ? previous.call : raise(SignalException, "TERM")
        end
      end

      # Yields true holding a slot, or false when none is free.
      def self.hold
        return yield(false) unless SEMAPHORE.try_acquire

        begin
          yield(true)
        ensure
          SEMAPHORE.release
        end
      end
    end
  end
end
