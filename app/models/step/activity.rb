# Ticking a step is recorded on its card, with the step's title; so is giving
# it to someone new (M10). A step added with an assignee is recorded by
# Card::Activity.
module Step::Activity
  extend ActiveSupport::Concern

  included do
    prepend Recording
  end

  module Recording
    def complete!(by:)
      transaction do
        was_completed = Step.where(id: id).where.not(completed_at: nil).exists?
        super.tap { Event.record(:completed_step, item: card, by: by, detail: title) unless was_completed }
      end
    end

    def revise(by:, **attributes)
      transaction do
        before = Step.where(id: id).pick(:assignee_id)
        super.tap do |saved|
          Event.record(:assigned, item: card, by: by, detail: title, assignee: assignee) if saved && assignee_id && assignee_id != before
        end
      end
    end
  end
end
