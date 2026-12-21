# Moving a to-do to another list, in this project or another, or duplicating
# it there. The member must be able to change both lists (Access, and neither
# archived). The to-do goes to the bottom of the list, ungrouped. On another
# project it keeps only the assignees on that project and its history follows
# it (Rehoming). A duplicate copies title, notes, due date and repeat, open,
# and the assignees still allowed on the list's project.
class Todo::Transfer
  MODES = %w[ move duplicate ].freeze

  attr_reader :todo, :todo_list, :by, :mode

  def initialize(todo:, todo_list:, by:, mode: "move")
    @todo, @todo_list, @by, @mode = todo, todo_list, by, mode.to_s
    @same_project = todo_list.project_id == todo.todo_list.project_id
  end

  # Returns the to-do moved or the new copy. Raises NotAllowed when the
  # member may not change either list.
  def call
    raise ArgumentError, "choose move or duplicate" unless MODES.include?(mode)

    todo.todo_list.check_change!(by)
    todo_list.check_change!(by)
    mode == "move" ? move : duplicate
  end

  private
    # Decided before anything moves.
    def same_project?
      @same_project
    end

    def move
      return todo.move(by: by, to: todo_list, group: nil) if same_project?

      from = todo.todo_list
      Todo.transaction do
        todo.lock!
        refuse_trashed!
        position = todo.completed? ? nil : Todo.next_position(todo_list_id: todo_list.id)
        todo.update_columns(todo_list_id: todo_list.id, todo_group_id: nil, position: position, updated_at: Time.current)
        Todo.write_order(Todo.open.where(todo_list_id: from.id).ordered.ids, todo_list_id: from.id)
        todo.reload
        todo.assignments.where.not(member_id: todo.assignable_members.ids).destroy_all
        Rehoming.call(todo, todo_list.project)
      end
      from.announce_change
      todo_list.announce_change
      todo.reload
    end

    def refuse_trashed!
      raise ArgumentError, "a to-do in the trash cannot be moved or duplicated" if todo.reload.trashed?
    end

    def duplicate
      refuse_trashed!
      team_member_ids = Member.active.where(id: todo_list.project.memberships.team.select(:member_id)).ids
      assignee_ids = todo.assignees.ids & team_member_ids
      notes = same_project? ? todo.formatted_text&.body&.to_html : Rehoming.copy_formatted_text(todo.formatted_text, by: by)
      copy = todo_list.add_todo(by: by, title: todo.title, notes: notes,
        due_on: todo.due_on, assignee_ids: assignee_ids, recurrence_rule: todo.recurrence_rule)
      raise ActiveRecord::RecordInvalid, copy unless copy.persisted?

      copy
    end
end
