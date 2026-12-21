# Moving or duplicating a to-do to a list in any project the member can
# change. The list is found only among projects the member can see (404
# otherwise); Todo::Transfer then checks change on both lists.
class Todos::TransfersController < ApplicationController
  include TodoListScoped

  before_action { @todo = find_todo(params[:todo_id]) }

  def new
    @todo.todo_list.check_change!(Current.member)
    projects = access.projects.where(archived_at: nil).by_name.select { |project| access.change?(project) && project.tool_enabled?(:todos) }
    @destinations = TodoList.active.where(project: projects).includes(:project).sort_by { |list| [ list.project.name.downcase, list.position.to_i ] }
  end

  def create
    todo_list = TodoList.where(project_id: access.projects.select(:id)).find(transfer_params[:todo_list_id])
    result = Todo::Transfer.new(todo: @todo, todo_list: todo_list, by: Current.member, mode: transfer_params[:mode]).call
    notice = transfer_params[:mode] == "duplicate" ? "To-do duplicated." : "To-do moved."
    redirect_to project_todo_path(result.project, result), notice: notice, status: :see_other
  rescue ArgumentError, ActiveRecord::RecordInvalid => error
    redirect_to new_project_todo_transfer_path(@project, @todo), alert: "#{error.message.upcase_first}.", status: :see_other
  end

  private
    def transfer_params
      params.expect(transfer: [ :todo_list_id, :mode ])
    end
end
