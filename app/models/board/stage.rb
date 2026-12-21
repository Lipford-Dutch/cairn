# Where a column sits in a board's flow: the finishing column is finished
# (when the board has more than one column), the first column is waiting, and
# anything else is in progress.
module Board::Stage
  def self.of(position, last_position)
    if last_position.positive? && position == last_position then :finished
    elsif position.zero? then :waiting
    else :in_progress
    end
  end

  def self.for(column, columns:, finishing_column:)
    if columns.size > 1 && finishing_column && column.id == finishing_column.id then :finished
    elsif column.id == columns.first&.id then :waiting
    else :in_progress
    end
  end
end
