# `bin/cairn backup FILE` and `bin/cairn restore FILE [--replace]` (M12). FILE
# may be `-` for stdout or stdin, which is how docs/DEPLOY.md copies a backup
# out of the container and back in. Progress goes to stderr.
module Cairn
  class BackupCommand
    USAGE = <<~TEXT
      Usage:
        bin/cairn backup FILE              Write a backup of the databases, files and push keys (- for stdout)
        bin/cairn restore FILE [--replace] [--keep-connections]
                                           Restore a backup (- for stdin); --replace to replace data already here.
                                           Connected apps and webhooks are paused unless --keep-connections
    TEXT

    def initialize(command, argv, stdin: $stdin, stdout: $stdout, stderr: $stderr)
      @command, @argv, @stdin, @stdout, @stderr = command, argv.dup, stdin, stdout, stderr
    end

    # Returns the exit status.
    def run
      file = @argv.reject { |arg| arg.in?(%w[ --replace --keep-connections ]) }
      return usage_error unless file.size == 1 && (@command == "restore" || @argv.size == 1)

      @command == "backup" ? backup(file.first) : restore(file.first)
    rescue Cairn::Backup::Failed, Cairn::Restore::Refused, Cairn::RestoreInstall::Error => e
      @stderr.puts "cairn: #{e.message}"
      1
    end

    private
      def backup(file)
        counts = file == "-" ? Cairn::Backup.write(io: @stdout) : Cairn::Backup.write(file)
        @stderr.puts "Backed up the database and #{counts[:files]} #{counts[:files] == 1 ? "file" : "files"} " \
          "(#{ActiveSupport::NumberHelper.number_to_human_size(counts[:bytes])})#{" to #{file}" unless file == "-"}"
        0
      end

      def restore(file)
        result = Cairn::Restore.run(file == "-" ? @stdin.binmode : file, replace: @argv.include?("--replace"),
          keep_connections: @argv.include?("--keep-connections"))
        @stderr.puts "Kept a safety copy of what was here in #{result[:safety_copy]}" if result[:safety_copy]
        @stderr.puts "This took the place of a restore that had stopped partway, so no new safety copy was made; " \
          "the ones from before are in #{Cairn::Data.root.join("safety")}" if result[:superseded]
        @stderr.puts <<~TEXT if result[:ids_unsure]
          WARNING: the last event id given out here could not be read, so new ones go on from this machine's clock (now #{Time.now.utc.iso8601}).
          If that is behind, programs following GET /api/events miss what happens from now on: set the clock and restore again,
          or have each start again without its cursor (docs/AGENTS-API.md, "What happened").
        TEXT
        if (paused = result[:paused]) && (paused[:connections] + paused[:webhooks]).positive?
          @stderr.puts "Paused #{paused[:connections]} connected #{paused[:connections] == 1 ? "app" : "apps"} and #{paused[:webhooks]} " \
            "#{paused[:webhooks] == 1 ? "webhook" : "webhooks"} so this copy cannot post as the live install; resume them in Cairn if it is the live one."
        end
        @stderr.puts "Restored the backup made #{result[:manifest]["made_at"]} by Cairn #{result[:manifest]["cairn_version"] || result[:manifest]["pmb_version"]}. " \
          "Restart Cairn now; it brings an older database up to date as it starts."
        0
      end

      def usage_error
        @stderr.puts USAGE
        2
      end
  end
end
