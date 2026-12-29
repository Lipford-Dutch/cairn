require "rubygems/package"
require "zlib"
require "json"
require "fileutils"

# `bin/cairn backup`: one .tar.gz holding everything an install needs back
# (M12). Safe while the app runs:
#
# - database.sqlite3: the main database, copied with SQLite's VACUUM INTO,
#   which reads one consistent snapshot however busy the app is.
# - files/: the stored attachments, copied after the snapshot, so every file
#   the snapshot refers to is there (a file deleted in between was on its way
#   out anyway).
# - vapid.json: the push keys (M10), when there are any.
# - cairn-backup.json: what made it, and when.
#
# The cache, queue and cable databases are left out: they hold nothing that
# cannot be made again, and Cairn makes them empty on start.
module Cairn
  class Backup
    FORMAT = 1
    MANIFEST = "cairn-backup.json".freeze
    DATABASE = "database.sqlite3".freeze
    FILES = "files".freeze
    KEYS = "vapid.json".freeze
    BACKUPS_DIR = "backups".freeze
    NIGHTLY_GLOB = "cairn-backup-*.tar.gz".freeze
    KEEP_NIGHTLY = 14
    STREAM_CHUNK = 64 * 1024

    NightlyInfo = ::Data.define(:path, :filename, :bytes, :ran_at, :count)

    class Failed < StandardError; end

    # Buffers compressed bytes from Zlib::GzipWriter into fixed-size chunks
    # yielded straight to an HTTP response body without holding the archive in
    # memory or writing a whole .tar.gz to disk.
    class ChunkWriter
      def initialize(yielder, chunk_size = STREAM_CHUNK)
        @yielder = yielder
        @chunk_size = chunk_size
        @buffer = +"".b
      end

      def write(data)
        bytes = data.to_s.b
        @buffer << bytes
        while @buffer.bytesize >= @chunk_size
          @yielder << @buffer.slice!(0, @chunk_size)
        end
        bytes.bytesize
      end

      def flush
        @yielder << @buffer.slice!(0, @buffer.bytesize) unless @buffer.empty?
        self
      end
    end

    def self.database_path
      ActiveRecord::Base.connection_db_config.database
    end

    def self.files_root
      ActiveStorage::Blob.service.root
    end

    def self.keys_path
      Cairn::Data.path(KEYS)
    end

    def self.backups_dir
      Cairn::Data.root.join(BACKUPS_DIR)
    end

    # Writes the backup to path, or to io when given (for `-`, stdout).
    # Returns the counts of what went in.
    def self.write(path = nil, io: nil)
      new.write(path, io: io)
    end

    # Takes a consistent SQLite snapshot up front (raising Failed before any
    # response headers are sent), then returns an Enumerator that streams the
    # gzipped tar archive in chunks and deletes the snapshot when done or cut
    # short.
    def self.open_stream(chunk_size: STREAM_CHUNK)
      new.open_stream(chunk_size: chunk_size)
    end

    # Writes a timestamped nightly backup into CAIRN_DATA/backups/ and prunes
    # older archives beyond `keep`.
    def self.write_nightly(keep: KEEP_NIGHTLY, now: Time.now.utc)
      dir = backups_dir
      FileUtils.mkdir_p(dir)
      File.chmod(0o700, dir)

      base = "cairn-backup-#{now.utc.strftime("%Y%m%d-%H%M%S")}"
      path = dir.join("#{base}.tar.gz")
      suffix = 1
      while path.exist?
        path = dir.join("#{base}-#{suffix}.tar.gz")
        suffix += 1
      end

      counts = write(path.to_s)
      prune_nightly(keep: keep)
      { path: path.to_s, bytes: path.size, counts: counts }
    rescue SystemCallError => e
      raise Failed, "the backup could not be written: #{e.message}"
    end

    def self.nightly_backups
      dir = backups_dir
      return [] unless dir.directory?

      dir.glob(NIGHTLY_GLOB).select(&:file?).sort_by { |p| p.basename.to_s }.reverse
    end

    def self.latest_nightly
      files = nightly_backups
      return nil if files.empty?

      latest = files.first
      ran_at = parse_nightly_time(latest.basename.to_s) || latest.mtime.utc
      NightlyInfo.new(
        path: latest.to_s,
        filename: latest.basename.to_s,
        bytes: latest.size,
        ran_at: ran_at,
        count: files.size
      )
    end

    def self.prune_nightly(keep: KEEP_NIGHTLY)
      nightly_backups.drop(keep).each do |old_file|
        old_file.delete
      rescue Errno::ENOENT
        next
      end
    end

    def self.parse_nightly_time(filename)
      match = /\Acairn-backup-(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})(\d{2})(?:-\d+)?\.tar\.gz\z/.match(filename)
      return nil unless match

      Time.utc(*match.captures.map(&:to_i))
    rescue ArgumentError
      nil
    end
    private_class_method :parse_nightly_time

    # Raises Failed, with a sentence, when the database cannot be read or the
    # backup cannot be written.
    def write(path, io: nil)
      Dir.mktmpdir("cairn-backup", Cairn::Data.root.tap(&:mkpath)) do |dir|
        snapshot = File.join(dir, DATABASE)
        take_snapshot(snapshot)
        io ? archive(io, snapshot) : write_file(path, snapshot)
      end
    rescue SystemCallError => e
      raise Failed, "the backup could not be written: #{e.message}"
    end

    def open_stream(chunk_size: STREAM_CHUNK)
      dir = Dir.mktmpdir("cairn-backup", Cairn::Data.root.tap(&:mkpath))
      snapshot = File.join(dir, DATABASE)
      begin
        take_snapshot(snapshot)
      rescue StandardError
        FileUtils.rm_rf(dir)
        raise
      end

      Enumerator.new do |yielder|
        writer = ChunkWriter.new(yielder, chunk_size)
        archive(writer, snapshot)
      ensure
        FileUtils.rm_rf(dir)
      end
    rescue SystemCallError => e
      raise Failed, "the backup could not be written: #{e.message}"
    end

    private
      def take_snapshot(target)
        source = self.class.database_path
        raise Failed, "there is no database at #{source}; is CAIRN_DATA set to this install's data folder?" unless File.file?(source)

        db = SQLite3::Database.new(source, readonly: true)
        db.busy_timeout = 10_000
        db.execute("VACUUM INTO ?", [ target ])
      rescue SQLite3::Exception => e
        raise Failed, "the database at #{source} cannot be read: #{e.message}"
      ensure
        db&.close
      end

      # Written beside the target and renamed, so a half-made file is never left
      # under the name asked for.
      def write_file(path, snapshot)
        raise Failed, "#{path} already exists" if File.exist?(path)
        raise Failed, "there is no folder #{File.dirname(path)} to write #{File.basename(path)} in" unless File.directory?(File.dirname(path))
        partial = "#{path}.partial"
        File.open(partial, "wb", 0o600) do |file|
          archive(file, snapshot)
          Cairn::Disk.sync(file)
        end
        File.rename(partial, path)
        @counts
      ensure
        File.delete(partial) if partial && File.exist?(partial)
      end

      def archive(io, snapshot)
        @counts = { files: 0, bytes: 0 }
        gzip = Zlib::GzipWriter.new(io)
        Gem::Package::TarWriter.new(gzip) do |tar|
          add_text(tar, MANIFEST, JSON.pretty_generate(manifest))
          add_file(tar, DATABASE, snapshot, 0o600)
          add_files(tar)
          add_file(tar, KEYS, self.class.keys_path, 0o600) if File.exist?(self.class.keys_path)
        end
        gzip.finish
        io.flush
        @counts
      end

      def manifest
        { format: FORMAT, cairn_version: Cairn::VERSION, made_at: Time.now.utc.iso8601,
          schema_version: ActiveRecord::Base.connection_pool.migration_context.current_version }
      end

      def add_files(tar)
        root = Pathname.new(self.class.files_root)
        return unless root.directory?
        root.glob("**/*").sort.each do |path|
          next unless path.file?
          relative = path.relative_path_from(root).to_s
          next if relative.start_with?(".") # Active Storage's own temp files
          add_file(tar, "#{FILES}/#{relative}", path.to_s, 0o644)
          @counts[:files] += 1
          @counts[:bytes] += path.size
        rescue Errno::ENOENT
          next # removed since it was listed
        end
      end

      def add_text(tar, name, text)
        tar.add_file_simple(name, 0o644, text.bytesize) { |out| out.write(text) }
      end

      def add_file(tar, name, source, mode)
        File.open(source, "rb") do |file|
          tar.add_file_simple(name, mode, file.size) { |out| IO.copy_stream(file, out) }
        end
      end
  end
end
