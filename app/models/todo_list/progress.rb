# How far through a list is: done of total, and as a whole percentage.
TodoList::Progress = Data.define(:done, :total) do
  def percent
    total.zero? ? 0 : (done * 100 / total)
  end

  def to_s
    "#{done} of #{total} done"
  end
end
