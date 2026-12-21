# Moving a card to a column and a place in it. The board's drag and drop and
# keyboard moves send JSON and get 204; the card page's form gets a redirect.
class Cards::PlacementsController < ApplicationController
  include ProjectScoped

  def update
    card = Card.in_project(@project).find(params[:card_id])
    placement = params.expect(placement: [ :column_id, :position, :place ])
    column = card.board.columns.find(placement[:column_id])
    card.move_to(column, position: position_from(placement, column), by: Current.member)

    respond_to do |format|
      format.html { redirect_to return_path(card), notice: page_notice("Card moved."), status: :see_other }
      format.json { head :no_content }
    end
  rescue ArgumentError => error
    respond_to do |format|
      format.html { redirect_to return_path(card), alert: "#{error.message.upcase_first}.", status: :see_other }
      format.json { render json: { error: error.message }, status: :unprocessable_entity }
    end
  end

  private
    # The board's Table view moves a card and stays on the table.
    def return_path(card)
      if params[:return_to] == "table"
        project_board_path(@project, card.board, view: "table")
      else
        project_card_path(@project, card)
      end
    end

    # JSON sends a 0-based position; the form asks for a 1-based place. With
    # neither, the card goes to the bottom.
    def position_from(placement, column)
      if placement[:place].present?
        placement[:place].to_i - 1
      else
        placement[:position].presence || column.active_cards.size
      end
    end
end
