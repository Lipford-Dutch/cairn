module Cairn
  module Mcp
    module Tools
      class AddStep < Tool
        tool_name "add_step"
        description "Adds a checklist step to a card, optionally with an assignee and due date. " \
          "Use steps to break a card's work into concrete, tickable milestones."
        input_schema(
          properties: {
            card_id: { type: "integer", description: "The card's id, from read_project or read_item" },
            title: { type: "string", description: "The step's title" },
            assignee_id: { type: "integer", description: "Optional member id assigned to the step" },
            due_on: { type: "string", description: "Optional due date as YYYY-MM-DD" }
          },
          required: %w[ card_id title ]
        )
        writes

        def self.run(api, card_id:, title:, assignee_id: nil, due_on: nil)
          api.add_step(card_id, title: title, assignee_id: assignee_id, due_on: due_on)
        end
      end
    end
  end
end
