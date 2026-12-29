# Every word typed must appear in the name or title, in any case.
module Search::WordMatching
  private
    def matching_words(scope, column)
      model = scope.model
      words.reduce(scope) do |narrowed, word|
        narrowed.where(model.arel_table[column].matches("%#{model.sanitize_sql_like(word)}%", "\\"))
      end
    end

    def words
      @words ||= query.downcase.split.first(Search::MAX_WORDS)
    end
end
