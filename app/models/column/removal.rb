# Removing a column. A column with cards needs another column on the same
# board to take them; they go to the bottom of it, in their order.
module Column::Removal
  extend ActiveSupport::Concern

  def remove(by:, cards_to: nil)
    board.check_change!(by)
    if cards.exists?
      raise ArgumentError, "say which column takes the cards" unless cards_to
      raise ArgumentError, "the cards must go to another column on this board" if cards_to == self || cards_to.board_id != board_id
    end

    transaction do
      hand_over_cards_to(cards_to) if cards_to
      board.update_columns(finishing_column_id: nil) if board.finishing_column_id == id
      destroy!
      Column.write_order(Column.where(board_id: board_id).ordered.ids, board_id: board_id)
    end
    board.announce_change
  end

  private
    def hand_over_cards_to(other)
      Card.write_order(other.active_cards.ids + active_cards.ids, column_id: other.id)
      cards.update_all(column_id: other.id)
    end
end
