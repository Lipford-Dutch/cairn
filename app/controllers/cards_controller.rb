# One card: reading it and editing its details.
class CardsController < ApplicationController
  include ProjectScoped
  open_to_clients :show

  before_action :set_card

  def show
  end

  def edit
    access.change!(@card)
  end

  def update
    if @card.revise(by: Current.member, **card_params)
      redirect_to project_card_path(@project, @card), notice: page_notice("Card saved."), status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  private
    def set_card
      @card = Card.in_project(@project).not_trashed.find(params[:id])
      require_sight!(@card)
    end

    def card_params
      params.expect(card: [ :title, :description, :due_on, :priority, :milestone_id, :recurrence_rule, :on_hold, :on_hold_reason, assignee_ids: [] ]).to_h.symbolize_keys
    end
end
