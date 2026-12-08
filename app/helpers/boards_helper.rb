# How a board reads in a list (docs/DESIGN.md).
module BoardsHelper
  # Column breakdown for stacked distribution bar and inline counts ("5 To do · 0 Doing · 16 Done").
  def board_column_distribution(board)
    columns = board.columns.includes(:active_cards).to_a
    last = columns.size - 1
    columns.each_with_index.map do |column, index|
      {
        name: column.name,
        count: column.active_cards.size,
        stage: Board::Stage.of(index, last)
      }
    end
  end

  def board_summary(board)
    distribution = board_column_distribution(board)
    return "0 cards" if distribution.empty?

    distribution.map { |col| "#{col[:count]} #{col[:name]}" }.join(" · ")
  end
end
