# How a board reads in a list (docs/DESIGN.md).
module BoardsHelper
  # Column breakdown for stacked distribution bar and inline counts ("5 To do · 0 Doing · 16 Done").
  def board_column_distribution(board)
    columns = board.columns.includes(:active_cards).to_a
    finishing = board.finishing_column(columns)
    columns.map do |column|
      {
        name: column.name,
        count: column.active_cards.size,
        stage: Board::Stage.for(column, columns: columns, finishing_column: finishing)
      }
    end
  end

  def board_summary(board)
    distribution = board_column_distribution(board)
    return "0 cards" if distribution.empty?

    distribution.map { |col| "#{col[:count]} #{col[:name]}" }.join(" · ")
  end

  # Semantic top accent tone for a Kanban column:
  # Done/Complete -> done (pine), Doing/In progress -> doing (amber),
  # Figuring it out/Review -> review (plum), Needs a vote -> vote (cobalt),
  # To do/Triage/other -> default (subtle border).
  def column_accent_tone(column)
    name = column.name.to_s.downcase
    return :done if Column::TERMINAL_NAMES.include?(name) || name.match?(/\b(done|complete|completed|finished|shipped)\b/)
    return :doing if name.match?(/\b(doing|in progress|working|active)\b/)
    return :review if name.match?(/\b(figuring it out|review|qa|testing)\b/)
    return :vote if name.match?(/\b(needs a vote|vote|decision|approval)\b/)
    return :done if column.terminal?

    :default
  end

  def done_column_date_group(card, today: Date.current)
    day = card.updated_at.in_time_zone.to_date
    if day >= today
      "Today"
    elsif day == today - 1.day
      "Yesterday"
    else
      "Earlier"
    end
  end
end
