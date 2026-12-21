# An archived board leaves the Project Hub, hill chart, What is next and move
# destinations, and is read-only until restored.
module Board::Archiving
  extend ActiveSupport::Concern

  included do
    scope :active, -> { where(archived_at: nil) }
    scope :archived, -> { where.not(archived_at: nil) }
  end

  def archived?
    archived_at.present?
  end

  def archive!(by:)
    check_change!(by)
    now = Time.current
    transaction do
      update!(archived_at: now)
      WorkRequest.where(item_type: "Card", item_id: cards.select(:id)).unfinished
        .update_all(status: "cancelled", reason: "its board was archived", ended_at: now, updated_at: now)
    end
    announce_change
  end

  def restore!(by:)
    Access.new(by).change!(project)
    raise NotAllowed, "this board is not archived" unless archived?

    update!(archived_at: nil)
    announce_change
  end
end
