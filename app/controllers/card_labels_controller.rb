# Attaching and detaching project labels on a card.
class CardLabelsController < ApplicationController
  include ProjectScoped

  before_action :set_card

  def create
    label = if params[:label_id].present?
      @project.labels.find(params[:label_id])
    else
      attrs = params.expect(label: [ :name, :color ]).to_h.symbolize_keys
      Label.create_for(project: @project, by: Current.member, **attrs)
    end

    if label.persisted?
      @card.add_label(label, by: Current.member)
      respond_after_change
    else
      respond_to do |format|
        format.turbo_stream { render_streams(label_error: label.errors.full_messages.to_sentence) }
        format.html { redirect_to project_card_path(@project, @card), alert: label.errors.full_messages.to_sentence, status: :see_other }
      end
    end
  end

  def destroy
    label = @project.labels.find(params[:id])
    @card.remove_label(label, by: Current.member)
    respond_after_change
  end

  private
    def set_card
      @card = Card.in_project(@project).not_trashed.find(params[:card_id])
    end

    def respond_after_change
      respond_to do |format|
        format.turbo_stream { render_streams }
        format.html { redirect_to project_card_path(@project, @card), status: :see_other }
      end
    end

    def render_streams(label_error: nil)
      @card.reload
      render turbo_stream: [
        turbo_stream.replace(
          helpers.dom_id(@card, :labels),
          partial: "labels/card_labels",
          locals: { card: @card, project: @project }
        ),
        turbo_stream.replace(
          helpers.dom_id(@card, :label_picker),
          partial: "labels/picker",
          locals: { card: @card, project: @project, label_error: label_error }
        )
      ]
    end
end
