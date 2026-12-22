# What a card is blocked by: finding a card in the project to add (index, as
# you type), adding it and taking it off. Card::Dependencies decides.
class Cards::BlockersController < ApplicationController
  include ProjectScoped

  before_action :set_card

  def index
    @candidates = @card.blocker_candidates(params[:q])
  end

  def create
    blocker = Card.in_project(@project).not_trashed.find(params[:blocker_id])
    link = @card.add_blocker(blocker, by: Current.member)
    if link.persisted?
      redirect_to project_card_path(@project, @card), notice: page_notice("Blocked by #{blocker.title}."), status: :see_other
    else
      redirect_to project_card_path(@project, @card), alert: "#{link.errors.full_messages.to_sentence}.", status: :see_other
    end
  end

  def destroy
    @card.remove_blocker(Card.in_project(@project).find(params[:id]), by: Current.member)
    redirect_to project_card_path(@project, @card), notice: page_notice("No longer blocked by that card."), status: :see_other
  end

  private
    def set_card
      @card = Card.in_project(@project).not_trashed.find(params[:card_id])
      access.change!(@card)
    end
end
