# Completing a to-do and reopening it. Who completed it, and when, is kept. A
# completed to-do gives up its place among the open ones; reopened, it goes to
# the bottom of them. Completing a repeating to-do starts the next one (see
# Recurring) in the same list and group, in the same transaction.
module Todo::Completion
  extend ActiveSupport::Concern

  included do
    belongs_to :completed_by, class_name: "Member", optional: true

    scope :open, -> { where(completed_at: nil, trashed_at: nil) }
    scope :completed, -> { where.not(completed_at: nil).where(trashed_at: nil) }
  end

  def completed?
    completed_at.present?
  end

  # Each is read afresh under the write lock (lock!), so two people
  # completing it at once complete it, and record it, once.
  def complete!(by:)
    todo_list.check_change!(by)

    changed = transaction do
      lock!
      raise ArgumentError, "a to-do in the trash cannot be completed" if trashed?
      next false if completed?

      update!(completed_at: Time.current, completed_by: by, position: nil)
      Todo.write_order(Todo.open.where(todo_list_id: todo_list_id).ordered.ids, todo_list_id: todo_list_id)
      spawn_next_occurrence(by) if recurring?
      # Tells a connected app (Link v1) when this was the list's last open to-do.
      Link::Outbox.todo_list_completed(todo_list, by: by) unless Todo.open.where(todo_list_id: todo_list_id).exists?
      true
    end
    announce_change if changed
  end

  def reopen!(by:)
    todo_list.check_change!(by)

    changed = transaction do
      lock!
      raise ArgumentError, "a to-do in the trash cannot be reopened" if trashed?
      next false unless completed?

      update!(completed_at: nil, completed_by: nil, position: Todo.next_position(todo_list_id: todo_list_id))
    end
    announce_change if changed
    changed
  end

  private
    # Copies this to-do, due one interval on, with its notes, assignees and
    # repeat; this finished one stops repeating so reopening it starts nothing.
    def spawn_next_occurrence(by)
      rule = recurrence_rule
      following = Todo.new(todo_list: todo_list, todo_group_id: todo_group_id, created_by: by, edited_by: by,
        title: title, notes: formatted_text&.body&.to_html, due_on: next_due_on, recurrence_rule: rule)
      following.assign_to(assignees.ids)
      following.position = Todo.next_position(todo_list_id: todo_list_id)
      following.save!
      update_columns(recurrence_rule: "none")
      following
    end
end
