# `bin/cairn search rebuild`: drops the search index and fills it again from
# the records, for after a restore or if the index is ever in doubt.
module Cairn
  class SearchCommand
    USAGE = <<~TEXT
      Usage:
        bin/cairn search rebuild   Rebuild the search index from the records
    TEXT

    def initialize(argv, stdout: $stdout, stderr: $stderr)
      @argv, @stdout, @stderr = argv.dup, stdout, stderr
    end

    # Returns the exit status.
    def run
      return usage_error unless @argv == [ "rebuild" ]

      count = SearchEntry.rebuild!
      @stdout.puts "Indexed #{count} #{count == 1 ? "item" : "items"}"
      0
    end

    private
      def usage_error
        @stderr.puts USAGE
        2
      end
  end
end
