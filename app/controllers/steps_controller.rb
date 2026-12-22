# Editing and removing a step on a card.
class StepsController < ApplicationController
  include ProjectScoped

  before_action :set_step

  def update
    unless @step.revise(by: Current.member, **params.expect(step: [ :title, :assignee_id, :due_on ]).to_h.symbolize_keys)
      flash[:alert] = @step.errors.full_messages.to_sentence
    end
    redirect_to card_path, status: :see_other
  end

  def destroy
    @step.remove(by: Current.member)
    redirect_to card_path, notice: page_notice("Step removed."), status: :see_other
  end

  private
    def set_step
      @step = Step.in_project(@project).find(params[:id])
    end

    def card_path
      project_card_path(@project, @step.card, anchor: "steps")
    end
end
