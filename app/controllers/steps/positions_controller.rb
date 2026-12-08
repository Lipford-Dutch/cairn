# Moving a step up or down its card.
class Steps::PositionsController < ApplicationController
  include ProjectScoped

  def update
    step = Step.in_project(@project).find(params[:step_id])
    step.move_to(params.expect(:position), by: Current.member)
    respond_to do |format|
      format.html { redirect_to project_card_path(@project, step.card, anchor: "steps"), status: :see_other }
      format.json { head :no_content }
    end
  end
end
