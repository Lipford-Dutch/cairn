# Whoever asked for agent work cancelling it from the item, while it is
# queued or started (M9). The request is found through the projects the
# member can see, so anyone else's is not found.
class WorkRequests::CancellationsController < ApplicationController
  def create
    work = WorkRequest.where(project_id: access.projects.select(:id)).find(params[:work_request_id])
    access.see!(work.item)
    work.cancel!(by: Current.member)
    redirect_to work.path, notice: "The request to #{work.agent.name} is cancelled.", status: :see_other
  rescue WorkRequest::Conflict => error
    redirect_to work.path, alert: "Not cancelled: #{error.message}.", status: :see_other
  end
end
