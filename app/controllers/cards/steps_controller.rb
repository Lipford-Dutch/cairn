# Adding a step to a card.
class Cards::StepsController < ApplicationController
  include ProjectScoped

  def create
    card = Card.in_project(@project).find(params[:card_id])
    step = card.add_step(by: Current.member, **params.expect(step: [ :title, :assignee_id, :due_on ]).to_h.symbolize_keys)
    flash[:alert] = step.errors.full_messages.to_sentence unless step.persisted?
    redirect_to project_card_path(@project, card, anchor: "steps"), status: :see_other
  end
end
