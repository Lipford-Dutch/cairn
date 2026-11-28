module Pmb
  module Work
    # The JSON a connector reads: one shape for a work request everywhere.
    # From the item it carries only the title, the description as plain text
    # (inside text) and the link back; the agent, the project as the scope a
    # connector maps to a folder, and who asked and when. Never a command,
    # path on disk, flag or setting.
    module Shapes
      extend self

      def work(request, base_url)
        {
          id: request.id,
          status: request.status,
          agent: { id: request.agent_id, name: request.agent.name },
          scope: { kind: "project", id: request.project_id, name: request.project.name },
          source: { kind: request.item_type.underscore, id: request.item_id, title: request.title,
            url: request.url(base_url) },
          text: request.text(base_url),
          requested_by: { id: request.requested_by_id, name: request.requested_by.display_name },
          requested_at: request.created_at.iso8601,
          handed_out: request.handed_out?,
          started_at: request.started_at&.iso8601,
          ended_at: request.ended_at&.iso8601,
          exit_status: request.exit_status,
          failure: request.failure
        }
      end
    end
  end
end
