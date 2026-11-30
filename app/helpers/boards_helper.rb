# How a board reads in a list (docs/DESIGN.md section 7).
module BoardsHelper
  # "3 cards · 1 in Doing": its active cards, then those in each column between
  # the first and the last (Board::Stage), where there are any.
  def board_summary(board)
    columns = board.columns.includes(:active_cards).to_a
    last = columns.size - 1
    in_progress = columns.each_with_index.filter_map do |column, index|
      count = column.active_cards.size
      "#{count} in #{column.name}" if count.positive? && Board::Stage.of(index, last) == :in_progress
    end
    total = columns.sum { |column| column.active_cards.size }
    [ pluralize(total, "card"), *in_progress ].join(" · ")
  end
end
