# Completing a to-do and reopening it. Who completed it, and when, is kept. A
# completed to-do gives up its place among the open ones; reopened, it goes to
# the bottom of them.
module Todo::Completion
  extend ActiveSupport::Concern

  included do
    belongs_to :completed_by, class_name: "Member", optional: true

    scope :open, -> { where(completed_at: nil) }
    scope :completed, -> { where.not(completed_at: nil) }
  end

  def completed?
    completed_at.present?
  end

  # Each is read afresh under the write lock (lock!), so two people
  # completing it at once complete it, and record it, once.
  def complete!(by:)
    todo_list.check_change!(by)
    return if completed?

    changed = transaction do
      lock!
      next false if completed?

      update!(completed_at: Time.current, completed_by: by, position: nil)
      Todo.write_order(Todo.open.where(todo_list_id: todo_list_id).ordered.ids, todo_list_id: todo_list_id)
    end
    announce_change if changed
  end

  def reopen!(by:)
    todo_list.check_change!(by)
    return unless completed?

    changed = transaction do
      lock!
      next false unless completed?

      update!(completed_at: nil, completed_by: nil, position: Todo.next_position(todo_list_id: todo_list_id))
    end
    announce_change if changed
  end
end
