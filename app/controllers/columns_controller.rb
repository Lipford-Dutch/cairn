# Renaming and removing a column. Removing one with cards takes the column
# that should receive them.
class ColumnsController < ApplicationController
  include ProjectScoped

  before_action :set_column

  def update
    unless @column.rename(by: Current.member, name: params.expect(column: [ :name ])[:name])
      flash[:alert] = @column.errors.full_messages.to_sentence
    end
    redirect_to board_path, status: :see_other
  end

  def destroy
    cards_to = @column.board.columns.find_by(id: params[:cards_to]) if params[:cards_to].present?
    @column.remove(by: Current.member, cards_to: cards_to)
    redirect_to board_path, notice: "Column removed.", status: :see_other
  rescue ArgumentError => error
    redirect_to board_path, alert: "#{error.message.upcase_first}.", status: :see_other
  end

  private
    def set_column
      @column = Column.in_project(@project).find(params[:id])
    end

    def board_path
      project_board_path(@project, @column.board)
    end
end
