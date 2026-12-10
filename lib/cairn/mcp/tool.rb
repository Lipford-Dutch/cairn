module Cairn
  module Mcp
    # A Cairn tool: one operation of the catalog, or several under one name
    # with an action saying which. It answers with the operation's JSON, or
    # with the refusal as an error result the agent can act on. An argument
    # the tool does not take is refused as JSON-RPC invalid params (-32602)
    # naming it. Every failure is logged with the tool's name and the error's
    # class, never its arguments or the token.
    class Tool < MCP::Tool
      class << self
        attr_reader :operations

        def for(name, operations)
          Class.new(self) do
            tool_name name
            take_on operations
          end
        end

        # Tools that change something are hidden from a read-only token.
        def writes?
          operations.any? { |operation| !operation.reads? }
        end

        def call(server_context:, **arguments)
          refuse_unknown!(arguments)
          answer(server_context) do |api|
            operation = grouped? ? chosen(arguments.delete(:action), arguments) : operations.first
            operation.call(api, **arguments)
          end
        end

        private
          def take_on(operations)
            @operations = operations
            if grouped?
              description "#{GROUPS.fetch(name_value)} Give action and what it needs:\n#{operations.map { |operation| line(operation) }.join("\n")}"
              input_schema(properties: grouped_properties, required: [ "action" ])
              output_schema(Operations::Schemas::OBJECT)
            else
              operation = operations.first
              description operation.description
              input_schema({ properties: operation.properties, required: operation.required.map(&:to_s).presence }.compact)
              output_schema(Operations::Schemas.for(operation))
            end
            annotations(read_only_hint: !writes?, destructive_hint: operations.any?(&:destructive?),
              idempotent_hint: operations.all?(&:idempotent?), open_world_hint: false)
          end

          def grouped?
            GROUPS.key?(name_value)
          end

          # "- create_board (project_id, name): Starts a board ..."
          def line(operation)
            names = operation.params.keys.map { |name| operation.required.include?(name) ? name.to_s : "#{name}?" }
            "- #{operation.name} (#{names.join(", ")}): #{operation.description}"
          end

          # Every operation's parameters, each saying which actions it is for.
          def grouped_properties
            action = { type: "string", enum: operations.map(&:name), description: "What to do" }
            operations.flat_map { |operation| operation.params.keys }.uniq.to_h do |name|
              takers = operations.select { |operation| operation.params.key?(name) }
              schema = takers.first.properties[name]
              [ name, schema.merge(description: "#{schema[:description]} (#{takers.map(&:name).join(", ")})") ]
            end.reverse_merge(action: action)
          end

          def chosen(action, arguments)
            operation = operations.find { |candidate| candidate.name == action }
            raise AgentApi::Invalid, "action must be one of #{operations.map(&:name).join(", ")}" unless operation

            extra = arguments.keys - operation.params.keys
            raise AgentApi::Invalid, "#{action} does not take #{extra.join(", ")}" if extra.any?

            operation
          end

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
            text = result[:markdown] || JSON.pretty_generate(result.as_json)
            MCP::Tool::Response.new([ { type: "text", text: text } ], structured_content: result.as_json)
          rescue NotAllowed => error
            refuse error, "Not allowed: #{error.message}."
          rescue ActiveRecord::RecordNotFound => error
            refuse error, "Not found. Use list_projects, read_project or read_item to find the right id."
          rescue AgentApi::Invalid, WorkRequest::Conflict => error
            refuse error, "Refused: #{error.message}."
          rescue ActiveRecord::RecordInvalid => error
            refuse error, "Refused: #{error.record.errors.full_messages.to_sentence}."
          rescue Operation::Changed => error
            refuse error, "Refused: #{error.message}. Its lock_version is now #{error.lock_version}."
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
