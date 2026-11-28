module Pmb
  module Mcp
    module Tools
      class AddComment < Tool
        tool_name "add_comment"
        description "Comments on a card, to-do, message or note, as you. Use it to report progress while you work " \
          "and to say what you did when you finish: what changed, where, and anything left open. Plain text; " \
          "blank lines separate paragraphs."
        input_schema(
          properties: {
            type: { type: "string", enum: Pmb::AgentApi::ITEM_TYPES, description: "What kind of item it is" },
            id: { type: "integer", description: "The item's id" },
            body: { type: "string", description: "The comment, in plain text" }
          },
          required: %w[ type id body ]
        )
        writes

        def self.call(type:, id:, body:, server_context:)
          answer(server_context) { |api| api.add_comment(type, id, body: body) }
        end
      end
    end
  end
end
