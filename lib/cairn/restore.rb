require "rubygems/package"
require "zlib"
require "json"
require "open3"

# `bin/cairn restore`: puts a backup from Cairn::Backup back (M12).
#
# The backup is unpacked and checked (its manifest, its paths, SQLite's
# integrity check, Cairn's tables) before anything is touched. An install that already has
# people or files is replaced only when asked (replace: true), and then a
# safety copy of it is written first, to safety/ in the data folder.
#
# Before the backup's database is put in place, every active Link v1
# connection in it is paused, and so is every active outbound webhook (Link v1
# SPEC §6.3), so a restored copy can never post as the live install, not even
# when the restore fails partway. keep_connections: true (bin/cairn restore
# --keep-connections) skips that, for a genuine recovery of the live install.
# Sessions from before they had tokens are ended there too, either way.
#
# The two event feeds never give out an id again that a program may already
# have read past: before the backup's database is put in place, its next ids
# are moved on to the time of the restore in milliseconds, or past the last
# one used here if that is higher. That also holds on a machine that never
# saw the old ids, as long as its clock is not behind them.
#
# It runs only when nothing else has the data open, and the database, stored
# files and push keys go in together: Cairn::RestoreInstall sees to both, and
# finishes, before the next start, what was interrupted.
module Cairn
  class Restore
    class Refused < StandardError; end

    # What a backup made before the rename calls its manifest: the one file a
    # person cannot make again, so it is still read.
    LEGACY_MANIFEST = "pmb-backup.json".freeze

    # Unpacking stops before it would leave less than this free in the data
    # folder, so a backup that unpacks far larger than it is (a gzip bomb)
    # is refused rather than filling the disk.
    RESERVE = 256 * 1024 * 1024
    # The ceiling when the free space cannot be read.
    FALLBACK_CEILING = 64 * 1024 * 1024 * 1024

    # Tables every Cairn database has had since the first release.
    CAIRN_TABLES = %w[ schema_migrations members projects memberships ].freeze

    # What programs read past a cursor that is an id: GET /api/events and Link
    # v1's pull feed.
    FEEDS = %w[ events link_events ].freeze

    # SQLite's own table of the highest id each table has given out, rows
    # deleted since included.
    class Sequence < ActiveRecord::Base
      self.table_name = "sqlite_sequence"
    end

    def self.run(source, replace: false, keep_connections: false, now: Time.now.utc)
      new(source, replace: replace, keep_connections: keep_connections, now: now).run
    end

    # source: a path, or an IO (for `-`, stdin).
    def initialize(source, replace:, now:, keep_connections: false)
      @source, @replace, @now, @keep_connections = source, replace, now, keep_connections
    end

    # Returns { manifest:, safety_copy:, paused:, superseded: } (safety_copy is
    # nil when there was nothing to keep; paused counts the connections and
    # webhooks paused, and is nil with keep_connections; superseded is true
    # when this took the place of a restore that could not be finished).
    def run
      RestoreInstall.alone { restore }
    rescue RestoreInstall::Unfinished
      raise
    rescue RestoreInstall::Error => e
      raise Refused, e.message
    rescue SystemCallError => e
      raise Refused, "the restore could not go ahead, and nothing was changed: #{e.message}"
    end

    private
      def restore
        dir = RestoreInstall.new_staging
        unpack(dir)
        manifest = check(dir)
        superseded = superseding?
        safety = keep_safety_copy if !superseded && existing_data?
        move_feed_ids_on(dir)
        end_numbered_sessions(dir)
        paused = pause_outbound(dir) unless @keep_connections
        put_back(dir)
        { manifest: manifest, safety_copy: safety, paused: paused, superseded: superseded }
      ensure
        # Renamed by now, if it got as far as being put in place.
        RestoreInstall.remove(dir) if dir
      end

      # Over a restore that could not be finished there is no safety copy to
      # make: what is here is half of one state and half of another, and the
      # data from before is in the copy that restore made.
      def superseding?
        return false if RestoreInstall.pending.empty?
        raise Refused, "an earlier restore stopped partway; add --replace to restore this backup in its place" unless @replace

        true
      end

      def unpack(dir)
        left = ceiling(dir)
        open_source do |io|
          Gem::Package::TarReader.new(Zlib::GzipReader.new(io)).each do |entry|
            name = entry.full_name
            raise Refused, "the backup holds an unsafe path: #{name}" unless safe?(name)
            left -= entry.header.size
            raise Refused, "the backup unpacks to more than there is room for in #{Cairn::Data.root}" if left.negative?
            target = File.join(dir, name)
            if entry.directory?
              FileUtils.mkdir_p(target)
            elsif entry.file?
              FileUtils.mkdir_p(File.dirname(target))
              File.open(target, "wb", 0o600) { |out| IO.copy_stream(entry, out) }
            else
              raise Refused, "the backup holds something that is not a file: #{name}"
            end
          end
        end
      rescue Zlib::Error, Gem::Package::Error, EOFError => e
        raise Refused, "that is not a Cairn backup (#{e.message})"
      end

      # How many bytes may be unpacked: the free space less RESERVE.
      def ceiling(dir)
        free = free_bytes(dir)
        free ? [ free - RESERVE, 0 ].max : FALLBACK_CEILING
      end

      # From df -Pk, which Linux, macOS and the image all have: the 4th field
      # of its 2nd line is the space available, in kilobytes.
      def free_bytes(dir)
        out, status = Open3.capture2("df", "-Pk", dir.to_s)
        kilobytes = out.lines[1]&.split&.at(3)
        Integer(kilobytes, 10) * 1024 if status.success? && kilobytes&.match?(/\A\d+\z/)
      rescue SystemCallError
        nil
      end

      def open_source(&block)
        @source.respond_to?(:read) ? yield(@source) : File.open(@source, "rb", &block)
      rescue Errno::ENOENT
        raise Refused, "no backup at #{@source}"
      end

      # Only the names a backup holds, with no way out of the scratch folder.
      def safe?(name)
        parts = name.chomp("/").split("/")
        return false if name.start_with?("/") || parts.empty? || parts.any? { |part| part.empty? || part == "." || part == ".." }
        parts.first == Backup::FILES || [ Backup::MANIFEST, LEGACY_MANIFEST, Backup::DATABASE, Backup::KEYS ].include?(name)
      end

      def check(dir)
        manifest_path = File.join(dir, Backup::MANIFEST)
        manifest_path = File.join(dir, LEGACY_MANIFEST) unless File.exist?(manifest_path)
        manifest = JSON.parse(File.read(manifest_path))
        raise Refused, "that is not a Cairn backup (its manifest is not a JSON object)" unless manifest.is_a?(Hash)
        raise Refused, "that backup is format #{manifest["format"]}; this Cairn reads format #{Backup::FORMAT}" unless manifest["format"] == Backup::FORMAT
        files = File.join(dir, Backup::FILES)
        raise Refused, "that is not a Cairn backup (its #{Backup::FILES} is not a folder)" if File.exist?(files) && !File.directory?(files)
        db = SQLite3::Database.new(File.join(dir, Backup::DATABASE), readonly: true)
        result = db.get_first_value("PRAGMA integrity_check")
        raise Refused, "the backup's database is damaged: #{result}" unless result == "ok"
        check_tables(db)
        manifest
      rescue Errno::ENOENT, JSON::ParserError
        raise Refused, "that is not a Cairn backup (no #{Backup::MANIFEST} or #{Backup::DATABASE})"
      rescue SQLite3::Exception => e
        raise Refused, "the backup's database cannot be read: #{e.message}"
      ensure
        db&.close
      end

      # A sound SQLite file can still be another program's: Cairn's has these.
      def check_tables(db)
        tables = db.execute("SELECT name FROM sqlite_master WHERE type = 'table'").flatten
        missing = CAIRN_TABLES - tables
        raise Refused, "the backup's database is not Cairn's (it has no #{missing.join(", ")} table)" if missing.any?

        newest = db.get_first_value("SELECT MAX(version) FROM schema_migrations").to_s
        raise Refused, "the backup's database is not Cairn's (it was never set up)" if newest.empty?
        raise Refused, "that backup was made by a newer Cairn than this one (#{Cairn::VERSION}); update Cairn first" if newest.to_i > newest_known
        @schema = newest
      end

      def newest_known
        ActiveRecord::Base.connection_pool.migration_context.migrations.last.version
      end

      def existing_data?
        files = Pathname.new(Backup.files_root)
        (ActiveRecord::Base.connection.table_exists?(:members) && Member.exists?) ||
          (files.directory? && files.glob("**/*").any?(&:file?))
      rescue ActiveRecord::ActiveRecordError, SQLite3::Exception => e
        raise Refused, "the database here cannot be read, so no safety copy can be made of it (#{e.message}). " \
          "To restore without one, move #{Backup.database_path} out of the data folder first. Event ids then go on from this machine's clock, so check that it is right"
      end

      def keep_safety_copy
        raise Refused, "this install already has data; add --replace to replace it (a safety copy is kept first)" unless @replace
        path = Cairn::Data.root.join("safety", "before-restore-#{@now.strftime("%Y%m%d-%H%M%S")}.tar.gz")
        path.dirname.mkpath
        Backup.write(path.to_s)
        # What it copies is deleted next, so it has to be on the disk by name.
        [ path.dirname, Cairn::Data.root ].each { |folder| Cairn::Disk.sync_folder(folder) }
        path.to_s
      end

      # In the unpacked database, so there is no moment, not even after a
      # restore that fails halfway, when the ids could start over.
      def move_feed_ids_on(dir)
        past = [ (Time.now.to_f * 1000).to_i, *ids_given_out ].max
        @floor = past
        db = SQLite3::Database.new(File.join(dir, Backup::DATABASE))
        FEEDS.each do |table|
          highest = [ past, db.get_first_value("SELECT seq FROM sqlite_sequence WHERE name = ?", [ table ]).to_i ].max
          @floor = [ @floor, highest ].max
          db.execute("DELETE FROM sqlite_sequence WHERE name = ?", [ table ])
          db.execute("INSERT INTO sqlite_sequence (name, seq) VALUES (?, ?)", [ table, highest ])
        end
      ensure
        db&.close
      end

      # The last id each feed gave out here: none in a data folder that has no
      # database yet, or one from before the feeds. Over an unfinished restore,
      # what its plan says, as the database it left may be damaged; without a
      # sound plan, only what that database still tells.
      def ids_given_out
        return ids_in_database if RestoreInstall.pending.empty?

        floor = RestoreInstall.pending_floor
        return [ floor ] if floor

        ids = begin
          ids_in_database
        rescue ActiveRecord::ActiveRecordError, SQLite3::Exception
          []
        end
        warn_of_ids if ids.empty?
        ids
      end

      # Here and not in the result: from the commit point on, a restore that is
      # killed is finished by a start that cannot know this.
      def warn_of_ids
        warn <<~TEXT
          WARNING: the last event id given out here could not be read, so new ones go on from this machine's clock (now #{Time.now.utc.iso8601}).
          If that is behind, programs following GET /api/events miss what happens from now on: set the clock and restore again,
          or have each start again without its cursor (docs/AGENTS-API.md, "What happened").
        TEXT
      end

      def ids_in_database
        tables = FEEDS.select { |table| ActiveRecord::Base.connection.table_exists?(table) }
        tables.empty? ? [] : Sequence.where(name: tables).pluck(:seq)
      end

      # Ends the sessions a backup from before sessions.token holds: their
      # cookies are their numbers, and since it was made a number may have been
      # given to another browser, which would then be signed in as someone else.
      def end_numbered_sessions(dir)
        change_unpacked(dir) do |db, columns|
          next if columns.("sessions").empty?

          numbered = "SELECT id FROM sessions"
          numbered += " WHERE token IS NULL" if columns.("sessions").include?("token")
          db.execute("DELETE FROM push_subscriptions WHERE session_id IN (#{numbered})") if columns.("push_subscriptions").any?
          db.execute("DELETE FROM sessions WHERE id IN (#{numbered})")
        end
      end

      # Pauses, in the unpacked database, what would post to other apps: Link
      # v1 connections (status paused, reason restore) and outbound webhooks
      # (paused_by_restore_at), so each says why and /admin can resume them
      # all. One already paused keeps its reason, so resuming what the restore
      # paused never resumes it. Tables an older backup does not have yet hold
      # nothing to pause.
      def pause_outbound(dir)
        now = @now.getutc.strftime("%Y-%m-%d %H:%M:%S.%6N") # as Rails writes one
        connections = webhooks = 0
        change_unpacked(dir) do |db, columns|
          if columns.("link_connections").any?
            db.execute("UPDATE link_connections SET status = 'paused', status_reason = 'restore', paused_at = ?, updated_at = ? WHERE status = 'active'", [ now, now ])
            connections = db.changes
          end
          if columns.("webhooks").any?
            # An older backup has no column to say why: its migration, which runs
            # when Cairn starts, finds it here already.
            db.execute("ALTER TABLE webhooks ADD COLUMN paused_by_restore_at datetime(6)") unless columns.("webhooks").include?("paused_by_restore_at")
            db.execute("UPDATE webhooks SET active = 0, paused_by_restore_at = ?, updated_at = ? WHERE active = 1", [ now, now ])
            webhooks = db.changes
          end
        end
        { connections: connections, webhooks: webhooks }
      end

      # Changes the backup's database before it is put in place, all or
      # nothing. Yields it, and the names of a table's columns: none when an
      # older backup does not have the table.
      def change_unpacked(dir)
        db = SQLite3::Database.new(File.join(dir, Backup::DATABASE))
        db.transaction { yield db, ->(table) { db.table_info(table).map { |column| column["name"] } } }
      ensure
        db&.close
      end

      def put_back(dir)
        places = RestoreInstall.places(RestoreInstall.env)
        unless places.values == [ Backup.database_path, Backup.files_root, Backup.keys_path ].map(&:to_s)
          raise Refused, "this Cairn keeps its database or files somewhere other than #{Cairn::Data.root} (is DATABASE_URL set?), so a restore cannot put them in place"
        end
        ActiveRecord::Base.connection_handler.clear_all_connections!(:all)
        RestoreInstall.new(dir).start(schema: @schema, floor: @floor)
      ensure
        ActiveRecord::Base.connection_handler.connection_pool_list(:all).each(&:clear_query_cache)
      end
  end
end
