# Archiving a board (create) and restoring it (destroy).
class Boards::ArchivesController < ApplicationController
  include ProjectScoped

  before_action { @board = Board.where(project: @project).find(params[:board_id]) }

  def create
    @board.archive!(by: Current.member)
    redirect_to project_boards_path(@project), notice: "#{@board.name} archived.", status: :see_other
  end

  def destroy
    @board.restore!(by: Current.member)
    redirect_to project_board_path(@project, @board), notice: "Board restored.", status: :see_other
  end
end
