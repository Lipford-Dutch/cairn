module Cairn
  module Mcp
    module Tools
      class CreateTodo < Tool
        tool_name "create_todo"
        description "Adds a new to-do item to a to-do list, optionally with notes, due date, and assignees."
        input_schema(
          properties: {
            todo_list_id: { type: "integer", description: "The to-do list's id, from read_project" },
            title: { type: "string", description: "The to-do's title, up to 200 characters" },
            notes: { type: "string", description: "Optional notes, in plain text" },
            due_on: { type: "string", description: "Optional due date as YYYY-MM-DD" },
            assignee_ids: { type: "array", items: { type: "integer" }, description: "Optional member ids assigned to the to-do" }
          },
          required: %w[ todo_list_id title ]
        )
        writes

        def self.run(api, todo_list_id:, title:, notes: nil, due_on: nil, assignee_ids: nil)
          api.add_todo(todo_list_id, title: title, notes: notes, due_on: due_on, assignee_ids: assignee_ids)
        end
      end
    end
  end
end
