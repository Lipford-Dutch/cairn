# Completing a to-do and reopening it. Who completed it, and when, is kept.
# A reopened to-do goes back to the bottom of the open ones.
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
    update!(completed_at: Time.current, completed_by: by) unless completed?
  end

  def reopen!(by:)
    todo_list.check_change!(by)
    return unless completed?

    update!(completed_at: nil, completed_by: nil, position: (todo_list.todos.open.maximum(:position) || -1) + 1)
  end
end
