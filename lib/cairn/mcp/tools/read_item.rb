module Cairn
  module Mcp
    module Tools
      class ReadItem < Tool
        tool_name "read_item"
        description "Reads one card, to-do, todo_list, message, note, project_file, project_link, calendar_event, " \
          "or check_in_answer in full: its description or body, steps, assignees, comments and attached files. " \
          "Read a card before working on it or changing it; a card also lists its board's columns, which move_card needs."
        input_schema(
          properties: {
            type: { type: "string", enum: Cairn::AgentApi::READ_TYPES, description: "What kind of item it is" },
            id: { type: "integer", description: "The item's id" }
          },
          required: %w[ type id ]
        )
        writes false

        def self.run(api, type:, id:)
          api.read_item(type, id)
        end
      end
    end
  end
end
