require "pathname"

# Where Cairn keeps its SQLite databases and stored files. CAIRN_DATA sets the
# folder in every environment; unset, it is the app's own storage/.
# Plain Ruby so config/database.yml and config/storage.yml can use it.
module Cairn
  module Data
    def self.root
      dir = ENV["CAIRN_DATA"].to_s
      dir = File.expand_path("../../storage", __dir__) if dir.strip.empty?
      Pathname.new(dir).expand_path
    end

    # A database file for this environment, e.g. path("development.sqlite3").
    def self.path(*parts)
      root.join(*parts).to_s
    end
  end
end
