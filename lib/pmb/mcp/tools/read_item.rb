module Pmb
  module Mcp
    module Tools
      class ReadItem < Tool
        tool_name "read_item"
        description "Reads one card, to-do, message or note in full: its description or body, steps, assignees, " \
          "comments and attached files. Read a card before working on it or changing it; a card also lists its " \
          "board's columns, which move_card needs."
        input_schema(
          properties: {
            type: { type: "string", enum: Pmb::AgentApi::ITEM_TYPES, description: "What kind of item it is" },
            id: { type: "integer", description: "The item's id" }
          },
          required: %w[ type id ]
        )
        writes false

        def self.call(type:, id:, server_context:)
          answer(server_context) { |api| api.read_item(type, id) }
        end
      end
    end
  end
end
