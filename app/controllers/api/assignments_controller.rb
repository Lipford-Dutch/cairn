# The open cards, to-dos and steps given to the agent.
class Api::AssignmentsController < Api::BaseController
  def index
    render json: agent_api.assignments
  end
end
