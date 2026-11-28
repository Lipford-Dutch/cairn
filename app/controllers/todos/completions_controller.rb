# Completing a to-do (create) and reopening it (destroy).
class Todos::CompletionsController < ApplicationController
  include TodoListScoped

  before_action { @todo = find_todo(params[:todo_id]) }

  def create
    @todo.complete!(by: Current.member)
    redirect_back_or_to project_todo_path(@project, @todo), status: :see_other
  end

  def destroy
    @todo.reopen!(by: Current.member)
    redirect_back_or_to project_todo_path(@project, @todo), status: :see_other
  end
end
