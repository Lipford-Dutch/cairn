# Nightly job (config/recurring.yml) that writes a backup archive into
# CAIRN_DATA/backups/ and keeps the last 14 (Cairn::Backup::KEEP_NIGHTLY).
class NightlyBackupJob < ApplicationJob
  queue_as :default

  # A little over a day, so the hourly look never gets ahead of 3:17.
  DUE_AFTER = 25.hours

  # With only_when_due, does nothing while the latest is recent enough.
  def perform(only_when_due: false)
    return if only_when_due && Cairn::Backup.latest_nightly&.ran_at&.after?(DUE_AFTER.ago)

    Cairn::Backup.write_nightly
  end
end
