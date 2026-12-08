# A line-by-line comparison of two texts, for a note's history: each line of
# the result is kept, added or removed. It is the longest common subsequence
# of the lines; texts too long to compare that way show as all removed then
# all added.
class NoteRevision::Diff
  Line = Data.define(:change, :text) do
    def kept? = change == :kept
    def added? = change == :added
    def removed? = change == :removed
  end

  # Lines times lines above this are not compared line by line.
  MAX_CELLS = 2_000_000

  def self.lines(before, after)
    new(before, after).lines
  end

  def initialize(before, after)
    @before = split(before)
    @after = split(after)
  end

  def lines
    return whole if @before.size * @after.size > MAX_CELLS

    table = lcs_table
    result = []
    i, j = 0, 0
    while i < @before.size && j < @after.size
      if @before[i] == @after[j]
        result << Line.new(:kept, @before[i])
        i += 1
        j += 1
      elsif table[i + 1][j] >= table[i][j + 1]
        result << Line.new(:removed, @before[i])
        i += 1
      else
        result << Line.new(:added, @after[j])
        j += 1
      end
    end
    result.concat(@before[i..].map { |text| Line.new(:removed, text) })
    result.concat(@after[j..].map { |text| Line.new(:added, text) })
  end

  def changed?
    @before != @after
  end

  private
    def split(text)
      text.to_s.gsub("\r\n", "\n").split("\n").map(&:rstrip)
    end

    def whole
      @before.map { |text| Line.new(:removed, text) } + @after.map { |text| Line.new(:added, text) }
    end

    # table[i][j]: the longest common subsequence of before[i..] and after[j..].
    def lcs_table
      table = Array.new(@before.size + 1) { Array.new(@after.size + 1, 0) }
      (@before.size - 1).downto(0) do |i|
        (@after.size - 1).downto(0) do |j|
          table[i][j] = @before[i] == @after[j] ? table[i + 1][j + 1] + 1 : [ table[i + 1][j], table[i][j + 1] ].max
        end
      end
      table
    end
end
