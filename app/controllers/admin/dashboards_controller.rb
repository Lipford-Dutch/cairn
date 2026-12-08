# Owner-only operational dashboard (/admin): system & storage status, FTS5
# search rebuild, and 1-click backup download.
module Admin
  class DashboardsController < ApplicationController
    before_action :require_owner

    def show
      @snapshot = Admin::OpsSnapshot.new
    end

    def search_rebuild
      count = SearchEntry.rebuild!
      redirect_to admin_path, notice: "Rebuilt search index (#{count} items).", status: :see_other
    end

    def backup
      filename = "cairn-backup-#{Time.current.utc.strftime("%Y%m%d-%H%M%S")}.tar.gz"
      data = Dir.mktmpdir("cairn-admin-backup", Cairn::Data.root.tap(&:mkpath)) do |dir|
        target = File.join(dir, filename)
        Cairn::Backup.write(target)
        File.binread(target)
      end
      send_data data, filename: filename, type: "application/gzip", disposition: "attachment"
    rescue Cairn::Backup::Failed => e
      redirect_to admin_path, alert: "Backup failed: #{e.message}", status: :see_other
    end
  end
end
