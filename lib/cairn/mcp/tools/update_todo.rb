module Cairn
  module Mcp
    module Tools
      class UpdateTodo < Tool
        tool_name "update_todo"
        description "Edits a to-do's title, notes, due date, assignees, or completion status. " \
          "Give only the fields you want to change; pass an empty string for due_on to clear it."
        input_schema(
          properties: {
            todo_id: { type: "integer", description: "The to-do's id, from read_project or read_item" },
            title: { type: "string", description: "New title, up to 200 characters" },
            notes: { type: "string", description: "New notes, in plain text" },
            due_on: { type: "string", description: "Due date as YYYY-MM-DD, or empty string to clear" },
            assignee_ids: { type: "array", items: { type: "integer" }, description: "Member ids assigned to this to-do" },
            completed: { type: "boolean", description: "true to complete it, false to reopen it" }
          },
          required: %w[ todo_id ]
        )
        writes

        def self.run(api, todo_id:, **changes)
          api.update_todo(todo_id, **changes)
        end
      end
    end
  end
end
