# Full-text search across what the agent can see (M11's Search).
class Api::SearchesController < Api::BaseController
  def show
    render json: agent_api.search(params[:q], project_id: params[:project_id], kind: params[:kind])
  end
end
