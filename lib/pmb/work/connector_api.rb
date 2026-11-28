module Pmb
  module Work
    # What a connector can do (docs/CONNECTOR-API.md), for the person whose
    # token it holds: take the next queued request for that person's agents,
    # report it started and finished, and read it to see a cancel. Work for
    # anyone else's agents is not found. Input is checked by the agent API's
    # Input, so the refusals read the same. Refusals are raised:
    # ActiveRecord::RecordNotFound (404), AgentApi::Invalid (422) and
    # WorkRequest::Conflict (409).
    class ConnectorApi
      MAX_WAIT = 25 # seconds
      POLL_EVERY = 1 # second

      Input = Pmb::AgentApi::Input

      attr_reader :person

      def initialize(person, base_url:)
        @person = person
        @base_url = base_url
      end

      # The next request, handed to this caller alone, or nil when none came
      # within wait seconds (at most MAX_WAIT). The wait is a short database
      # poll; when every waiting slot is taken (Waiting) it looks once and
      # #cut_short? is true.
      def next_work(wait)
        wait = [ Input.integer("wait", wait, min: 0) || 0, MAX_WAIT ].min
        return poll(0) if wait.zero?

        Waiting.hold { |slot| slot ? poll(wait) : (@cut_short = true) && poll(0) }
      end

      def cut_short?
        @cut_short == true
      end

      def show(id)
        shape(find(id))
      end

      def started(id)
        request = find(id)
        request.start!
        shape(request)
      end

      def finished(id, exit_status)
        exit_status = Input.integer("exit_status", exit_status, required: true)
        request = find(id)
        request.finish!(exit_status)
        shape(request)
      end

      def find(id)
        WorkRequest.for_owner(person).find(Input.id("id", id, required: true))
      end

      def shape(request)
        Shapes.work(request, @base_url)
      end

      private
        def poll(wait)
          deadline = clock + wait
          agent_ids = Member.agent.active.where(owned_by: person).ids
          loop do
            WorkRequest.expire_overdue
            request = WorkRequest.hand_out(agent_ids)
            return shape(request) if request

            left = deadline - clock
            return if left <= 0

            # Hold no database connection while asleep.
            ActiveRecord::Base.connection_pool.release_connection
            sleep [ POLL_EVERY, left ].min
          end
        end

        def clock
          Process.clock_gettime(Process::CLOCK_MONOTONIC)
        end
    end
  end
end
