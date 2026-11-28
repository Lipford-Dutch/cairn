# Reading a to-do, adding one to a list, and completing or editing one.
class Api::TodosController < Api::BaseController
  def show
    render json: agent_api.read_item(:todo, params[:id])
  end

  def create
    render json: agent_api.add_todo(params[:todo_list_id], title: params.fetch(:title), **optional(:notes, :due_on)),
      status: :created
  end

  def update
    render json: agent_api.update_todo(params[:id], completed: boolean_param(:completed), **optional(:title, :notes, :due_on))
  end
end
