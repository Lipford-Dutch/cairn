module Cairn
  module Work
    # How many connectors may wait at once in this server process. A wait
    # holds one Puma thread, so the default leaves one thread for pages:
    # RAILS_MAX_THREADS (3 by default) less one. CAIRN_CONNECTOR_WAITS sets it.
    module Waiting
      SLOTS = Integer(ENV.fetch("CAIRN_CONNECTOR_WAITS") { [ Integer(ENV.fetch("RAILS_MAX_THREADS", 3)) - 1, 1 ].max })
      SEMAPHORE = Concurrent::Semaphore.new(SLOTS)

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
