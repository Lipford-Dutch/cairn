# Full-text search across what the agent can see (M11's Search).
class Api::SearchesController < Api::BaseController
  def show
    render json: agent_api.search(raw(:q), project_id: raw(:project_id), kind: raw(:kind))
  end
end
