# Moving a column left or right on its board.
class Columns::PositionsController < ApplicationController
  include ProjectScoped

  def update
    column = Column.in_project(@project).find(params[:column_id])
    column.move_to(params.expect(:position), by: Current.member)
    redirect_to project_board_path(@project, column.board), status: :see_other
  end
end
