# Groups inside a to-do list: starting one, renaming it, and deleting it
# (its to-dos stay on the list, ungrouped).
class TodoGroupsController < ApplicationController
  include TodoListScoped

  before_action { @todo_list = find_todo_list(params[:todo_list_id]) }
  before_action :set_todo_group, only: %i[ update destroy ]

  def create
    group = TodoGroup.start(todo_list: @todo_list, by: Current.member, name: todo_group_params[:name])
    flash[:alert] = group.errors.full_messages.to_sentence unless group.persisted?
    redirect_to project_todo_list_path(@project, @todo_list), status: :see_other
  end

  def update
    flash[:alert] = @todo_group.errors.full_messages.to_sentence unless @todo_group.rename(by: Current.member, name: todo_group_params[:name])
    redirect_to project_todo_list_path(@project, @todo_list), status: :see_other
  end

  def destroy
    @todo_group.remove(by: Current.member)
    redirect_to project_todo_list_path(@project, @todo_list), notice: "Group deleted. Its to-dos are now ungrouped.", status: :see_other
  end

  private
    def set_todo_group
      @todo_group = @todo_list.todo_groups.find(params[:id])
    end

    def todo_group_params
      params.expect(todo_group: [ :name ])
    end
end
