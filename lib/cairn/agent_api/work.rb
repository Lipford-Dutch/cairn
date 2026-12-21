module Cairn
  class AgentApi
    # Agent work without a connector: an agent that runs on a schedule, in the
    # cloud or behind a firewall takes what it was asked to do (next_work) and
    # reports on it (report_work) with its own token. Nothing here approves
    # work: it is queued as ever by assigning an agent to an item, by someone
    # Access#start? allows, and rechecked as it is handed out. A person's token
    # needs the start_agents scope and takes the work of that person's agents.
    module Work
      STATUSES = %w[ started progress finished failed declined ].freeze

      def next_work(wait: nil)
        wait = Input.integer("wait", wait, min: 0, cap: Feed::MAX_WAIT) || 0
        takes_work!
        # Shown on its items as "Pulling, asked ... ago", not "Connector offline".
        work_agents.update_all(work_asked_at: Time.current)
        request = waiting(wait) do
          WorkRequest.expire_overdue
          WorkRequest.hand_out(work_agents.ids, by_agent: true)
        end
        { work: request && Cairn::Work::Shapes.work(request, base_url, claim: true).merge(blocking_note(request)) }
      end

      def read_work(work_request_id:)
        Cairn::Work::Shapes.work(find("work_request", work_request_id).tap(&:recheck!), base_url)
      end

      # Says how it is going, with the claim next_work gave. Finishing work
      # not yet reported started starts it first.
      def report_work(work_request_id:, claim:, status:, message: nil, exit_status: nil)
        takes_work!
        claim = Input.text("claim", claim, required: true)
        status = Input.choice("status", status, STATUSES) or raise Invalid, "status is required"
        message = Input.text("message", message)
        exit_status = Input.integer("exit_status", exit_status)
        raise Invalid, "message is required" if status == "progress" && message.blank?
        raise Invalid, "a failure's exit_status is not 0" if status == "failed" && exit_status&.zero?
        raise Invalid, "use status failed for an exit_status other than 0" if status == "finished" && exit_status.to_i.nonzero?

        request = WorkRequest.where(agent_id: work_agents.select(:id)).find(Input.id("work_request_id", work_request_id, required: true))
        request.recheck!
        report(request, status, claim, message, exit_status)
        Cairn::Work::Shapes.work(request.reload, base_url)
      end

      # Asks an agent assigned to a card or to-do to work on it.
      def start_work(type:, id:, agent_id:)
        item = find(Input.choice("type", type, %w[ card todo ]) || raise(Invalid, "type is required"), id)
        assigned = item.assignees.agent.find(Input.id("agent_id", agent_id, required: true))
        item.start_agent!(assigned, by: agent)
        Cairn::Work::Shapes.work(item.work_requests.unfinished.find_by!(agent: assigned), base_url)
      end

      def cancel_work(work_request_id:)
        request = find("work_request", work_request_id)
        request.cancel!(by: agent)
        Cairn::Work::Shapes.work(request.reload, base_url)
      end

      private
        # On a card, whether it waits on unfinished cards and which, so an
        # agent can see before it starts that the work may have to wait.
        def blocking_note(request)
          return {} unless request.item.is_a?(Card)

          waiting = request.item.blockers_with_state.reject(&:last).map { |card, _| { id: card.id, title: card.title, column: card.column.name } }
          { blocked: waiting.any?, blocked_by: waiting }
        end

        def takes_work!
          allow!("start_agents") if agent.person?
        end

        def work_agents
          agent.agent? ? Member.agent.active.where(id: agent.id) : Member.agent.active.where(owned_by: agent)
        end

        def report(request, status, claim, message, exit_status)
          raise WorkRequest::Conflict, request.cancellation if request.cancelled?
          return request.decline!(claim: claim, reason: message) if status == "declined"

          request.start!(claim: claim) if request.queued? && status != "progress"
          raise WorkRequest::Conflict, "it is #{request.status}, not started" unless request.started?
          return if status == "started" && message.blank?

          request.log_progress!(message: message, claim: claim, kind: status == "failed" ? "error" : "info") if message.present?
          case status
          when "finished" then request.finish!(0, claim: claim)
          when "failed" then request.finish!(exit_status || 1, claim: claim)
          end
        end
    end
  end
end
