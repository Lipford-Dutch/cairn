# The projects the agent is on, and one project's boards, lists and writing.
class Api::ProjectsController < Api::BaseController
  def index
    render json: agent_api.list_projects
  end

  def show
    render json: agent_api.read_project(params[:id])
  end
end
