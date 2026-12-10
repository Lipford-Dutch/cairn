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

      # How many more may wait on the pull feed and next_work (v0.5): one, out
      # of a pool of its own so it never takes a connector's place, and still
      # leaving a thread for pages. CAIRN_PULL_WAITS sets it.
      def self.pull_slots(env = ENV)
        most = [ Integer(env.fetch("RAILS_MAX_THREADS", 5)) - 1 - slots(env), 0 ].max
        Integer(env.fetch("CAIRN_PULL_WAITS", 1)).clamp(0, most)
      end

      SLOTS = slots
      SEMAPHORE = Concurrent::Semaphore.new(SLOTS)
      PULL_SLOTS = pull_slots
      PULL_SEMAPHORE = Concurrent::Semaphore.new(PULL_SLOTS)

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
      def self.hold(pull: false)
        semaphore = pull ? PULL_SEMAPHORE : SEMAPHORE
        return yield(false) unless semaphore.try_acquire

        begin
          yield(true)
        ensure
          semaphore.release
        end
      end
    end
  end
end
