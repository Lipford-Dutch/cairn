# Adding a column to a board.
class Boards::ColumnsController < ApplicationController
  include ProjectScoped

  def create
    board = Board.where(project: @project).find(params[:board_id])
    column = board.add_column(by: Current.member, name: params.expect(column: [ :name ])[:name])
    flash[:alert] = column.errors.full_messages.to_sentence unless column.persisted?
    redirect_to project_board_path(@project, board), status: :see_other
  end
end
