# Nightly job (config/recurring.yml) that writes a backup archive into
# CAIRN_DATA/backups/ and keeps the last 14 (Cairn::Backup::KEEP_NIGHTLY).
class NightlyBackupJob < ApplicationJob
  queue_as :default

  # With only_when_due, does nothing when there is one from last night.
  def perform(only_when_due: false)
    return if only_when_due && Cairn::Backup.latest_nightly&.ran_at&.>=(last_due)

    Cairn::Backup.write_nightly
  end

  private
    # The latest 3:17 (the schedule's) that is over half an hour ago, so one
    # still being written is not taken for missed.
    def last_due(now = 30.minutes.ago)
      tonight = now.change(hour: 3, min: 17)
      now < tonight ? tonight.yesterday : tonight
    end
end
