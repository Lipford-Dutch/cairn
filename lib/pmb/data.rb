require "pathname"

# Where pmb keeps its SQLite databases and stored files. PMB_DATA sets the
# folder in every environment; unset, it is the app's own storage/.
# Plain Ruby so config/database.yml and config/storage.yml can use it.
module Pmb
  module Data
    def self.root
      dir = ENV["PMB_DATA"].to_s
      dir = File.expand_path("../../storage", __dir__) if dir.strip.empty?
      Pathname.new(dir).expand_path
    end

    # A database file for this environment, e.g. path("development.sqlite3").
    def self.path(*parts)
      root.join(*parts).to_s
    end
  end
end
