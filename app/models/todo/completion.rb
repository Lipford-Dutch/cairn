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

  def complete!(by:)
    todo_list.check_change!(by)
    return if completed?

    transaction do
      update!(completed_at: Time.current, completed_by: by, position: nil)
      Todo.write_order(Todo.open.where(todo_list_id: todo_list_id).ordered.ids, todo_list_id: todo_list_id)
    end
    announce_change
  end

  def reopen!(by:)
    todo_list.check_change!(by)
    return unless completed?

    transaction do
      update!(completed_at: nil, completed_by: nil, position: Todo.next_position(todo_list_id: todo_list_id))
    end
    announce_change
  end
end
