require "json"
require "fileutils"

# This install's VAPID key pair, which signs every push message (M10). Made
# on first use and kept in the data folder as vapid.json (readable by its
# owner alone), never in the repository. Every process reads the same file;
# two processes starting at once agree on one pair, since the file is put in
# place with a hard link, which fails if it is already there.
module Cairn
  module Vapid
    FILE = "vapid.json"

    # vapid.json is there but holds no key pair: damaged, or not Cairn's.
    class Unreadable < StandardError; end

    def self.public_key
      keys.fetch("public_key")
    end

    # What WebPush::Request takes as vapid:.
    def self.details
      { subject: subject, public_key: keys.fetch("public_key"), private_key: keys.fetch("private_key") }
    end

    # Who runs this install, as push services ask: its https address, or the
    # email address it sends from.
    def self.subject
      url = Cairn::Smtp.app_url
      url.start_with?("https://") ? url : "mailto:#{Cairn::Smtp.from}"
    end

    def self.path
      Cairn::Data.path(FILE)
    end

    def self.keys
      @keys ||= {}
      @keys[path] ||= read || create
    end

    def self.read
      return unless File.exist?(path)

      keys = JSON.parse(File.read(path))
      return keys if keys.is_a?(Hash) && %w[ public_key private_key ].all? { |key| keys[key].is_a?(String) && keys[key].present? }

      raise Unreadable, unreadable
    rescue JSON::ParserError, SystemCallError
      raise Unreadable, unreadable
    end

    def self.unreadable
      "#{path} does not hold this install's push keys. Put back the one from your latest backup, " \
        "or delete it and Cairn makes a new pair (each device then turns push on again)"
    end

    def self.create
      key = WebPush.generate_key
      FileUtils.mkdir_p(File.dirname(path))
      temp = "#{path}.#{Process.pid}.#{SecureRandom.hex(4)}"
      File.write(temp, JSON.generate(public_key: key.public_key, private_key: key.private_key), perm: 0o600)
      begin
        File.link(temp, path)
      rescue Errno::EEXIST
        # Another process made it first; use theirs.
      ensure
        File.delete(temp)
      end
      read
    end
    private_class_method :read, :create, :unreadable
  end
end
