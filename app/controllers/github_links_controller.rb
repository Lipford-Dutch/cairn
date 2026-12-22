# Linking a card to a GitHub pull request or issue, and removing the link (v0.4).
class GithubLinksController < ApplicationController
  include ProjectScoped

  before_action :set_card

  def create
    link = GithubLink.add(card: @card, url: params.expect(github_link: [ :url ])[:url], by: Current.member)
    flash[:alert] = link.errors.full_messages.to_sentence unless link.persisted?
    redirect_to project_card_path(@project, @card, anchor: "github-links"), status: :see_other
  end

  def destroy
    @card.github_links.find(params[:id]).remove(by: Current.member)
    redirect_to project_card_path(@project, @card, anchor: "github-links"), notice: page_notice("Link removed."), status: :see_other
  end

  private
    def set_card
      @card = Card.in_project(@project).find(params[:card_id])
      require_sight!(@card)
    end
end
