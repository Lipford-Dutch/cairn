# Requests a connector lost. One handed out and not reported started within
# START_WITHIN goes back to the queue once (its claim no longer works), then
# fails; one started and not finished within FINISH_WITHIN fails. Run on
# every connector poll and by ExpireWorkRequestsJob, so it happens with or
# without a connector online.
module WorkRequest::Expiry
  extend ActiveSupport::Concern

  START_WITHIN = 2.minutes
  FINISH_WITHIN = 12.hours
  HANDOUTS = 2

  class_methods do
    def expire_overdue
      queued.where(handed_out_at: ...START_WITHIN.ago).find_each(&:requeue_or_fail)
      started.where(started_at: ...FINISH_WITHIN.ago).find_each do |request|
        request.fail!("did not finish within #{FINISH_WITHIN.inspect}")
      end
    end
  end

  def requeue_or_fail
    with_lock do
      next unless queued? && handed_out? && handed_out_at < START_WITHIN.ago

      if handouts < HANDOUTS
        update!(handed_out_at: nil, claim: nil)
      else
        update!(status: "failed", reason: "no connector reported it started", ended_at: Time.current)
      end
    end
  end
end
