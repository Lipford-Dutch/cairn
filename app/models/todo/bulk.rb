# One change to many to-dos at once: move them to another list in the
# project, give them to a member, set their due date, or mark them done. Every
# to-do is checked (its list's Access) before any is changed, and all change in
# one transaction, so a batch with one the member may not change changes
# nothing.
class Todo::Bulk
  OPERATIONS = %w[ move assign due clear_due complete ].freeze

  attr_reader :todos, :by

  def initialize(todos:, by:)
    @todos, @by = todos.to_a, by
  end

  # operation is one of OPERATIONS; todo_list (move), assignee_id (assign)
  # and due_on (due, blank clears it) go with it. Returns how many changed.
  def apply(operation, todo_list: nil, assignee_id: nil, due_on: nil)
    raise ArgumentError, "choose what to do with the to-dos" unless OPERATIONS.include?(operation.to_s)
    raise ArgumentError, "select at least one to-do" if todos.empty?

    todos.each { |todo| todo.todo_list.check_change!(by) }
    todo_list&.check_change!(by)

    Todo.transaction do
      todos.each { |todo| apply_one(todo, operation.to_s, todo_list: todo_list, assignee_id: assignee_id, due_on: due_on) }
    end
    todos.size
  end

  private
    def apply_one(todo, operation, todo_list:, assignee_id:, due_on:)
      case operation
      when "move"
        raise ArgumentError, "choose a list" unless todo_list
        todo.move(by: by, to: todo_list, group: nil)
      when "assign"
        ids = (todo.assignees.ids + [ assignee_id ]).compact.map(&:to_i).uniq
        todo.revise(by: by, assignee_ids: ids) or raise ArgumentError, todo.errors.full_messages.to_sentence.downcase
      when "due"
        raise ArgumentError, "choose a due date" if due_on.blank?
        todo.revise(by: by, due_on: due_on) or raise ArgumentError, todo.errors.full_messages.to_sentence.downcase
      when "clear_due"
        todo.revise(by: by, due_on: nil) or raise ArgumentError, todo.errors.full_messages.to_sentence.downcase
      when "complete"
        todo.complete!(by: by)
      end
    end
end
