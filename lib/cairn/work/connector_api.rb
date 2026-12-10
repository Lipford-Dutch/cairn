module Cairn
  module Work
    # What a connector can do (docs/CONNECTOR-API.md), for the person whose
    # token it holds: take the next queued request for that person's agents
    # (with a claim), report it started and finished with that claim, and
    # read it to see a cancel. Work for anyone else's agents is not found.
    # Every request is rechecked (WorkRequest::Rechecking) before it is shown
    # or reported on, so work whose access was lost reads cancelled. Input is
    # checked by the agent API's Input, so the refusals read the same.
    # Refusals are raised: ActiveRecord::RecordNotFound (404),
    # AgentApi::Invalid (422), WorkRequest::Conflict (409) and Revoked (401,
    # when the token stops working during a wait).
    class ConnectorApi
      # The connector's token was revoked, or its person removed, mid-wait.
      class Revoked < StandardError; end

      MAX_WAIT = 25 # seconds
      POLL_EVERY = 1 # second

      Input = Cairn::AgentApi::Input

      attr_reader :person

      def initialize(token, base_url:)
        @token = token
        @person = token.member
        @base_url = base_url
      end

      # The next request, handed to this caller alone with its claim, or nil
      # when none came within wait seconds (more is taken as MAX_WAIT). The
      # wait is a short database poll; when every waiting slot is taken
      # (Waiting) it looks once and #cut_short? is true. It ends early when the
      # server is stopping, and raises Revoked when the token stops working.
      def next_work(wait)
        wait = Input.integer("wait", wait, min: 0, cap: MAX_WAIT) || 0
        return poll(0) if wait.zero?

        Waiting.hold { |slot| slot ? poll(wait) : (@cut_short = true) && poll(0) }
      end

      def cut_short?
        @cut_short == true
      end

      def show(id)
        shape(find(id))
      end

      def started(id, claim)
        claim = Input.text("claim", claim, required: true)
        request = find(id)
        request.start!(claim: claim)
        shape(request)
      end

      def finished(id, claim, exit_status)
        claim = Input.text("claim", claim, required: true)
        exit_status = Input.integer("exit_status", exit_status, required: true, strings: false)
        request = find(id)
        request.finish!(exit_status, claim: claim)
        shape(request)
      end

      def declined(id, claim, reason = nil)
        claim = Input.text("claim", claim, required: true)
        reason = Input.text("reason", reason)
        request = find(id)
        request.decline!(claim: claim, reason: reason)
        shape(request)
      end

      def progress(id, claim, message, kind: nil)
        claim = Input.text("claim", claim, required: true)
        message = Input.text("message", message, required: true)
        raise Cairn::AgentApi::Invalid, "message is required" if message.strip.empty?

        kind = Input.choice("kind", kind, WorkRequestLog::KINDS) || "info"
        request = find(id)
        log = request.log_progress!(message: message, claim: claim, kind: kind)
        { id: log.id, work_request_id: log.work_request_id, kind: log.kind, message: log.message, created_at: log.created_at.iso8601 }
      end

      # The request, rechecked: one whose access was lost comes back cancelled.
      def find(id)
        WorkRequest.for_owner(person).find(id).tap(&:recheck!)
      end

      def shape(request, claim: false)
        Shapes.work(request, @base_url, claim: claim)
      end

      private
        # Each pass reads the database afresh: the request's query cache would
        # otherwise answer every pass with what the first one saw, so work
        # queued by another process, or a token revoked, went unseen.
        def poll(wait)
          deadline = clock + wait
          loop do
            request = ActiveRecord::Base.uncached { take_one }
            return shape(request, claim: true) if request

            left = deadline - clock
            return if left <= 0 || Waiting.stopping?

            # Hold no database connection while asleep.
            ActiveRecord::Base.connection_pool.release_connection
            sleep [ POLL_EVERY, left ].min
          end
        end

        def take_one
          raise Revoked, "the connector token stopped working" unless token_working?

          WorkRequest.expire_overdue
          WorkRequest.hand_out(Member.agent.active.where(owned_by: person).ids)
        end

        def token_working?
          ConnectorToken.active.exists?(id: @token.id) && Member.person.active.exists?(id: person.id)
        end

        def clock
          Process.clock_gettime(Process::CLOCK_MONOTONIC)
        end
    end
  end
end
