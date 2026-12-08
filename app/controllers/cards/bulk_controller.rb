# One change to the cards selected on a board (Select mode). Only cards on
# this board are found; Card::Bulk checks every one before changing any.
class Cards::BulkController < ApplicationController
  include ProjectScoped

  def create
    board = Board.where(project: @project).find(params[:board_id])
    ids = Array(params[:card_ids]).compact_blank
    cards = board.cards.where(id: ids).to_a
    raise ActiveRecord::RecordNotFound if cards.size != ids.uniq.size

    column = board.columns.find(params[:column_id]) if params[:operation] == "move" && params[:column_id].present?
    count = Card::Bulk.new(cards: cards, by: Current.member)
      .apply(params[:operation].to_s, column: column, assignee_id: params[:assignee_id].presence, due_on: params[:due_on])
    redirect_to project_board_path(@project, board), notice: "#{helpers.pluralize(count, "card")} updated.", status: :see_other
  rescue ArgumentError => error
    redirect_to project_board_path(@project, board), alert: "#{error.message.upcase_first}.", status: :see_other
  end
end
