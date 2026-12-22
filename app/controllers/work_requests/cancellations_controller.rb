# Whoever asked for agent work, or the agent's owner, cancelling it from
# the item while it is queued or started (M9). The request is found through the projects the
# member can see, so anyone else's is not found.
class WorkRequests::CancellationsController < ApplicationController
  def create
    work = WorkRequest.where(project_id: access.projects.select(:id)).find(params[:work_request_id])
    access.see!(work.item)
    work.cancel!(by: Current.member)
    redirect_to work.item ? work.path : root_path, notice: page_notice("The request to #{work.agent.name} is cancelled."), status: :see_other
  rescue WorkRequest::Conflict => error
    redirect_to work.item ? work.path : root_path, alert: "Not cancelled: #{error.message}.", status: :see_other
  end
end
