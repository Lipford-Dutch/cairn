# Reordering a to-do, or moving it to another list in the project: by drag
# and drop (JSON) or the move form on the to-do's page (HTML).
class Todos::PositionsController < ApplicationController
  include TodoListScoped

  def update
    todo = find_todo(params[:todo_id])
    to = params[:todo_list_id].present? ? find_todo_list(params[:todo_list_id]) : todo.todo_list
    todo.move(by: Current.member, to: to, position: params[:position].presence)
    respond_to do |format|
      format.html { redirect_to project_todo_path(@project, todo), notice: "Moved to #{to.name}.", status: :see_other }
      format.json { head :no_content }
    end
  end
end
