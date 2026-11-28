module Pmb
  module Mcp
    module Tools
      class UpdateStep < Tool
        tool_name "update_step"
        description "Ticks a step on a card as done (completed: true), unticks it (completed: false), or renames it. " \
          "Tick each step as soon as you finish it, so people can follow your progress on the card."
        input_schema(
          properties: {
            step_id: { type: "integer", description: "The step's id, from read_item on its card" },
            completed: { type: "boolean", description: "true to tick it, false to untick it" },
            title: { type: "string", description: "A new title, if it should change" }
          },
          required: %w[ step_id ]
        )
        writes

        def self.call(step_id:, server_context:, completed: nil, title: nil)
          answer(server_context) { |api| api.update_step(step_id, completed: completed, title: title) }
        end
      end
    end
  end
end
