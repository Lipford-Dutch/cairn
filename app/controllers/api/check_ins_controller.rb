# Listing a project's automatic check-ins and posting an agent's answer.
class Api::CheckInsController < Api::BaseController
  def index
    render json: agent_api.list_check_ins(params[:project_id])
  end

  def create_answer
    render json: agent_api.answer_check_in(params[:id], body: raw(:body), asked_on: raw(:asked_on)), status: :created
  end
end
