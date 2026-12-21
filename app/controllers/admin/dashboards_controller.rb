# Owner-only operational dashboard (/admin): system & storage status, FTS5
# search rebuild, 1-click backup download, and every public share link.
module Admin
  class DashboardsController < ApplicationController
    CHUNK = Cairn::Backup::STREAM_CHUNK

    before_action :require_owner

    def show
      @snapshot = Admin::OpsSnapshot.new
      @nightly_backup = Cairn::Backup.latest_nightly
      @share_links = ShareLink.live
    end

    def search_rebuild
      count = SearchEntry.rebuild!
      redirect_to admin_path, notice: "Rebuilt search index (#{count} items).", status: :see_other
    end

    # Streams the .tar.gz archive straight to the response while it is written,
    # so the first bytes leave immediately and the full archive is never held
    # in memory or written to disk.
    def backup
      filename = "cairn-backup-#{Time.current.utc.strftime("%Y%m%d-%H%M%S")}.tar.gz"
      stream = Cairn::Backup.open_stream(chunk_size: CHUNK)
      send_file_headers! filename: filename, type: "application/gzip", disposition: "attachment"
      response.headers.delete("Content-Length")
      response.headers["Cache-Control"] = "no-store"
      response.headers["X-Accel-Buffering"] = "no"
      self.response_body = stream
    rescue Cairn::Backup::Failed => e
      redirect_to admin_path, alert: "Backup failed: #{e.message}", status: :see_other
    end
  end
end
