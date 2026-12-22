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
  ARCHIVED_PER_PAGE = 50

  # The board as columns (the default), as a table of its cards, or as a
  # calendar of their due dates: ?view=board|table|calendar. The Board and
  # Table filters live in the address (?q=, assignee=, label=, hold=1,
  # overdue=1), so a live refresh keeps them and a filtered board is a link.
  def show
    @view = VIEWS.include?(params[:view]) ? params[:view] : "board"
    @grid = Calendar::Grid.new(Current.member, start_date: params[:start], board: @board, zone: viewer_time_zone) if @view == "calendar"
    @columns = @board.columns_for_display
    @card_indicators = Board::CardIndicators.for(@columns)
    @filter = filter_params
    @milestones = @project.milestones.ordered.to_a
    set_archived_cards
    # Team only, as Card#assignable_members: a client cannot be given a card.
    @members = Member.active.where(id: @project.memberships.team.select(:member_id)).includes(:owned_by).by_name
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
    def filter_params
      { q: params[:q].to_s.strip.first(200), assignee: params[:assignee].to_s, label: params[:label].to_s,
        milestone: params[:milestone].to_s, hold: params[:hold] == "1", overdue: params[:overdue] == "1" }
    end

    def set_archived_cards
      archived = @board.cards.archived
      @archived_count = archived.count
      @archived_page = [ params[:archived_page].to_i, 1 ].max
      @archived_cards = archived.order(archived_at: :desc, id: :desc)
        .offset((@archived_page - 1) * ARCHIVED_PER_PAGE).limit(ARCHIVED_PER_PAGE)
    end

    def set_board
      @board = Board.where(project: @project).find(params[:id])
    end
end
