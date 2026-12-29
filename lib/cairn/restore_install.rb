require "digest"
require "fileutils"
require "json"
require "pathname"
require_relative "data"
require_relative "disk"

module Cairn
  # The last part of a restore (Cairn::Restore): putting the unpacked backup's
  # database, files and push keys in place, all three or, when interrupted,
  # the rest of them before Cairn next starts.
  #
  # All it needs is in one folder of its own in the data folder, .cairn-restore:
  #
  #   lock        shared by every process that loads Cairn, for as long as it
  #               runs; a restore needs it alone. So nothing reads the data
  #               while it changes, and nothing starts until that is over.
  #   staging/    a restore being made ready. Worth nothing if it stops here.
  #   pending-N-ENV/
  #               one that is ready, renamed from staging/ in one step. That
  #               rename decides it: from then on it is finished, now or by
  #               the next start. The highest N counts; a later restore takes
  #               the place of one that cannot be finished. The name says whose
  #               data it is of, as environments can share a data folder, so
  #               that is known whatever becomes of the rest: no other
  #               environment finishes it or takes its place.
  #   done-N-ENV/ finished, renamed again, and on its way out.
  #
  # Nothing outside that folder is ever deleted, and where the three go is
  # worked out here, not read from it. Each of the three is moved by a rename,
  # and is only taken for done when what is in place has the checksum written
  # down before anything was moved (PLAN). On any doubt pending-N-ENV/ stays and
  # Cairn does not start.
  #
  # Plain Ruby, as it runs before Rails does.
  class RestoreInstall
    FOLDER = ".cairn-restore".freeze
    PLAN = "install.json".freeze
    FORMAT = 1

    DATABASE = "database.sqlite3".freeze
    FILES = "files".freeze
    KEYS = "vapid.json".freeze

    # Of a pending-N-ENV. The same whatever the FORMAT, so that the owner of one
    # made by an older or newer Cairn is known too.
    NAME = /\Apending-(?<number>\d{1,9})-(?<env>[\w-]+)\z/
    # Of one that is over, whoever's it was.
    DONE = /\Adone-(?<number>\d{1,9})(?:-[\w-]+)?\z/
    # What only a restore's folder has in it, whatever that is called.
    HOLDS = /\A(?:install\.json|database\.sqlite3|files|vapid\.json|before-.*)\z/

    PROGRESS_EVERY = 10 # seconds

    REPLACE = "bin/cairn restore FILE --replace".freeze

    # A sentence for the person running it.
    class Error < StandardError; end

    # Something else has the data open.
    class Busy < Error
      def initialize
        super("Cairn is running on #{Data.root} (a server, its jobs, a console, a backup or another restore). Stop it first, then restore")
      end
    end

    # The three are not all in place. Cairn must not run until they are.
    class Unfinished < Error
      def initialize(cause)
        safety = Data.root.join("safety")
        super("a restore stopped partway and cannot be finished: #{cause.is_a?(Exception) ? cause.message : cause}. " \
          "Cairn does not start until it is. Put that right (a full disk needs room) and start Cairn again, " \
          "or restore a backup in its place: #{REPLACE}. Copies of the data from before a restore are in #{safety}")
      end
    end

    # A restore of another environment's data (they can share a data folder):
    # that one is to finish it. No other may take its place, as it would leave
    # that environment's data as it is.
    class OtherEnvironment < Error
      def initialize(env, names)
        super("a restore of the #{env} environment stopped partway in #{Data.root} (#{names.join(", ")} in #{FOLDER}), and only that environment can finish it. " \
          "Start Cairn with RAILS_ENV=#{env} first or, if it cannot finish it, run RAILS_ENV=#{env} #{REPLACE}")
      end
    end

    @locks = {}

    class << self
      # As Rails works it out, which may not be loaded yet.
      def env
        [ ENV["RAILS_ENV"], ENV["RACK_ENV"], "development" ].find { |name| !name.to_s.strip.empty? }
      end

      # Where each of the three goes.
      def places(env)
        { DATABASE => Data.path("#{env}.sqlite3"), FILES => Data.path(FILES, env), KEYS => Data.path(KEYS) }
      end

      # Called once by whatever loads Cairn, before the database is opened:
      # waits for a restore that is running, finishes one that was
      # interrupted, and keeps any other from starting while this process
      # runs. Raises Error when Cairn must not start.
      def enter
        return if @locks[root]

        with_lock_file do |lock|
          share(lock)
          until pending.empty?
            # Never waits to have it alone: another start may have finished this
            # meanwhile, and shares the lock for as long as it runs. So look
            # again, after a moment of its own, as two that are at it together
            # each keep the other from having it alone.
            if alone?(lock)
              finish_pending
            else
              sleep(rand(0.05..0.25))
            end
            share(lock)
          end
        end
      end

      # The same for bin/cairn restore, which needs the lock alone, and goes on
      # when an earlier restore cannot be finished: it may take its place.
      def enter_to_restore
        with_lock_file { |lock| alone!(lock) }
        finish_pending
      rescue Unfinished => error
        warn "cairn: #{error.message}"
      end

      # Runs the block with nothing else running on the data. Raises Busy.
      def alone
        enter unless @locks[root]
        lock = @locks.fetch(root)
        return yield if lock[:alone]

        begin
          alone!(lock)
          yield
        ensure
          share(lock)
        end
      end

      # The restores of this environment that are ready but not finished, the
      # one that counts last. Only a folder that is not there means none: one
      # that cannot be read raises, and so does anything that may be a restore
      # but does not say well whose. When all there are is another
      # environment's, that raises too, however damaged it is; one of this
      # environment goes first, so that with both there is a way on.
      def pending
        # A restore is a folder. The files are the lock, and what systems leave
        # anywhere (macOS writes ._lock beside it on an exFAT drive).
        names = children.select { |name| folder?(folder.join(name)) }
        names.each { |name| check_name(name) }
        all = names.grep(NAME).sort_by { |name| name[NAME, :number].to_i }
        own = all.select { |name| name[NAME, :env] == env }
        raise OtherEnvironment.new(all.last[NAME, :env], all) if own.empty? && all.any?

        own.map { |name| folder.join(name) }
      end

      # The highest id the feeds had given out when an unfinished restore was
      # made ready, by its plan: the database it left need not be readable. nil
      # when the plan is not sound either.
      def pending_floor
        pending.filter_map { |path| new(path).floor }.max
      end

      # An empty folder to make a restore ready in. Only while alone.
      def new_staging
        children.grep(DONE).each { |name| discard(folder.join(name)) }
        staging = folder.join("staging")
        remove(staging)
        staging.tap { |path| Dir.mkdir(path, 0o700) }
      end

      # Deletes a folder of this class's own, and says so if it cannot.
      def remove(path)
        raise Error, "#{path} is not a restore's own folder" unless path.dirname == folder

        # Again for the error, if there was one. The first goes on past a file
        # that went with another, as macOS's ._ files do.
        FileUtils.rm_rf(path)
        FileUtils.remove_entry(path) if exists?(path)
      end

      # The same for what only takes up room: a warning is enough.
      def discard(path)
        remove(path)
      rescue SystemCallError => error
        warn "cairn: #{path} is no longer needed, but could not be deleted: #{error.message}"
      end

      def folder
        Data.root.join(FOLDER)
      end

      # Whether there is anything by that name. Unlike File.exist?, one that
      # cannot be looked at raises rather than being taken for missing.
      def exists?(path)
        File.lstat(path)
        true
      rescue Errno::ENOENT
        false
      end

      def next_number
        children.filter_map { |name| (name[NAME, :number] || name[DONE, :number])&.to_i }.max.to_i + 1
      end

      private
        def root
          Data.root.to_s
        end

        def finish_pending
          return if pending.empty?

          warn "cairn: finishing a restore that stopped partway. This reads all of it first, which takes a while for a large one; let it run"
          new(pending.last).finish
          warn "cairn: finished a restore that had stopped partway"
        rescue SystemCallError => error
          raise Unfinished, error
        end

        def children
          Dir.children(folder)
        rescue Errno::ENOENT
          []
        end

        def folder?(path)
          File.stat(path).directory?
        rescue Errno::ENOENT
          false
        end

        # Raises for a folder that holds a restore, unless its name is one of
        # Cairn's own and fits its plan: it may be an unfinished one that was
        # renamed, and to start would be to start on half of it. Any other
        # folder is none of Cairn's business.
        def check_name(name)
          return if name == "staging" || name.match?(DONE)

          path = folder.join(name)
          named = name[NAME, :env]
          return unless named || Dir.children(path).any?(HOLDS)

          owner = new(path).owner
          if named
            return if owner.nil? || owner == named

            raise Error, "#{path} is a restore of the #{owner} environment, by its plan, but is named for #{named}. " \
              "Nothing was changed. #{rename(name, owner)}"
          end
          raise Error, "#{path} is an unfinished restore of the #{owner} environment under another name. #{rename(name, owner)}" if owner

          raise Error, "#{path} looks like an unfinished restore, but does not say of which environment, so Cairn does not start. " \
            "If you put it there and it is not one, move it out of #{folder}. If it is one, name it pending-1-ENV, where ENV is the " \
            "RAILS_ENV the restore was run with (production, unless you set another). Be sure of that: from the wrong one, " \
            "--replace would lose the files of the right one"
        end

        def rename(name, owner)
          "Rename it to pending-#{name[/\d{1,9}/] || next_number}-#{owner} and start Cairn with RAILS_ENV=#{owner}"
        end

        # Opens the lock and yields it. Kept open while the process runs: the
        # system lets it go when that ends, however it ends.
        def with_lock_file
          FileUtils.mkdir_p(root)
          begin
            Dir.mkdir(folder, 0o700)
          rescue Errno::EEXIST
            raise Error, "#{folder} is not a folder; move it away" unless File.lstat(folder).directory?
          end
          file = File.open(folder.join("lock"), File::RDWR | File::CREAT, 0o600)
          lock = { file: file, alone: false }
          yield lock
          @locks[root] = lock
        rescue SystemCallError => error
          raise Error, "the data folder #{root} cannot be used: #{error.message}. The user Cairn runs as needs to own it and all in it"
        ensure
          file&.close unless @locks[root].equal?(lock)
        end

        # Waits for whatever has it alone, however long that takes, by asking
        # again and again. Never by a flock that blocks: macOS lets in one such
        # waiter when the lock is free, and the next only when that one lets go,
        # which here is when it ends. A system without such locks raises.
        #
        # Let go first, here and below: not every system can turn one kind of
        # lock into the other.
        def share(lock)
          lock[:alone] = false
          lock[:file].flock(File::LOCK_UN)
          return if lock[:file].flock(File::LOCK_SH | File::LOCK_NB)

          warn "cairn: waiting for a restore to finish"
          sleep(rand(0.1..0.3)) until lock[:file].flock(File::LOCK_SH | File::LOCK_NB)
        end

        def alone?(lock)
          lock[:file].flock(File::LOCK_UN)
          lock[:alone] = lock[:file].flock(File::LOCK_EX | File::LOCK_NB) ? true : false
        end

        def alone!(lock)
          raise Busy unless alone?(lock)
        end
    end

    # dir: staging/ or a pending-N-ENV/, holding the three under the names above.
    def initialize(dir)
      @dir = Pathname.new(dir)
    end

    # Decides it. Before the rename nothing has changed, and any error says so;
    # after it, Unfinished.
    # schema: the backup's newest migration. floor: the highest id its feeds
    # count as given out.
    def start(schema:, floor:)
      env = self.class.env
      FileUtils.mkdir_p(@dir.join(FILES))
      @places = self.class.places(env)
      check_same_disk
      plan = { "format" => FORMAT, "env" => env, "schema" => schema, "floor" => floor }
      [ DATABASE, FILES, KEYS ].each { |part| plan[part] = checksum(@dir.join(part)) }
      File.write(@dir.join(PLAN), JSON.generate(plan.merge("seal" => seal(plan))))
      Disk.sync_tree(@dir) # so that a pending-N-ENV/ is whole, even after a power cut
      ready = self.class.folder.join("pending-#{self.class.next_number}-#{env}")
      raise Error, "a restore cannot be made for an environment named #{env}" unless ready.basename.to_s.match?(NAME)

      File.rename(@dir, ready)
      @dir = ready
      finish
    end

    def finish
      Disk.sync_folder(@dir.dirname)
      Disk.sync_folder(Data.root)
      @plan = usable_plan
      @places = self.class.places(@plan["env"])
      @staged = [ DATABASE, FILES, KEYS ].select { |part| to_place?(part) }
      drop_superseded
      install_database
      set_aside_files
      place_files
      install_keys
      close
    rescue SystemCallError, IOError => error
      raise Unfinished, error
    end

    def floor
      read_plan["floor"]
    rescue Unfinished, SystemCallError
      nil
    end

    # The environment its plan names, in any format as long as the plan is
    # unchanged; nil when it cannot be told.
    def owner
      plan = JSON.parse(File.read(@dir.join(PLAN)))
      plan["env"] if plan.is_a?(Hash) && plan["seal"] == seal(plan.except("seal")) && text?(plan["env"], /\A[\w-]+\z/)
    rescue JSON::ParserError, SystemCallError
      nil
    end

    private
      # A sound plan that this Cairn can finish.
      def usable_plan
        plan = read_plan
        doubt("it is of a newer Cairn than this one; start that version, which finishes it") if plan["schema"].to_i > newest_schema

        plan
      end

      # Strictly what start writes, unchanged since.
      def read_plan
        plan = JSON.parse(File.read(@dir.join(PLAN)))
        doubt("its plan is not one this Cairn made") unless plan.is_a?(Hash)
        doubt("it was started by another version of Cairn, which has to finish it") unless plan["format"] == FORMAT
        sound = plan.keys.sort == [ "format", "env", "schema", "floor", "seal", DATABASE, FILES, KEYS ].sort &&
          plan["seal"] == seal(plan.except("seal")) && plan["floor"].is_a?(Integer) &&
          text?(plan["env"], /\A[\w-]+\z/) && text?(plan["schema"], /\A\d+\z/) &&
          [ DATABASE, FILES ].all? { |part| text?(plan[part], /\A\h{64}\z/) } &&
          (plan[KEYS].nil? || text?(plan[KEYS], /\A\h{64}\z/))
        doubt("its plan is damaged") unless sound
        plan
      rescue JSON::ParserError
        doubt("its plan is damaged")
      end

      # So that a plan changed in any part is known for it.
      def seal(plan)
        Digest::SHA256.hexdigest(JSON.generate(plan.sort.to_h))
      end

      def text?(value, shape)
        value.is_a?(String) && value.match?(shape)
      end

      def newest_schema
        Dir.children(File.expand_path("../../db/migrate", __dir__)).map(&:to_i).max
      end

      # True when the part is here, still to be put in place, and false when it
      # is in place already. Neither, or not the same as when it was made
      # ready: no guess, and nothing is touched.
      def to_place?(part)
        here, wanted = checksum(@dir.join(part)), @plan[part]
        if here
          return true if here == wanted

          doubt("its #{part} is not as it was made ready")
        end
        there = checksum(@places[part])
        return false if there == wanted
        return true if wanted.nil? # no push keys in the backup: the old ones go

        doubt("its #{part} is missing")
      end

      # An earlier one that this takes the place of. Gone before this one is
      # done, or it would be found, and finished, after it.
      def drop_superseded
        self.class.pending.each { |other| retire(other) unless other == @dir }
      end

      # Nothing has it open (see lock), so the file is replaced. What SQLite
      # kept beside the old one belongs to that, and goes first.
      def install_database
        return unless @staged.include?(DATABASE)

        [ "-wal", "-shm", "-journal" ].each do |suffix|
          beside = @places[DATABASE] + suffix
          File.delete(beside) if self.class.exists?(beside)
        end
        Disk.sync_folder(File.dirname(@places[DATABASE]))
        move(@dir.join(DATABASE), @places[DATABASE])
      end

      def set_aside_files
        set_aside(FILES) if @staged.include?(FILES)
      end

      def place_files
        move(@dir.join(FILES), @places[FILES]) if @staged.include?(FILES)
      end

      # The backup's push keys, or none when it held none: keys left from
      # before would not be the restored install's.
      def install_keys
        return unless @staged.include?(KEYS)

        @plan[KEYS] ? move(@dir.join(KEYS), @places[KEYS]) : set_aside(KEYS)
      end

      def close
        retire(@dir)
      end

      # The rename ends it, in one step and even for a folder that cannot be
      # read; deleting it can then stop anywhere.
      def retire(pending)
        done = pending.dirname.join(pending.basename.to_s.sub("pending", "done"))
        move(pending, done)
        self.class.discard(done)
      end

      def set_aside(part)
        return unless self.class.exists?(@places[part])

        number = 1
        number += 1 while self.class.exists?(@dir.join("before-#{number}-#{part}"))
        move(@places[part], @dir.join("before-#{number}-#{part}"))
      end

      def move(from, to)
        FileUtils.mkdir_p(File.dirname(to))
        File.rename(from, to)
        [ File.dirname(to), File.dirname(from) ].uniq.each { |folder| Disk.sync_folder(folder) }
      end

      # Of a file's bytes, or of every path and file in a folder. nil when there
      # is nothing there; one that cannot be read raises. Names with a dot first
      # are not counted: no file of Cairn's has one, and the system adds and
      # changes its own (._name and .DS_Store on macOS).
      def checksum(path)
        kind = File.stat(path)
        return read_through(path) if kind.file?

        doubt("#{path} is not a file or a folder") unless kind.directory?
        Dir.children(path).reject { |name| name.start_with?(".") }.sort.each_with_object(Digest::SHA256.new) do |name, sum|
          inside = File.join(path, name)
          doubt("#{inside} is missing") unless (one = checksum(inside))
          sum << [ File.directory?(inside) ? "d" : "f", name.b.unpack1("H*"), one ].join(" ") << "\n"
        end.hexdigest
      rescue Errno::ENOENT
        nil
      end

      # Says how far it is every few seconds, so a long start does not look hung.
      def read_through(path)
        sum, chunk = Digest::SHA256.new, +""
        File.open(path, "rb") do |file|
          while file.read(1024 * 1024, chunk)
            sum << chunk
            @read = @read.to_i + chunk.bytesize
            now = clock
            @said ||= now
            next if now - @said < PROGRESS_EVERY

            @said = now
            warn "cairn: checking the restore, #{(@read / 1024.0**3).round(1)} GiB read so far"
          end
        end
        sum.hexdigest
      end

      def clock
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end

      # A rename does not cross disks, so one that would could never finish.
      def check_same_disk
        here = File.stat(@dir).dev
        @places.each_value do |path|
          parent = File.dirname(path)
          FileUtils.mkdir_p(parent)
          # Through a link for the folder it goes in; the thing itself is moved
          # as it is, link or not.
          same = File.stat(parent).dev == here && (!self.class.exists?(path) || File.lstat(path).dev == here)
          raise Error, "#{path} is on another disk than #{Data.root}, so a restore cannot put it in place" unless same
        end
      end

      def doubt(why)
        raise Unfinished, why
      end
  end
end
