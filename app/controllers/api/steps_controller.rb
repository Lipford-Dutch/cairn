# Adding a step to a card, and ticking, unticking or renaming one.
class Api::StepsController < Api::BaseController
  def create
    render json: agent_api.add_step(params[:card_id], title: params.fetch(:title), **optional(:assignee_id, :due_on)),
      status: :created
  end

  def update
    render json: agent_api.update_step(params[:id], completed: boolean_param(:completed), title: params[:title])
  end
end
