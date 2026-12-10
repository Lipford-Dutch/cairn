# Reading a to-do, adding one to a list, and completing or editing one.
class Api::TodosController < Api::BaseController
  def show
    render json: agent_api.read_item("todo", params[:id])
  end

  def create
    render json: agent_api.add_todo(params[:todo_list_id], title: raw(:title), **given(:notes, :due_on, :assignee_ids)), status: :created
  end

  def update
    render json: agent_api.update_todo(params[:id], **given(:completed, :title, :notes, :due_on, :assignee_ids))
  end
end
