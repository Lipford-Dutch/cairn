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
    when "failed" then "Failed: #{request.failure}"
    when "cancelled" then "Cancelled#{" by #{request.cancelled_by.display_name}" if request.cancelled_by}"
    end
  end
end
