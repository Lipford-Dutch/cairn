# Each change of state is an event on the item (see Event), naming the work
# request, so a notification (M10) finds who asked through it. The actor is
# whoever acted: the requester asking, the agent working, the member
# cancelling; none when Cairn cancelled it because access was lost (the
# reason is the detail). Every change also refreshes the item for people
# viewing it. A request whose item was deleted writes nothing.
module WorkRequest::Activity
  extend ActiveSupport::Concern

  ACTIONS = { "queued" => "work_requested", "started" => "work_started", "finished" => "work_finished",
    "failed" => "work_failed", "cancelled" => "work_cancelled" }.freeze

  included do
    after_save :record_event, if: -> { item && (saved_change_to_id? || saved_change_to_status?) }
    after_save { item&.announce_work_change }
  end

  private
    def record_event
      actor = case status
      when "queued" then requested_by
      when "cancelled" then cancelled_by
      else agent
      end
      Event.record(ACTIONS.fetch(status), item: item, by: actor, detail: reason, work_request: self)
    end
end
