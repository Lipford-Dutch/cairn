# Moving a list to a new place among the project's lists (drag and drop).
class TodoLists::PositionsController < ApplicationController
  include TodoListScoped

  def update
    todo_list = find_todo_list(params[:todo_list_id])
    todo_list.move_to(params.expect(:position), by: Current.member)
    respond_to do |format|
      format.html { redirect_to project_todo_lists_path(@project), status: :see_other }
      format.json { head :no_content }
    end
  end
end
