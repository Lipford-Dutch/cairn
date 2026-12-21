# Optional project milestones: a name, an optional date, and progress across
# their cards and to-do lists. Off until the first one is made.
class MilestonesController < ApplicationController
  include ProjectScoped

  before_action :set_milestone, only: %i[ show edit update destroy ]

  def index
    @milestones = @project.milestones.ordered.to_a
    @progress = Milestone.progress_for(@milestones)
  end

  def show
    @progress = @milestone.progress
    @cards_by_board = @milestone.cards.active.joins(:board)
      .where(boards: { archived_at: nil })
      .includes(:column, :board, assignees: :owned_by)
      .order("boards.name ASC, cards.position ASC, cards.id ASC")
      .group_by(&:board)
    @finishing_columns = @cards_by_board.keys.index_with do |board|
      cols = board.columns.to_a
      cols.size > 1 ? board.finishing_column(cols)&.id : nil
    end
    @todo_lists = @milestone.todo_lists.active.ordered.includes(:todos).to_a
  end

  def new
    access.change!(@project)
    @milestone = @project.milestones.build
  end

  def create
    @milestone = Milestone.start(project: @project, by: Current.member, **milestone_params)
    if @milestone.persisted?
      redirect_to project_milestone_path(@project, @milestone), notice: "Milestone created.", status: :see_other
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    access.change!(@milestone)
  end

  def update
    if @milestone.revise(by: Current.member, **milestone_params)
      redirect_to project_milestone_path(@project, @milestone), notice: "Milestone saved.", status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @milestone.remove(by: Current.member)
    redirect_to project_milestones_path(@project), notice: "Milestone deleted.", status: :see_other
  end

  private
    def set_milestone
      @milestone = @project.milestones.find(params[:id])
    end

    def milestone_params
      params.expect(milestone: [ :name, :due_on ]).to_h.symbolize_keys
    end
end
