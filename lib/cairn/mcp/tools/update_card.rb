module Cairn
  module Mcp
    module Tools
      class UpdateCard < Tool
        tool_name "update_card"
        description "Edits a card's title, description, due date, assignees, column, or position. " \
          "Give only the fields you want to change; pass an empty string for due_on to clear it."
        input_schema(
          properties: {
            card_id: { type: "integer", description: "The card's id, from read_project or read_item" },
            title: { type: "string", description: "New title, up to 200 characters" },
            description: { type: "string", description: "New description, in plain text" },
            due_on: { type: "string", description: "Due date as YYYY-MM-DD, or empty string to clear" },
            assignee_ids: { type: "array", items: { type: "integer" }, description: "Member ids assigned to this card" },
            column_id: { type: "integer", description: "Column id to move the card into" },
            position: { type: "integer", description: "0-based position in the column" }
          },
          required: %w[ card_id ]
        )
        writes

        def self.run(api, card_id:, **changes)
          api.update_card(card_id, **changes)
        end
      end
    end
  end
end
