# A project's boards: starting one, the board itself, and renaming it.
class BoardsController < ApplicationController
  include ProjectScoped

  before_action :set_board, only: %i[ show edit update ]

  # The project's Boards tab.
  def index
    @boards = Board.where(project: @project).by_name
  end

  def show
    @columns = @board.columns_for_display
    @card_indicators = Board::CardIndicators.for(@columns)
    @archived_cards = @board.cards.archived.order(archived_at: :desc).limit(50)
    @members = Member.active.where(id: @project.memberships.select(:member_id)).includes(:owned_by).by_name
  end

  def new
    access.change!(@project)
    @board = Board.new(project: @project)
  end

  def create
    @board = Board.start(project: @project, by: Current.member, name: params.expect(board: [ :name ])[:name])
    if @board.persisted?
      redirect_to project_board_path(@project, @board), notice: "Board started."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    access.change!(@board)
  end

  def update
    if @board.rename(by: Current.member, name: params.expect(board: [ :name ])[:name])
      redirect_to project_board_path(@project, @board), notice: "Board renamed."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  private
    def set_board
      @board = Board.where(project: @project).find(params[:id])
    end
end
