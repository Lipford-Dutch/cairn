# How a work request moves: handed to one connector, reported started, then
# finished with an exit status (zero is finished, anything else failed); or
# cancelled by whoever asked, or by unassigning the agent, while unfinished.
# Each change rereads the row inside a write transaction, so two reports
# never both apply.
module WorkRequest::Reporting
  extend ActiveSupport::Concern

  class_methods do
    # Gives the oldest queued request for these agents, not yet handed out,
    # to the caller, or returns nil. The claim is one conditional UPDATE, so
    # two connectors asking at once never get the same request.
    def hand_out(agent_ids)
      queued.where(agent_id: agent_ids, handed_out_at: nil).order(:id).limit(20).ids.each do |id|
        now = Time.current
        claimed = where(id: id, status: "queued", handed_out_at: nil)
          .update_all([ "handed_out_at = ?, handouts = handouts + 1, updated_at = ?", now, now ])
        return find(id) if claimed == 1
      end
      nil
    end
  end

  def start!
    with_lock do
      raise WorkRequest::Conflict, "it is #{status}, not waiting to start" unless queued? && handed_out?

      update!(status: "started", started_at: Time.current)
    end
  end

  def finish!(exit_status)
    with_lock do
      raise WorkRequest::Conflict, "it is #{status}, not started" unless started?

      update!(status: exit_status.zero? ? "finished" : "failed", exit_status: exit_status, ended_at: Time.current,
        failure: ("ended with exit status #{exit_status}" unless exit_status.zero?))
    end
  end

  # Only whoever asked cancels it.
  def cancel!(by:)
    raise NotAllowed, "only whoever asked for it cancels it" unless by&.active? && by.id == requested_by_id

    with_lock do
      raise WorkRequest::Conflict, "it is already #{status}" unless unfinished?

      update!(status: "cancelled", cancelled_by: by, ended_at: Time.current)
    end
  end

  # The agent was taken off the item.
  def cancel_unassigned!(by:)
    with_lock do
      update!(status: "cancelled", cancelled_by: by, ended_at: Time.current) if unfinished?
    end
  end

  def fail!(reason)
    with_lock do
      update!(status: "failed", failure: reason, ended_at: Time.current) if unfinished?
    end
  end
end
