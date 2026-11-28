module Pmb
  module Mcp
    # A pmb tool: runs one Pmb::AgentApi call for the agent and answers with
    # its JSON, or with the refusal as an error the agent can read.
    class Tool < MCP::Tool
      class << self
        # Tools that change something are hidden from a read-only token.
        def writes(value = true)
          @writes = value
          annotations(read_only_hint: !value, destructive_hint: false, idempotent_hint: !value, open_world_hint: false)
        end

        def writes?
          @writes == true
        end

        private
          def answer(server_context)
            result = yield server_context[:agent_api]
            MCP::Tool::Response.new([ { type: "text", text: JSON.pretty_generate(result.as_json) } ])
          rescue NotAllowed => error
            refuse "Not allowed: #{error.message}."
          rescue ActiveRecord::RecordNotFound
            refuse "Not found. Use list_projects, read_project or read_item to find the right id."
          rescue Pmb::AgentApi::Invalid => error
            refuse "Refused: #{error.message}."
          end

          def refuse(message)
            MCP::Tool::Response.new([ { type: "text", text: message } ], error: true)
          end
      end
    end
  end
end
