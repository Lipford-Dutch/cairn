# Archiving takes a card off the board without deleting it; restoring puts it
# at the bottom of its column. A card in the trash comes out of it first.
module Card::Archiving
  extend ActiveSupport::Concern

  included do
    scope :active, -> { where(archived_at: nil, trashed_at: nil) }
    scope :archived, -> { where.not(archived_at: nil).where(trashed_at: nil) }
  end

  def archived?
    archived_at.present?
  end

  def archive!(by:)
    Access.new(by).change!(self)
    transaction do
      reload
      refuse_trashed!
      update!(archived_at: Time.current, position: nil)
      Card.write_order(Card.active.where(column_id: column_id).ordered.ids, column_id: column_id)
    end
    board.announce_change
    announce_blocked_boards
  end

  def restore!(by:)
    Access.new(by).change!(self)
    transaction do
      reload
      refuse_trashed!
      update!(archived_at: nil, position: Card.next_position(column_id: column_id))
    end
    board.announce_change
    announce_blocked_boards
  end

  private
    def refuse_trashed!
      raise NotAllowed, "that card is in the trash" if trashed?
    end
end
