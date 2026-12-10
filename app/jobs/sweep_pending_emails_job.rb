# Queues a fresh EmailBatchJob for anyone whose notifications have waited for
# email longer than a batch and its retries take (Notification::EMAIL_STALE):
# the job was lost in a crash, ran out of tries, was not in a restored backup,
# or two notifications crossed. Every 15 minutes, in config/recurring.yml.
class SweepPendingEmailsJob < ApplicationJob
  queue_as :default

  def perform
    Notification.sweep_pending_email
  end
end
