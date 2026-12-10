module Cairn
  module Work
    # How many connectors may wait at once in this server process. A wait
    # holds one Puma thread, so two wait by default, of Puma's five.
    # CAIRN_CONNECTOR_WAITS sets it, but at least one of RAILS_MAX_THREADS is
    # always left for pages, whatever it says.
    #
    # When the server is told to stop (SIGTERM, see config/puma.rb), waits end
    # at their next pass, within a second, so a stop is not held up by a
    # connector's 25-second wait.
    module Waiting
      DEFAULT = 2

      def self.slots(env = ENV)
        most = [ Integer(env.fetch("RAILS_MAX_THREADS", 5)) - 1, 1 ].max
        Integer(env.fetch("CAIRN_CONNECTOR_WAITS", DEFAULT)).clamp(0, most)
      end

      SLOTS = slots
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
