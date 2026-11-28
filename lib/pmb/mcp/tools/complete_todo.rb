module Pmb
  module Mcp
    module Tools
      class CompleteTodo < Tool
        tool_name "complete_todo"
        description "Marks a to-do as done, or reopens it with completed: false. Comment on the to-do first if " \
          "there is anything people should know about how it was done."
        input_schema(
          properties: {
            todo_id: { type: "integer", description: "The to-do's id, from read_project or my_assignments" },
            completed: { type: "boolean", description: "true (the default) to complete it, false to reopen it" }
          },
          required: %w[ todo_id ]
        )
        writes

        def self.call(todo_id:, server_context:, completed: true)
          answer(server_context) { |api| api.update_todo(todo_id, completed: completed) }
        end
      end
    end
  end
end
