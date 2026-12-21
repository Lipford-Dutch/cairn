module Cairn
  module Operations
    # To-do lists, groups and to-dos.
    module Todos
      extend Operation::Catalog

      TOOL = "manage_todos".freeze

      operation "create_todo", "Adds a new to-do item to a to-do list, optionally with notes, due date, and assignees.",
        returns: :todo, covers: %w[ todos#create ],
        params: {
          todo_list_id: id!("The to-do list's id, from read_project"),
          title: text!("The to-do's title, up to 200 characters"),
          notes: text("Optional notes, in Markdown or plain text"),
          due_on: date("Optional due date"),
          assignee_ids: ids("Optional member ids assigned to the to-do"),
          todo_group_id: id("The list's group to put it in"),
          recurrence_rule: choice(Recurring::RULES, "How often it repeats once finished")
        }, routes: [ [ "POST", "todo_lists/:todo_list_id/todos" ] ] do |api, todo_list_id:, **details|
        api.add_todo(todo_list_id, **details)
      end

      operation "update_todo", "Edits a to-do's title, notes, due date, assignees, place or completion status. " \
          "Give only the fields you want to change; pass an empty string for due_on to clear it.",
        returns: :todo, covers: %w[ todos#update todos/completions#create todos/completions#destroy todos/positions#update ],
        versioned: [ "todo", :todo_id ], idempotent: true,
        params: {
          todo_id: id!("The to-do's id, from read_project or read_item"),
          title: text("New title, up to 200 characters"),
          notes: text("New notes, in Markdown or plain text"),
          due_on: { type: "string", description: "Due date as YYYY-MM-DD, or empty string to clear" },
          assignee_ids: ids("Member ids assigned to this to-do"),
          completed: flag("true to complete it, false to reopen it"),
          todo_list_id: id("Another list in the project to move it to"),
          todo_group_id: id("The group to put it in"),
          position: whole("Its place among the open to-dos there, 0 for first", minimum: 0),
          **Cards::REPEATS
        }, routes: [ [ "PATCH", "todos/:todo_id" ] ] do |api, todo_id:, **changes|
        api.update_todo(todo_id, **changes)
      end

      operation "complete_todo", "Marks a to-do as done, or reopens it with completed: false. Comment on the to-do first if " \
          "there is anything people should know about how it was done.",
        returns: :todo, versioned: [ "todo", :todo_id ], idempotent: true,
        params: {
          todo_id: id!("The to-do's id, from read_project or my_assignments"),
          completed: flag("true (the default) to complete it, false to reopen it")
        } do |api, todo_id:, completed: true|
        api.update_todo(todo_id, completed: completed)
      end

      operation "create_todo_list", "Starts a to-do list in a project.",
        tool: TOOL, returns: :todo_list, covers: %w[ todo_lists#create ],
        params: { project_id: id!("The project's id"), name: text!("The list's name"),
          milestone_id: id("Optional milestone id in this project") },
        routes: [ [ "POST", "projects/:project_id/todo_lists" ] ]

      operation "update_todo_list", "Renames a to-do list, assigns it to a milestone, or puts it at a place among the project's lists (0 is first).",
        tool: TOOL, returns: :todo_list, covers: %w[ todo_lists#update todo_lists/positions#update ], versioned: [ "todo_list", :todo_list_id ], idempotent: true,
        params: { todo_list_id: id!("The list's id"), name: text("Its new name"), position: whole("Its place, 0 for first", minimum: 0),
          milestone_id: { type: %w[ integer string null ], description: "Milestone id in this project, or null or empty string to clear" } },
        routes: [ [ "PATCH", "todo_lists/:todo_list_id" ] ]

      operation "archive_todo_list", "Archives a to-do list: read-only until restored.",
        tool: TOOL, returns: :todo_list, covers: %w[ todo_lists/archives#create ],
        params: { todo_list_id: id!("The list's id") }, routes: [ [ "POST", "todo_lists/:todo_list_id/archive" ] ]

      operation "restore_todo_list", "Restores an archived to-do list.",
        tool: TOOL, returns: :todo_list, covers: %w[ todo_lists/archives#destroy ],
        params: { todo_list_id: id!("The list's id") }, routes: [ [ "DELETE", "todo_lists/:todo_list_id/archive" ] ]

      operation "create_todo_group", "Adds a named group to a to-do list.",
        tool: TOOL, covers: %w[ todo_groups#create ],
        params: { todo_list_id: id!("The list's id"), name: text!("The group's name") }, routes: [ [ "POST", "todo_lists/:todo_list_id/groups" ] ]

      operation "update_todo_group", "Renames a group, or puts it at a place among the list's groups (0 is first).",
        tool: TOOL, covers: %w[ todo_groups#update todo_groups/positions#update ], idempotent: true,
        params: { todo_group_id: id!("The group's id"), name: text("Its new name"), position: whole("Its place, 0 for first", minimum: 0) },
        routes: [ [ "PATCH", "todo_groups/:todo_group_id" ] ]

      operation "delete_todo_group", "Deletes a group; its to-dos stay on the list.",
        tool: TOOL, covers: %w[ todo_groups#destroy ], destructive: true,
        params: { todo_group_id: id!("The group's id") }, routes: [ [ "DELETE", "todo_groups/:todo_group_id" ] ]

      operation "transfer_todo", "Moves a to-do to any list you may change, in this project or another, or copies it there.",
        tool: TOOL, returns: :todo, covers: %w[ todos/transfers#create ],
        params: { todo_id: id!("The to-do's id"), todo_list_id: id!("The list it goes to"), mode: choice(Todo::Transfer::MODES, "move (the default) or duplicate") },
        routes: [ [ "POST", "todos/:todo_id/transfer" ] ]

      operation "change_todos", "Moves, assigns, dates or completes many to-dos on a list at once: all of them, or none when one is refused.",
        tool: TOOL, covers: %w[ todos/bulk#create ],
        params: { todo_list_id: id!("The list's id"), todo_ids: ids("The to-dos' ids", required: true),
          change: choice(AgentApi::Todos::CHANGES, "What to do with them", required: true),
          to_todo_list_id: id("For move: the list"), assignee_id: id("For assign: the member"), due_on: date("For due: the date, or empty to clear") },
        routes: [ [ "POST", "todo_lists/:todo_list_id/todos/bulk" ] ]
    end
  end
end
