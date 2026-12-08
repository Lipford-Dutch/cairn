# Lightweight reactions (boosts) on cards, messages, notes, and comments.
class ReactionsController < ApplicationController
  include ProjectScoped

  before_action :set_reactable

  def create
    result = Reaction.toggle(reactable: @reactable, by: Current.member, emoji: params[:emoji].to_s)
    if result.is_a?(Reaction) && result.invalid?
      respond_to do |format|
        format.turbo_stream { head :unprocessable_entity }
        format.html { redirect_to return_path, alert: result.errors.full_messages.to_sentence, status: :see_other }
      end
    else
      respond_after_change
    end
  end

  def destroy
    Reaction.remove(reactable: @reactable, by: Current.member, emoji: params[:emoji].to_s)
    respond_after_change
  end

  private
    def set_reactable
      @reactable = if params.key?(:card_id)
        Card.in_project(@project).find(params[:card_id])
      elsif params.key?(:message_id)
        access.readable(@project.messages).find(params[:message_id])
      elsif params.key?(:note_id)
        access.readable(@project.notes).find(params[:note_id])
      elsif params.key?(:calendar_event_id) || params.key?(:event_id)
        @project.calendar_events.find(params[:calendar_event_id] || params[:event_id])
      elsif params.key?(:project_file_id)
        @project.project_files.find(params[:project_file_id])
      elsif params.key?(:project_link_id)
        @project.project_links.find(params[:project_link_id])
      elsif params.key?(:comment_id)
        comment = Comment.find(params[:comment_id])
        raise ActiveRecord::RecordNotFound unless comment.project == @project && access.see?(comment)

        comment
      elsif params.key?(:check_in_answer_id)
        CheckInAnswer.in_project(@project).find(params[:check_in_answer_id])
      else
        raise ActiveRecord::RecordNotFound
      end
    end

    def respond_after_change
      respond_to do |format|
        format.turbo_stream do
          render turbo_stream: turbo_stream.replace(
            helpers.dom_id(@reactable, :reactions),
            partial: "reactions/bar",
            locals: { reactable: @reactable.reload, project: @project }
          )
        end
        format.html { redirect_to return_path, status: :see_other }
      end
    end

    def return_path
      if @reactable.is_a?(Comment)
        target = @reactable.commentable
        if target.is_a?(CheckInAnswer)
          project_check_in_path(@project, target.check_in, anchor: helpers.dom_id(@reactable))
        else
          polymorphic_path([ @project, target ], anchor: helpers.dom_id(@reactable))
        end
      elsif @reactable.is_a?(CheckInAnswer)
        project_check_in_path(@project, @reactable.check_in, anchor: helpers.dom_id(@reactable))
      else
        polymorphic_path([ @project, @reactable ])
      end
    end
end
