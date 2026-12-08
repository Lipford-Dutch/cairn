# Reordering a group among its list's groups.
class TodoGroups::PositionsController < ApplicationController
  include TodoListScoped

  def update
    todo_list = find_todo_list(params[:todo_list_id])
    group = todo_list.todo_groups.find(params[:todo_group_id])
    group.move_to(params[:position], by: Current.member)
    respond_to do |format|
      format.html { redirect_to project_todo_list_path(@project, todo_list), status: :see_other }
      format.json { head :no_content }
    end
  end
end
