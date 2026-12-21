# Nightly job (config/recurring.yml) that writes a backup archive into
# CAIRN_DATA/backups/ and keeps the last 14 (Cairn::Backup::KEEP_NIGHTLY).
class NightlyBackupJob < ApplicationJob
  queue_as :default

  def perform
    Cairn::Backup.write_nightly
  end
end
