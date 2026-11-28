# The events a to-do writes: created and completed. Both know who acted from
# the record itself (created_by, completed_by).
module Todo::Activity
  extend ActiveSupport::Concern

  included do
    has_many :events, as: :eventable, dependent: :delete_all
    after_create { Event.record(:created, item: self, by: created_by) }
    after_update :record_completion, if: -> { saved_change_to_completed_at? && completed? }
  end

  private
    def record_completion
      Event.record(:completed, item: self, by: completed_by)
    end
end
