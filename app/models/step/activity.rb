# Ticking a step is recorded on its card, with the step's title.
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
  end
end
