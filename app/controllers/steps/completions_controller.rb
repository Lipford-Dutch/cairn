# Ticking a step (create) and unticking it (destroy).
class Steps::CompletionsController < ApplicationController
  include ProjectScoped

  before_action :set_step

  def create
    @step.complete!(by: Current.member)
    redirect_to card_path, status: :see_other
  end

  def destroy
    @step.reopen!(by: Current.member)
    redirect_to card_path, status: :see_other
  end

  private
    def set_step
      @step = Step.in_project(@project).find(params[:step_id])
    end

    def card_path
      project_card_path(@project, @step.card, anchor: helpers.dom_id(@step))
    end
end
