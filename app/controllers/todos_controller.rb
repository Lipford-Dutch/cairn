# Adding a to-do to a list, reading one, and editing it.
class TodosController < ApplicationController
  include TodoListScoped
  open_to_clients :show

  before_action :set_todo, only: %i[ show edit update ]

  # Quick add from the bottom of a list: back to the page it came from, ready
  # for the next one.
  def create
    todo_list = find_todo_list(params[:todo_list_id])
    todo = todo_list.add_todo(by: Current.member, **todo_params)
    flash[:alert] = todo.errors.full_messages.to_sentence unless todo.persisted?
    redirect_back_or_to project_todo_list_path(@project, todo_list), status: :see_other
  end

  def show
  end

  def edit
    @todo.todo_list.check_change!(Current.member)
  end

  def update
    if @todo.revise(by: Current.member, **todo_params)
      redirect_to project_todo_path(@project, @todo), notice: page_notice("To-do saved."), status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  private
    def set_todo
      @todo = find_todo(params[:id])
      require_sight!(@todo)
    end

    def todo_params
      params.expect(todo: [ :title, :notes, :due_on, :recurrence_rule, :on_hold, :on_hold_reason, :todo_group_id, assignee_ids: [] ]).to_h.symbolize_keys
    end
end
