# How a work request moves: handed to one connector with a fresh claim,
# reported started and then finished with an exit status (zero is finished,
# anything else failed) by the connector holding that claim; or cancelled
# while unfinished by whoever asked or the agent's owner, by unassigning the
# agent, or because access was lost (WorkRequest::Rechecking). Each change
# rereads the row inside a write transaction, so two reports never both apply.
module WorkRequest::Reporting
  extend ActiveSupport::Concern

  class_methods do
    # Gives the oldest queued request for these agents, not yet handed out,
    # to the caller with a new claim, or returns nil. Each candidate is
    # rechecked first, so one whose access was lost is cancelled, not sent.
    # The claim is one conditional UPDATE, so two connectors asking at once
    # never get the same request.
    def hand_out(agent_ids)
      queued.where(agent_id: agent_ids, handed_out_at: nil).order(:id).limit(20).each do |request|
        next unless request.recheck!

        now = Time.current
        claimed = where(id: request.id, status: "queued", handed_out_at: nil)
          .update_all([ "handed_out_at = ?, claim = ?, handouts = handouts + 1, updated_at = ?", now, SecureRandom.base58(24), now ])
        return find(request.id) if claimed == 1
      end
      nil
    end
  end

  def start!(claim:)
    with_lock do
      raise WorkRequest::Conflict, "it is #{status}, not waiting to start" unless queued? && handed_out?
      check_claim!(claim)

      update!(status: "started", started_at: Time.current)
    end
  end

  def finish!(exit_status, claim:)
    with_lock do
      raise WorkRequest::Conflict, "it is #{status}, not started" unless started?
      check_claim!(claim)

      update!(status: exit_status.zero? ? "finished" : "failed", exit_status: exit_status, ended_at: Time.current,
        reason: ("ended with exit status #{exit_status}" unless exit_status.zero?))
    end
  end

  def log_progress!(message:, claim:, kind: "info")
    with_lock do
      raise WorkRequest::Conflict, "it is #{status}, not started" unless started?
      check_claim!(claim)

      excess = logs.count - WorkRequestLog::MAX_LOGS_PER_REQUEST + 1
      logs.order(:id).limit(excess).delete_all if excess.positive?
      logs.create!(kind: kind, message: message)
    end
  end

  # Whoever asked, or the agent's owner, cancels it.
  def cancel!(by:)
    with_lock do
      raise WorkRequest::Conflict, "it is already #{status}" unless unfinished?
      raise NotAllowed, "only whoever asked for it, or its agent's owner, cancels it" unless cancellable_by?(by)

      update!(status: "cancelled", cancelled_by: by, ended_at: Time.current)
    end
  end

  # The agent was taken off the item.
  def cancel_unassigned!(by:)
    with_lock do
      update!(status: "cancelled", cancelled_by: by, ended_at: Time.current, reason: "its agent was unassigned") if unfinished?
    end
  end

  def fail!(reason)
    with_lock do
      update!(status: "failed", reason: reason, ended_at: Time.current) if unfinished?
    end
  end

  private
    def check_claim!(given)
      return if claim.present? && ActiveSupport::SecurityUtils.secure_compare(claim, given.to_s)

      raise WorkRequest::Conflict, "the claim does not match: it was handed to another connector, or back to the queue"
    end
end
