# One to-do list with all its to-dos, completed ones included.
class Api::TodoListsController < Api::BaseController
  def show
    render json: agent_api.read_item("todo_list", params[:id])
  end
end
