# Adding a step to a card.
class Cards::StepsController < ApplicationController
  include ProjectScoped

  def create
    card = Card.in_project(@project).find(params[:card_id])
    attributes = params.expect(step: [ :title, :assignee_id, :due_on ])
    # Older forms send only the card in the URL.
    if params[:step].fetch(:card_id, card.id).to_s != card.id.to_s
      return render plain: "This step belongs to another card.", status: :unprocessable_content
    end
    step = card.add_step(by: Current.member, **attributes.to_h.symbolize_keys)
    flash[:alert] = step.errors.full_messages.to_sentence unless step.persisted?
    redirect_to project_card_path(@project, card, anchor: "steps"), status: :see_other
  end
end
