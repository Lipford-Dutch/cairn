# Moving a card to a column and a place in it: drag and drop, the keyboard and
# the API all come here. The move reads the current order inside its
# transaction and rewrites the positions of both columns, so two people moving
# cards at once never lose one or put two in one place. A repeating card moved
# into a finishing column starts its next one (Card::Recurrence).
module Card::Placement
  extend ActiveSupport::Concern

  # Puts the card in the column at this position (0 is the top; past the end
  # means the bottom). The column must be on the card's board.
  def move_to(column, position:, by:)
    Access.new(by).change!(self)
    place_in(column, position: position, by: by)
  end

  # The move itself, without the access check: for Cairn acting on its own,
  # as when a linked pull request merges (GithubLink#complete_card!). by is
  # nil then, and a following repeat is made in the card creator's name.
  def place_in(column, position:, by:)
    raise ArgumentError, "a card moves only within its board" unless column.board_id == board_id

    moved_column = false
    transaction do
      reload
      raise ArgumentError, "an archived card cannot be moved" if archived?
      raise ArgumentError, "a card in the trash cannot be moved" if trashed?

      from = column_id
      moved_column = from != column.id
      ids = Card.active.where(column_id: column.id).where.not(id: id).ordered.ids
      ids.insert(position.to_i.clamp(0, ids.size), id)
      Card.write_order(ids, column_id: column.id)
      Card.write_order(Card.active.where(column_id: from).ordered.ids, column_id: from) unless from == column.id
      touch
      spawn_next_occurrence(by || created_by) if recurring? && moved_column && column.terminal?
      # Tells a chat linked to the project (Link v1, SPEC §12.4), in this transaction.
      Link::Outbox.card_moved(self, from: Column.find(from).name, to: column.name, by: by) if moved_column
    end
    reload
    SearchEntry.refresh(self) if moved_column # whether it is done follows its column
    column.automation&.apply_to!(self, by: by) if moved_column
    board.announce_change
    announce_blocked_boards if moved_column
    self
  end
end
