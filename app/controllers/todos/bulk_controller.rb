# One change to the to-dos selected on a list (Select mode). Only to-dos on
# this list are found; Todo::Bulk checks every one before changing any.
class Todos::BulkController < ApplicationController
  include TodoListScoped

  def create
    todo_list = find_todo_list(params[:todo_list_id])
    ids = Array(params[:todo_ids]).compact_blank
    todos = todo_list.todos.not_trashed.where(id: ids).to_a
    raise ActiveRecord::RecordNotFound if todos.size != ids.uniq.size

    to = find_todo_list(params[:to_todo_list_id]) if params[:operation] == "move" && params[:to_todo_list_id].present?
    count = Todo::Bulk.new(todos: todos, by: Current.member)
      .apply(params[:operation].to_s, todo_list: to, assignee_id: params[:assignee_id].presence, due_on: params[:due_on])
    redirect_to project_todo_list_path(@project, todo_list), notice: "#{helpers.pluralize(count, "to-do")} updated.", status: :see_other
  rescue ArgumentError => error
    redirect_to project_todo_list_path(@project, todo_list), alert: "#{error.message.upcase_first}.", status: :see_other
  end
end
