# Owner-only operational dashboard (/admin): system & storage status, FTS5
# search rebuild, and 1-click backup download.
module Admin
  class DashboardsController < ApplicationController
    CHUNK = 64.kilobytes

    before_action :require_owner

    def show
      @snapshot = Admin::OpsSnapshot.new
    end

    def search_rebuild
      count = SearchEntry.rebuild!
      redirect_to admin_path, notice: "Rebuilt search index (#{count} items).", status: :see_other
    end

    # Streamed from disk: an install's files do not fit in memory. The archive
    # is opened and then unlinked before the download begins, so nothing is
    # left on disk however the download ends.
    def backup
      filename = "cairn-backup-#{Time.current.utc.strftime("%Y%m%d-%H%M%S")}.tar.gz"
      archive = Dir.mktmpdir("cairn-admin-backup", Cairn::Data.root.tap(&:mkpath)) do |dir|
        target = File.join(dir, filename)
        Cairn::Backup.write(target)
        File.open(target, "rb")
      end
      send_file_headers! filename: filename, type: "application/gzip", disposition: "attachment"
      response.headers["Content-Length"] = archive.size.to_s
      self.response_body = chunks_of(archive)
    rescue Cairn::Backup::Failed => e
      redirect_to admin_path, alert: "Backup failed: #{e.message}", status: :see_other
    end

    private
      # A response body that reads the file a piece at a time and closes it at
      # the end, or when whoever is downloading hangs up.
      def chunks_of(file)
        Enumerator.new do |body|
          while (chunk = file.read(CHUNK))
            body << chunk
          end
        ensure
          file.close
        end
      end
  end
end
