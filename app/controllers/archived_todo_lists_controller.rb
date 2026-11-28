# A project's archived to-do lists, kept off its list of lists.
class ArchivedTodoListsController < ApplicationController
  include TodoListScoped

  def index
    @todo_lists = project_todo_lists.archived.order(archived_at: :desc).includes(:todos)
  end
end
