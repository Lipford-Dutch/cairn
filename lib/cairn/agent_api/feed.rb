module Cairn
  class AgentApi
    # What happened, oldest first, to be pulled: list_events(after:) gives the
    # events past a cursor the member can see now. Access is asked as the
    # events are read, so one who left a project stops seeing its events at
    # once. The cursor moves past events left out, so nothing is looked at
    # twice. wait holds the call until something happens, at most 25 seconds
    # (Cairn::Work::Waiting); it answers at once when every waiting slot is
    # taken (#cut_short?).
    module Feed
      MAX_WAIT = 25 # seconds
      POLL_EVERY = 1 # second
      MAX = 200

      def list_events(after: nil, wait: nil, project_id: nil, limit: nil)
        limit = Input.integer("limit", limit, min: 1, cap: MAX) || 50
        wait = Input.integer("wait", wait, min: 0, cap: MAX_WAIT) || 0
        after = Input.integer("after", after, min: 0, cap: 2**62)
        project = find("project", project_id).id if project_id.present?
        return latest_events(project, limit) if after.nil?

        # A cursor past every id ever given out here is from another copy of
        # this Cairn: go on from the last one, or it would skip what happens
        # until the ids catch up with it. Not from the newest event there is:
        # after an older backup is restored that would rewind the cursor.
        after = [ after, Event.last_id_given ].min
        waiting(wait) { events_past(after, project, limit) } || { data: [], next_cursor: after.to_s }
      end

      private
        # The most recent ones, when the caller has no cursor yet.
        def latest_events(project, limit)
          # Where to go on from, looked up first: what happens meanwhile is for next time.
          newest = Event.maximum(:id) || 0
          events = feed_scope(access, project).where(id: ..newest).order(id: :desc).limit(limit).to_a.reverse
          { data: visible_events(events, access), next_cursor: newest.to_s }
        end

        # nil when there is nothing yet the member may see.
        def events_past(after, project, limit)
          fresh = Access.new(agent)
          loop do
            events = feed_scope(fresh, project).where(id: (after + 1)..).order(:id).limit(limit).to_a
            return if events.empty?

            data = visible_events(events, fresh)
            after = events.last.id
            return { data: data, next_cursor: after.to_s } if data.any? || events.size < limit
          end
        end

        def feed_scope(access, project)
          scope = Event.where(project_id: access.projects.select(:id))
          scope = scope.where(project_id: project) if project
          scope.includes({ actor: :owned_by }, { assignee: :owned_by }, { token: :member }, :project, :eventable, :blocker, :work_request)
        end

        def visible_events(events, access)
          events = events.select(&:eventable)
          ItemProjects.preload(events.flat_map { |event| [ event.eventable, event.blocker ] })
          events.select { |event| event.seen_by?(access) && (event.action == "trashed" || !event.eventable.try(:trashed?)) }
            .map { |event| Shapes.event(event, access) }
        end

        # Asks the block until it has an answer or the time is up, holding no
        # database connection while it sleeps. Each look reads afresh, and
        # ends when the token has stopped working or the server is stopping.
        def waiting(seconds)
          return ActiveRecord::Base.uncached { yield } if seconds.zero?

          Cairn::Work::Waiting.hold(pull: true) do |slot|
            @cut_short = !slot
            deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + (slot ? seconds : 0)
            loop do
              found = ActiveRecord::Base.uncached { still_acting! && yield }
              left = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
              break found if found || left <= 0 || Cairn::Work::Waiting.stopping?

              ActiveRecord::Base.connection_pool.release_connection
              sleep [ POLL_EVERY, left ].min
            end
          end
        end

        def still_acting!
          token = agent.access_token
          return true if token.nil? || (AccessToken.active.exists?(id: token.id) && Member.active.exists?(id: agent.id))

          raise NotAllowed, "this token stopped working"
        end
    end
  end
end
