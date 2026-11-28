# Whole-number order for records inside a parent: columns on a board, cards in
# a column, steps on a card. Positions run 0..n-1 with no gaps, and a unique
# index on [parent, position] makes two records in one place impossible.
# Reorders are rewritten inside the caller's transaction; SQLite takes the
# write lock when that transaction begins, so concurrent moves run one at a time.
module Positioned
  extend ActiveSupport::Concern

  included do
    scope :ordered, -> { order(:position, :id) }
  end

  class_methods do
    # Gives the records with these ids positions 0..n-1 in this order and moves
    # them under the parent (e.g. column_id: 3). Positions in the parent are
    # made negative first, so the unique index never sees a clash mid-update.
    def write_order(ids, parent)
      where(parent).where.not(position: nil).update_all("position = -1 - position")
      return if ids.empty?

      cases = ids.each_with_index.map { |id, index| "WHEN #{Integer(id)} THEN #{index}" }.join(" ")
      sets = parent.map { |key, value| "#{connection.quote_column_name(key)} = #{Integer(value)}" }
      where(id: ids).update_all(sets.push("position = CASE id #{cases} END").join(", "))
    end

    # The place to put the next record in a parent.
    def next_position(parent)
      (where(parent).maximum(:position) || -1) + 1
    end
  end
end
