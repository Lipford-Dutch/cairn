module VotePanel
  private
    def set_votable
      @votable = if params.key?(:card_id)
        Card.in_project(@project).find(params[:card_id])
      elsif params.key?(:message_id)
        access.readable(@project.messages).find(params[:message_id])
      else
        raise ActiveRecord::RecordNotFound
      end
    end

    def render_panel(error: nil)
      render turbo_stream: turbo_stream.replace(
        helpers.dom_id(@votable, :vote_panel),
        partial: "votes/panel",
        locals: { votable: @votable.reload, project: @project, ballot_error: error }
      )
    end
end
