require "rubygems/package"
require "zlib"
require "json"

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

    class Failed < StandardError; end

    def self.database_path
      ActiveRecord::Base.connection_db_config.database
    end

    def self.files_root
      ActiveStorage::Blob.service.root
    end

    def self.keys_path
      Cairn::Data.path(KEYS)
    end

    # Writes the backup to path, or to io when given (for `-`, stdout).
    # Returns the counts of what went in.
    def self.write(path = nil, io: nil)
      new.write(path, io: io)
    end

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
        File.open(partial, "wb", 0o600) { |file| archive(file, snapshot) }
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
