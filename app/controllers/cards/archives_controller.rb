# Archiving a card (create) and restoring it (destroy).
class Cards::ArchivesController < ApplicationController
  include ProjectScoped

  def create
    card = Card.in_project(@project).find(params[:card_id])
    card.archive!(by: Current.member)
    redirect_to project_board_path(@project, card.board), notice: "Card archived.", status: :see_other
  end

  def destroy
    card = Card.in_project(@project).find(params[:card_id])
    card.restore!(by: Current.member)
    redirect_to project_card_path(@project, card), notice: "Card restored.", status: :see_other
  end
end
