require "optparse"

# `bin/cairn import basecamp FILE --owner EMAIL`: imports a Basecamp JSON
# export bundle into a new Cairn project owned by the given member.
module Cairn
  class ImportCommand
    USAGE = <<~TEXT
      Usage:
        bin/cairn import basecamp FILE --owner EMAIL
    TEXT

    def initialize(argv, stdout: $stdout, stderr: $stderr)
      @argv = argv.dup
      @stdout = stdout
      @stderr = stderr
    end

    def run
      subcommand = @argv.shift
      return usage_error unless subcommand == "basecamp"

      owner_email = nil
      parser = OptionParser.new do |opts|
        opts.on("--owner EMAIL", "Email address of the Cairn member who owns the imported project") { |v| owner_email = v }
      end
      parser.parse!(@argv)

      file = @argv.first
      return usage_error unless @argv.size == 1 && file.present? && owner_email.present?

      owner = Member.active.person.find_by(email_address: owner_email.strip.downcase)
      unless owner
        @stderr.puts "cairn: no active person with email #{owner_email}"
        return 1
      end

      result = Cairn::Import::Basecamp.import(Pathname.new(file), owner: owner)
      @stdout.puts result.summary
      0
    rescue OptionParser::ParseError, Cairn::Import::Basecamp::Error => e
      @stderr.puts "cairn: #{e.message}"
      1
    end

    private
      def usage_error
        @stderr.puts USAGE
        2
      end
  end
end
