# One card: reading it and editing its details.
class CardsController < ApplicationController
  include ProjectScoped
  open_to_clients :show

  before_action :set_card

  def show
    # Drawer forms that redirect back with an alert must keep their input.
    if turbo_frame_request_id == "card_drawer" && flash[:alert].present?
      render plain: flash[:alert], status: :unprocessable_entity
    end
  end

  def edit
    access.change!(@card)
  end

  def update
    if @card.revise(by: Current.member, **card_params)
      redirect_to project_card_path(@project, @card), notice: page_notice("Card saved."), status: :see_other
    elsif turbo_frame_request_id == "card_drawer"
      render plain: @card.errors.full_messages.to_sentence, status: :unprocessable_entity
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
