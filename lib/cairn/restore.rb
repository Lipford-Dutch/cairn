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
# In the same step as the data is put back, before the app serves a request
# or runs a job, every active Link v1 connection is paused, and so is every
# active outbound webhook (Link v1 SPEC §6.3), so a restored copy can
# never post as the live install. keep_connections: true (bin/cairn restore
# --keep-connections) skips that, for a genuine recovery of the live install.
# Sessions from before they had tokens are ended either way.
#
# The two event feeds never give out an id again that a program may already
# have read past: before the backup's database is put in place, its next ids
# are moved on to the time of the restore in milliseconds, or past the last
# one used here if that is higher. That also holds on a machine that never
# saw the old ids, as long as its clock is not behind them.
#
# The database is copied in with SQLite's backup API, page by page under
# SQLite's own locks, so a running app sees the restored data rather than a
# file swapped under it; stopping the app first is still the safer way and
# what docs/DEPLOY.md says. Stored files and push keys are swapped in whole.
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

    # Returns { manifest:, safety_copy:, paused: } (safety_copy is nil when
    # there was nothing to keep; paused counts the connections and webhooks
    # paused, and is nil with keep_connections).
    def run
      Dir.mktmpdir(".restore", Cairn::Data.root.tap(&:mkpath)) do |dir|
        unpack(dir)
        manifest = check(dir)
        safety = keep_safety_copy if existing_data?
        move_feed_ids_on(dir)
        put_back(dir)
        end_numbered_sessions
        paused = pause_outbound unless @keep_connections
        { manifest: manifest, safety_copy: safety, paused: paused }
      end
    end

    private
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
      end

      def newest_known
        ActiveRecord::Base.connection_pool.migration_context.migrations.last.version
      end

      def existing_data?
        files = Pathname.new(Backup.files_root)
        (ActiveRecord::Base.connection.table_exists?(:members) && Member.exists?) ||
          (files.directory? && files.glob("**/*").any?(&:file?))
      end

      def keep_safety_copy
        raise Refused, "this install already has data; add --replace to replace it (a safety copy is kept first)" unless @replace
        path = Cairn::Data.root.join("safety", "before-restore-#{@now.strftime("%Y%m%d-%H%M%S")}.tar.gz")
        path.dirname.mkpath
        Backup.write(path.to_s)
        path.to_s
      end

      # In the unpacked database, so there is no moment, not even after a
      # restore that fails halfway, when the ids could start over.
      def move_feed_ids_on(dir)
        past = [ (Time.now.to_f * 1000).to_i, *ids_given_out ].max
        db = SQLite3::Database.new(File.join(dir, Backup::DATABASE))
        FEEDS.each do |table|
          highest = [ past, db.get_first_value("SELECT seq FROM sqlite_sequence WHERE name = ?", [ table ]).to_i ].max
          db.execute("DELETE FROM sqlite_sequence WHERE name = ?", [ table ])
          db.execute("INSERT INTO sqlite_sequence (name, seq) VALUES (?, ?)", [ table, highest ])
        end
      ensure
        db&.close
      end

      # The last id each feed gave out here: none in a data folder that has no
      # database yet, or one from before the feeds.
      def ids_given_out
        tables = FEEDS.select { |table| ActiveRecord::Base.connection.table_exists?(table) }
        tables.empty? ? [] : Sequence.where(name: tables).pluck(:seq)
      end

      # Ends the sessions a backup from before sessions.token holds: their
      # cookies are their numbers, and since it was made a number may have been
      # given to another browser, which would then be signed in as someone else.
      def end_numbered_sessions
        connection = ActiveRecord::Base.connection
        return unless connection.table_exists?(:sessions)

        numbered = "SELECT id FROM sessions"
        numbered += " WHERE token IS NULL" if connection.column_exists?(:sessions, :token)
        if connection.table_exists?(:push_subscriptions)
          connection.execute("DELETE FROM push_subscriptions WHERE session_id IN (#{numbered})")
        end
        connection.execute("DELETE FROM sessions WHERE id IN (#{numbered})")
      end

      # Pauses what would post to other apps: Link v1 connections (status
      # paused, reason restore) and outbound webhooks (paused_by_restore_at),
      # so each says why and /admin can resume them all. Tables an older backup
      # does not have yet hold nothing to pause.
      def pause_outbound
        connection = ActiveRecord::Base.connection
        connections = connection.table_exists?(:link_connections) ? Link::Connection.pause_all_for_restore!(now: @now) : 0
        webhooks = if connection.table_exists?(:webhooks)
          # An older backup has no column to say why: its migration, which runs
          # when Cairn starts, finds it here already.
          connection.add_column(:webhooks, :paused_by_restore_at, :datetime, if_not_exists: true)
          Webhook.reset_column_information
          Webhook.active.update_all(active: false, updated_at: @now, paused_by_restore_at: @now)
        else
          0
        end
        { connections: connections, webhooks: webhooks }
      end

      def put_back(dir)
        copy_database(File.join(dir, Backup::DATABASE))
        swap(File.join(dir, Backup::FILES), Backup.files_root, dir)
        put_back_keys(File.join(dir, Backup::KEYS), dir)
      end

      # The backup's push keys, or none when it held none: keys left from
      # before would not be the restored install's. The old ones are moved
      # into the scratch folder (and the safety copy holds them).
      def put_back_keys(keys, dir)
        if File.exist?(keys)
          File.rename(keys, Backup.keys_path)
        elsif File.exist?(Backup.keys_path)
          File.rename(Backup.keys_path, File.join(dir, "#{Backup::KEYS}-before"))
        end
      end

      def copy_database(snapshot)
        ActiveRecord::Base.connection_handler.clear_all_connections!(:all)
        live = SQLite3::Database.new(Backup.database_path)
        live.busy_timeout = 10_000
        from = SQLite3::Database.new(snapshot, readonly: true)
        copy = SQLite3::Backup.new(live, "main", from, "main")
        result = copy.step(-1)
        raise Refused, "copying the database stopped early (SQLite code #{result})" unless result == SQLite3::Constants::ErrorCode::DONE
      ensure
        copy&.finish
        from&.close
        live&.close
        ActiveRecord::Base.connection_handler.connection_pool_list(:all).each(&:clear_query_cache)
      end

      # Puts the restored files folder where the live one is, the old one moved
      # aside into the scratch folder (and so removed with it).
      def swap(restored, live, dir)
        FileUtils.mkdir_p(restored)
        FileUtils.mkdir_p(File.dirname(live))
        File.rename(live, File.join(dir, "files-before")) if File.exist?(live)
        File.rename(restored, live)
      end
  end
end
