module Cairn
  module Mcp
    # A Cairn tool: runs one Cairn::AgentApi call for the agent and answers with
    # its JSON, or with the refusal as an error result the agent can read. An
    # argument the tool does not take is refused as JSON-RPC invalid params
    # (-32602) naming it. Every failure is logged with the tool's name and the
    # error's class, never its arguments or the token.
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

        def call(server_context:, **arguments)
          refuse_unknown!(arguments)
          answer(server_context) { |api| run(api, **arguments) }
        end

        private
          def argument_names
            input_schema.to_h.fetch(:properties, {}).keys.map(&:to_sym)
          end

          def refuse_unknown!(arguments)
            unknown = arguments.keys.map(&:to_sym) - argument_names
            return if unknown.empty?

            log_failure("unknown arguments")
            raise MCP::Server::RequestHandlerError.new("Unknown argument#{"s" if unknown.size > 1}: #{unknown.join(", ")}", nil,
              error_type: :invalid_params, error_code: ::JsonRpcHandler::ErrorCode::INVALID_PARAMS)
          end

          def answer(server_context)
            result = yield server_context[:agent_api]
            MCP::Tool::Response.new([ { type: "text", text: JSON.pretty_generate(result.as_json) } ])
          rescue NotAllowed => error
            refuse error, "Not allowed: #{error.message}."
          rescue ActiveRecord::RecordNotFound => error
            refuse error, "Not found. Use list_projects, read_project or read_item to find the right id."
          rescue Cairn::AgentApi::Invalid => error
            refuse error, "Refused: #{error.message}."
          rescue StandardError => error
            log_failure(error.class.name)
            raise
          end

          def refuse(error, message)
            log_failure(error.class.name)
            MCP::Tool::Response.new([ { type: "text", text: message } ], error: true)
          end

          def log_failure(reason)
            Rails.logger.info("MCP tool #{tool_name} failed: #{reason}")
          end
      end
    end
  end
end
