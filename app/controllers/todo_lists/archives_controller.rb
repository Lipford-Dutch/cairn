# Archiving a to-do list (create) and restoring it (destroy).
class TodoLists::ArchivesController < ApplicationController
  include TodoListScoped

  before_action { @todo_list = find_todo_list(params[:todo_list_id]) }

  def create
    @todo_list.archive!(by: Current.member)
    redirect_to project_todo_lists_path(@project), notice: "#{@todo_list.name} archived.", status: :see_other
  end

  def destroy
    @todo_list.restore!(by: Current.member)
    redirect_to project_todo_list_path(@project, @todo_list), notice: "List restored.", status: :see_other
  end
end
