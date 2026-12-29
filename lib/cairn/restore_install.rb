require "json"
require "fileutils"
require "find"
require "pathname"
require_relative "data"

module Cairn
  # The last part of a restore (Cairn::Restore): putting the unpacked backup's
  # database, files and push keys in place, all three or, when interrupted,
  # the rest of them at the next start.
  #
  # Everything is made ready in a scratch folder in the data folder first.
  # Then a marker naming that folder is written in one step (MARKER), the
  # three are put in place, and the marker is removed. While it is there the
  # install is part old and part new, so anything that loads Cairn
  # (config/application.rb) finishes the job before it opens the database, or
  # does not start. Each step can be done again, or found done.
  #
  # Plain Ruby, as it runs before Rails does.
  class RestoreInstall
    MARKER = "restore-unfinished.json".freeze
    # Held by a restore as long as it runs, and let go by the system when it is
    # killed, so a Cairn that starts meanwhile waits rather than doing it too.
    LOCK = ".restore.lock".freeze
    SCRATCH = ".restore".freeze

    DATABASE = "database.sqlite3".freeze
    FILES = "files".freeze
    KEYS = "vapid.json".freeze

    # The three are not all in place. Cairn must not run until they are.
    class Unfinished < StandardError
      def initialize(cause)
        super("a restore stopped partway (#{cause.message}). Make sure the disk has room, then start Cairn again: " \
          "it finishes the restore first. Or restore a backup, such as the copy in #{Data.root.join("safety")}, with --replace")
      end
    end

    # A place the files cannot be moved to in one step. Said before anything changes.
    class Elsewhere < StandardError; end

    class << self
      # bin/cairn restore sets this: what it restores takes the place of what
      # an earlier restore could not finish.
      attr_accessor :superseding

      def marker
        Data.root.join(MARKER)
      end

      # Finishes what an interrupted restore left. Raises Unfinished when it
      # cannot.
      def finish_pending
        return unless marker.exist?

        # Gone by now when it was a restore still running, not one interrupted.
        locked do
          next unless pending&.finish

          remove_leftovers
          warn "cairn: finished a restore that had stopped partway"
        end
      rescue Unfinished => error
        raise unless superseding

        warn "cairn: #{error.message}"
      end

      # Runs the block holding the lock. With wait: false, returns false
      # without running it when another process holds it.
      def locked(wait: true)
        File.open(Data.root.join(LOCK), File::RDWR | File::CREAT, 0o600) do |file|
          return false unless file.flock(wait ? File::LOCK_EX : File::LOCK_EX | File::LOCK_NB)

          yield
        end
      end

      # Scratch folders left by restores that were killed. Only with the lock held.
      def remove_leftovers
        current = pending&.dir
        Data.root.glob("#{SCRATCH}*").select(&:directory?).each { |dir| FileUtils.rm_rf(dir) unless dir == current }
      rescue Unfinished
        nil # its marker cannot be read: leave everything where it is
      end

      private
        def pending
          return unless marker.exist?

          plan = JSON.parse(marker.read)
          new(Data.root.join(plan.fetch("scratch")), keys: plan.fetch("keys"),
            to: plan.fetch("to").transform_values { |path| Data.root.join(path).to_s })
        rescue JSON::ParserError, KeyError, SystemCallError => error
          raise Unfinished, error
        end
    end

    attr_reader :dir

    # dir: the scratch folder, inside the data folder. to: where each goes, by
    # name (DATABASE, FILES, KEYS). keys: whether the backup holds push keys.
    def initialize(dir, to:, keys:)
      @dir, @to, @keys = Pathname.new(dir), to, keys
    end

    # From here on it is finished, now or at the next start.
    def start
      FileUtils.mkdir_p(@dir.join(FILES))
      check_places
      save_to_disk(@dir)
      places = @to.transform_values { |path| Pathname.new(path).relative_path_from(Data.root).to_s }
      draft = @dir.join("marker")
      File.write(draft, JSON.generate("scratch" => @dir.basename.to_s, "keys" => @keys, "to" => places))
      save_to_disk(draft)
      File.rename(draft, self.class.marker)
      save_folder(Data.root)
      finish
    end

    def finish
      raise Errno::ENOENT, @dir.to_s unless @dir.directory?

      install_database
      set_aside_files
      place_files
      install_keys
      close
      true
    rescue SystemCallError, SQLite3::Exception => error
      raise Unfinished, error
    end

    private
      # A rename does not cross disks, so one that would could never finish.
      def check_places
        @to.values_at(FILES, KEYS).each do |path|
          FileUtils.mkdir_p(File.dirname(path))
          [ File.dirname(path), *(path if File.exist?(path)) ].each do |place|
            next if (File.symlink?(place) ? File.lstat(place) : File.stat(place)).dev == File.stat(@dir).dev

            raise Elsewhere, "#{place} is on another disk than #{Data.root}, so a restore cannot put it in place"
          end
        end
      end

      # Through SQLite's backup API, under SQLite's own locks: all of it or,
      # when killed, none of it. Renamed once done, so it is not done again
      # over what was written since.
      def install_database
        snapshot = @dir.join(DATABASE)
        return unless snapshot.exist?

        FileUtils.mkdir_p(File.dirname(@to[DATABASE]))
        live = SQLite3::Database.new(@to[DATABASE])
        live.busy_timeout = 10_000
        from = SQLite3::Database.new(snapshot.to_s, readonly: true)
        copy = SQLite3::Backup.new(live, "main", from, "main")
        result = copy.step(-1)
        unless result == SQLite3::Constants::ErrorCode::DONE
          raise SQLite3::Exception, "copying the database stopped early (SQLite code #{result})"
        end
        copy.finish
        copy = nil
        File.rename(snapshot, @dir.join("#{DATABASE}-installed"))
      ensure
        copy&.finish
        from&.close
        live&.close
      end

      # The old folder goes into the scratch folder, and so is removed with it.
      def set_aside_files
        return unless @dir.join(FILES).exist? && File.exist?(@to[FILES])

        File.rename(@to[FILES], @dir.join("files-before-#{@dir.glob("files-before-*").size}"))
      end

      def place_files
        return unless @dir.join(FILES).exist?

        FileUtils.mkdir_p(File.dirname(@to[FILES]))
        File.rename(@dir.join(FILES), @to[FILES])
      end

      # The backup's push keys, or none when it held none: keys left from
      # before would not be the restored install's.
      def install_keys
        if !@keys
          File.rename(@to[KEYS], @dir.join("#{KEYS}-before")) if File.exist?(@to[KEYS])
        elsif @dir.join(KEYS).exist?
          File.rename(@dir.join(KEYS), @to[KEYS])
        end
      end

      def close
        [ @dir, *@to.values.map { |path| File.dirname(path) } ].uniq.each { |folder| save_folder(folder) }
        File.delete(self.class.marker)
        save_folder(Data.root)
        FileUtils.rm_rf(@dir)
      end

      # On the disk itself, not only handed to the system, so that a marker
      # which survives a power cut names a folder which did too.
      def save_to_disk(path)
        Find.find(path.to_s) { |found| File.directory?(found) ? save_folder(found) : File.open(found, "r+b", &:fsync) }
      end

      # Not every system can do this for a folder (Windows cannot).
      def save_folder(path)
        File.open(path.to_s, &:fsync)
      rescue SystemCallError
        nil
      end
  end
end
