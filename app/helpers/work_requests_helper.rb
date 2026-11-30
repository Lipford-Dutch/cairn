# How a work request reads on its item (M9).
module WorkRequestsHelper
  def work_status(request)
    case request.status
    when "queued"
      if request.handed_out? then "Queued, taken by a connector"
      elsif request.waiting_for_connector? then "Queued, waiting for a connector"
      else "Queued"
      end
    when "started" then "Started #{time_ago_in_words(request.started_at)} ago"
    when "finished" then "Finished"
    when "failed" then "Failed: #{request.reason}"
    when "cancelled" then "Cancelled#{" by #{member_label(request.cancelled_by)}" if request.cancelled_by}#{": #{request.reason}" if request.reason}"
    end
  end
end
