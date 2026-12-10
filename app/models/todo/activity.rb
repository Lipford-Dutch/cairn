# The events a to-do writes: created, completed and assigned (to each member
# newly given it, M10). They know who acted from the record itself
# (created_by, completed_by, edited_by).
module Todo::Activity
  extend ActiveSupport::Concern

  included do
    has_many :events, as: :eventable, dependent: :delete_all
    after_create { Event.record(:created, item: self, by: created_by) }
    after_update :record_completion, if: -> { saved_change_to_completed_at? && completed? }
    prepend Recording
  end

  module Recording
    def reopen!(by:)
      transaction do
        super.tap { |changed| Event.record(:reopened, item: self, by: by) if changed }
      end
    end

    def revise(by:, **attributes)
      changed = attributes.keys & %i[ title notes due_on recurrence_rule on_hold ]
      transaction do
        super.tap { |saved| Event.record(:updated, item: self, by: by, detail: changed.join(", ")) if saved && changed.any? }
      end
    end
  end

  # Called by Todo::Assigning once new assignees are written.
  def record_assignments(member_ids)
    Member.where(id: member_ids).each { |member| Event.record(:assigned, item: self, by: edited_by || created_by, assignee: member) }
  end

  private
    def record_completion
      Event.record(:completed, item: self, by: completed_by)
    end
end
