module Cairn
  # Writes what has been saved through to the disk, so that it is still there
  # after a power cut. Errors are raised: what could not be written was not.
  #
  # fsync is enough on Linux. On macOS it leaves the data in the drive's own
  # cache, and F_FULLFSYNC empties that, of everything handed to the drive so
  # far; so a whole tree needs it once, at the end.
  #
  # Plain Ruby, as Cairn::RestoreInstall runs before Rails does.
  module Disk
    F_FULLFSYNC = 51 # <sys/fcntl.h> on macOS; Ruby has no name for it

    module_function

    # Windows cannot do this for a folder, nor can some shared file systems
    # (EINVAL, ENOTSUP).
    def sync_folder(path, through: true)
      return if Gem.win_platform?

      File.open(path.to_s) { |folder| sync(folder, through: through) }
    rescue Errno::EINVAL, Errno::ENOTSUP
      nil
    end

    # A folder and all in it.
    def sync_tree(path)
      sync_each(path.to_s)
      sync_folder(path)
    end

    def sync(file, through: true)
      file.fsync
      return unless through && RUBY_PLATFORM.include?("darwin")

      begin
        file.fcntl(F_FULLFSYNC)
      rescue Errno::ENOTTY, Errno::ENOTSUP, Errno::EINVAL
        nil # not on this kind of disk, a network share for one: fsync did what it can
      end
    end

    def sync_each(path)
      if File.directory?(path)
        Dir.children(path).each { |name| sync_each(File.join(path, name)) }
        sync_folder(path, through: false)
      else
        File.open(path, "r+b", &:fsync)
      end
    end
    private_class_method :sync_each
  end
end
