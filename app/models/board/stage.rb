# Where a column sits in a board's flow, by its position: the first column is
# waiting, the last is finished, anything between is in progress. A board
# needs two columns before its last one means finished, and three before any
# column means in progress (decided in M7; see docs/PLAN.md section 5).
module Board::Stage
  def self.of(position, last_position)
    if last_position.positive? && position == last_position then :finished
    elsif position.zero? then :waiting
    else :in_progress
    end
  end
end
