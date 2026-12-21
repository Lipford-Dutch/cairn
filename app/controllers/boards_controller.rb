# A project's boards: starting one, the board itself, and renaming it.
class BoardsController < ApplicationController
  include ProjectScoped

  before_action :set_board, only: %i[ show edit update ]

  # The project's Boards tab.
  def index
    @boards = Board.active.where(project: @project).by_name
    @archived_boards = Board.archived.where(project: @project).by_name
  end

  VIEWS = %w[ board table calendar ].freeze

  # The board as columns (the default), as a table of its cards, or as a
  # calendar of their due dates: ?view=board|table|calendar.
  def show
    @view = VIEWS.include?(params[:view]) ? params[:view] : "board"
    @grid = Calendar::Grid.new(Current.member, start_date: params[:start], board: @board) if @view == "calendar"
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
    access.change?(@project) ? true : access.change!(@board)
  end

  def update
    board_params = params.expect(board: [ :name, :finishing_column_id ]).to_h.symbolize_keys
    if @board.revise(by: Current.member, **board_params)
      redirect_to project_board_path(@project, @board), notice: "Board saved."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  private
    def set_board
      @board = Board.where(project: @project).find(params[:id])
    end
end
