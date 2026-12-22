module Cairn
  class AgentApi
    # To-do lists, their groups, and what is done to to-dos besides adding
    # and editing them.
    module Todos
      CHANGES = Todo::Bulk::OPERATIONS

      def create_todo_list(project_id:, name:, milestone_id: nil)
        list = TodoList.start(project: find("project", project_id), by: agent,
          name: Input.text("name", name, required: true),
          milestone_id: Input.id("milestone_id", milestone_id))
        invalid!(list) unless list.persisted?
        Shapes.todo_list_detail(list, access: access)
      end

      def update_todo_list(todo_list_id:, **changes)
        unknown!(changes, %i[ name position milestone_id ])
        list = find("todo_list", todo_list_id)
        details = {}
        details[:name] = Input.text("name", changes[:name], required: true) if changes.key?(:name) && !changes[:name].nil?
        details[:milestone_id] = Input.id("milestone_id", changes[:milestone_id]) if changes.key?(:milestone_id)
        position = Input.position("position", changes[:position])
        list.revise(by: agent, **details) || invalid!(list) if details.any?
        list.move_to(position, by: agent) if position
        Shapes.todo_list_detail(list.reload, access: access)
      end

      def archive_todo_list(todo_list_id:)
        list = find("todo_list", todo_list_id)
        list.archive!(by: agent)
        Shapes.todo_list_detail(list.reload, access: access)
      end

      def restore_todo_list(todo_list_id:)
        list = find("todo_list", todo_list_id)
        list.restore!(by: agent)
        Shapes.todo_list_detail(list.reload, access: access)
      end

      def create_todo_group(todo_list_id:, name:)
        group = TodoGroup.start(todo_list: find("todo_list", todo_list_id), by: agent, name: Input.text("name", name, required: true))
        invalid!(group) unless group.persisted?
        Shapes.todo_group(group)
      end

      def update_todo_group(todo_group_id:, name: nil, position: nil)
        group = find("todo_group", todo_group_id)
        name, position = Input.text("name", name), Input.position("position", position)
        group.rename(by: agent, name: name) || invalid!(group) if name
        group.move_to(position, by: agent) if position
        Shapes.todo_group(group.reload)
      end

      def delete_todo_group(todo_group_id:)
        group = find("todo_group", todo_group_id)
        group.remove(by: agent)
        deleted(group)
      end

      # Moves the to-do to any list they may change, or copies it there.
      def transfer_todo(todo_id:, todo_list_id:, mode: nil)
        todo, list = find("todo", todo_id), find("todo_list", todo_list_id)
        mode = Input.choice("mode", mode, Todo::Transfer::MODES) || "move"
        result = refusing { Todo::Transfer.new(todo: todo, todo_list: list, by: agent, mode: mode).call }
        Shapes.todo(Todo.find(result.id), access: access)
      end

      # One change to many to-dos on a list: all of them or none.
      def change_todos(todo_list_id:, todo_ids:, change:, to_todo_list_id: nil, assignee_id: nil, due_on: nil)
        list = find("todo_list", todo_list_id)
        change = Input.choice("change", change, CHANGES) or raise Invalid, "change is required"
        ids = Input.ids("todo_ids", todo_ids).uniq
        todos = Todo.not_trashed.where(todo_list: list, id: ids).to_a
        raise ActiveRecord::RecordNotFound if todos.size != ids.size

        to = find("todo_list", Input.id("to_todo_list_id", to_todo_list_id, required: true)) if change == "move"
        assignee = Input.id("assignee_id", assignee_id, required: change == "assign")
        due_on = Input.date("due_on", due_on)
        count = refusing { Todo::Bulk.new(todos: todos, by: agent).apply(change, todo_list: to, assignee_id: assignee, due_on: due_on) }
        { changed: count, todo_ids: todos.map(&:id) }
      end

      private
        # Puts a to-do at a place, in a group or on another list of its project.
        def place_todo(todo, changes)
          list = changes[:todo_list_id] ? find("todo_list", Input.id("todo_list_id", changes[:todo_list_id])) : todo.todo_list
          group = :keep
          if changes.key?(:todo_group_id)
            id = Input.id("todo_group_id", changes[:todo_group_id])
            group = id && list.todo_groups.find(id)
          end
          todo.move(by: agent, to: list, group: group, position: Input.position("position", changes[:position]))
        end
    end
  end
end
