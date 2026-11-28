# `bin/pmb backup FILE` and `bin/pmb restore FILE [--replace]` (M12). FILE
# may be `-` for stdout or stdin, which is how docs/DEPLOY.md copies a backup
# out of the container and back in. Progress goes to stderr.
module Pmb
  class BackupCommand
    USAGE = <<~TEXT
      Usage:
        bin/pmb backup FILE              Write a backup of the databases, files and push keys (- for stdout)
        bin/pmb restore FILE [--replace] Restore a backup (- for stdin); --replace to replace data already here
    TEXT

    def initialize(command, argv, stdin: $stdin, stdout: $stdout, stderr: $stderr)
      @command, @argv, @stdin, @stdout, @stderr = command, argv.dup, stdin, stdout, stderr
    end

    # Returns the exit status.
    def run
      file = @argv.reject { |arg| arg == "--replace" }
      return usage_error unless file.size == 1 && (@command == "restore" || @argv.size == 1)

      @command == "backup" ? backup(file.first) : restore(file.first)
    rescue Pmb::Backup::Failed, Pmb::Restore::Refused => e
      @stderr.puts "pmb: #{e.message}"
      1
    end

    private
      def backup(file)
        counts = file == "-" ? Pmb::Backup.write(io: @stdout) : Pmb::Backup.write(file)
        @stderr.puts "Backed up the database and #{counts[:files]} #{counts[:files] == 1 ? "file" : "files"} " \
          "(#{ActiveSupport::NumberHelper.number_to_human_size(counts[:bytes])})#{" to #{file}" unless file == "-"}"
        0
      end

      def restore(file)
        result = Pmb::Restore.run(file == "-" ? @stdin.binmode : file, replace: @argv.include?("--replace"))
        @stderr.puts "Kept a safety copy of what was here in #{result[:safety_copy]}" if result[:safety_copy]
        @stderr.puts "Restored the backup made #{result[:manifest]["made_at"]} by pmb #{result[:manifest]["pmb_version"]}. " \
          "Restart pmb now; it brings an older database up to date as it starts."
        0
      end

      def usage_error
        @stderr.puts USAGE
        2
      end
  end
end
