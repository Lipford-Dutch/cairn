# The events a card writes: created, moved to another column, archived.
# Moving and archiving take the member acting as by:, so they are recorded
# around those methods; the event is written in the same transaction.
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
  end
end
