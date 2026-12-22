# The events a card writes: created, moved to another column, archived, and
# assigned (to each member newly given the card or one of its steps, M10),
# and blocked or unblocked (each card it starts or stops waiting on).
# Moving, archiving, editing and adding a step take the member acting as by:,
# so they are recorded around those methods; the event is written in the same
# transaction.
module Card::Activity
  extend ActiveSupport::Concern

  included do
    has_many :events, as: :eventable, dependent: :delete_all
    after_create { Event.record(:created, item: self, by: created_by) }
    prepend Recording
  end

  module Recording
    def move_to(column, position:, by:)
      transaction do
        from = Card.where(id: id).pick(:column_id)
        super.tap { Event.record(:moved, item: self, by: by, detail: column.name) unless from == column.id }
      end
    end

    def archive!(by:)
      transaction do
        super.tap { Event.record(:archived, item: self, by: by) }
      end
    end

    def restore!(by:)
      transaction do
        super.tap { Event.record(:restored, item: self, by: by) }
      end
    end

    def revise(by:, **attributes)
      transaction do
        before = card_assignments.pluck(:member_id)
        waited_on = blocker_links.pluck(:blocker_id) if attributes.key?(:blocked_by_ids)
        super.tap do |saved|
          after = card_assignments.reload.pluck(:member_id)
          added = after - before
          # The assignees are part of what a reader read (the API's lock_version).
          touch if saved && after.sort != before.sort
          Member.where(id: added).each { |member| Event.record(:assigned, item: self, by: by, assignee: member) } if saved
          changed = attributes.keys & %i[ title description due_on priority recurrence_rule on_hold ]
          Event.record(:updated, item: self, by: by, detail: changed.join(", ")) if saved && changed.any?
          record_blockers(from: waited_on, by: by) if saved && waited_on
        end
      end
    end

    def add_blocker(blocker, by:)
      transaction do
        super.tap { |link| Event.record(:blocked, item: self, by: by, blocker: blocker) if link.previously_new_record? }
      end
    end

    def remove_blocker(blocker, by:)
      transaction do
        super.tap { |removed| Event.record(:unblocked, item: self, by: by, blocker: blocker) if removed }
      end
    end

    def add_step(by:, **attributes)
      transaction do
        super.tap do |step|
          Event.record(:assigned, item: self, by: by, detail: step.title, assignee: step.assignee) if step.persisted? && step.assignee
        end
      end
    end

    private
      def record_blockers(from:, by:)
        now = blocker_links.reload.pluck(:blocker_id)
        cards = Card.where(id: (now - from) | (from - now)).index_by(&:id)
        (now - from).each { |id| Event.record(:blocked, item: self, by: by, blocker: cards.fetch(id)) }
        (from - now).each { |id| Event.record(:unblocked, item: self, by: by, blocker: cards.fetch(id)) }
      end
  end
end
