# A project's to-do lists: all of them on one page, one list on its own,
# starting a list and renaming it.
class TodoListsController < ApplicationController
  include TodoListScoped
  open_to_clients :show

  before_action :set_todo_list, only: %i[ show edit update ]

  def index
    @todo_lists = project_todo_lists.active.ordered.includes(
      :todo_groups,
      todos: [ { assignees: :owned_by }, { completed_by: :owned_by } ]
    )
    @indicators = TodoList::TodoIndicators.for(@todo_lists)
  end

  def show
    ActiveRecord::Associations::Preloader.new(
      records: [ @todo_list ],
      associations: [ :todo_groups, { todos: [ { assignees: :owned_by }, { completed_by: :owned_by } ] } ]
    ).call
    @show_all_completed = params[:completed] == "all"
    @indicators = TodoList::TodoIndicators.for([ @todo_list ])
  end

  def new
    access.change!(@project)
    @todo_list = TodoList.new
  end

  def create
    @todo_list = TodoList.start(project: @project, by: Current.member, name: todo_list_params[:name])
    if @todo_list.persisted?
      redirect_to project_todo_list_path(@project, @todo_list), notice: "List started.", status: :see_other
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    @todo_list.check_change!(Current.member)
  end

  def update
    if @todo_list.revise(by: Current.member, **todo_list_params)
      redirect_to project_todo_list_path(@project, @todo_list), notice: "List saved.", status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  private
    def set_todo_list
      @todo_list = find_todo_list(params[:id])
      require_sight!(@todo_list)
    end

    def todo_list_params
      params.expect(todo_list: [ :name, :milestone_id ]).to_h.symbolize_keys
    end
end
