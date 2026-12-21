# Reordering a to-do, or moving it to another list in the project, and into
# or out of a group (todo_group_id, blank for none): by drag and drop (JSON)
# or the move form on the to-do's page (HTML).
class Todos::PositionsController < ApplicationController
  include TodoListScoped

  def update
    todo = find_todo(params[:todo_id])
    to = params[:todo_list_id].present? ? find_todo_list(params[:todo_list_id]) : todo.todo_list
    group = params.key?(:todo_group_id) ? (to.todo_groups.find(params[:todo_group_id]) if params[:todo_group_id].present?) : :keep
    todo.move(by: Current.member, to: to, position: params[:position].presence, group: group)
    respond_to do |format|
      format.html { redirect_to project_todo_path(@project, todo), notice: page_notice("Moved to #{to.name}."), status: :see_other }
      format.json { head :no_content }
    end
  end
end
