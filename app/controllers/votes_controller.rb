# Opening, closing, and reopening a partnership vote on a card or message.
# A vote is the team's: a client finds nothing here, whatever they can see.
class VotesController < ApplicationController
  include ProjectScoped

  before_action :require_team, :set_votable

  def create
    @vote = @votable.start_vote(by: Current.member, quorum: params.dig(:vote, :quorum).presence)
    respond_to do |format|
      format.turbo_stream { render_panel }
      format.html do
        flash[:alert] = @vote.errors.full_messages.to_sentence unless @vote.persisted?
        redirect_to [ @project, @votable ], status: :see_other
      end
    end
  end

  def update
    @vote = @votable.vote || raise(ActiveRecord::RecordNotFound)
    if params[:reopen].present?
      @vote.reopen!(by: Current.member)
    else
      @vote.close!(by: Current.member)
    end
    respond_to do |format|
      format.turbo_stream { render_panel }
      format.html { redirect_to [ @project, @votable ], status: :see_other }
    end
  end

  private
    def require_team
      raise ActiveRecord::RecordNotFound unless access.team_on?(@project)
    end

    def set_votable
      @votable = if params.key?(:card_id)
        Card.in_project(@project).find(params[:card_id])
      elsif params.key?(:message_id)
        access.readable(@project.messages).find(params[:message_id])
      else
        raise ActiveRecord::RecordNotFound
      end
    end

    def render_panel
      render turbo_stream: turbo_stream.replace(
        helpers.dom_id(@votable, :vote_panel),
        partial: "votes/panel",
        locals: { votable: @votable.reload, project: @project }
      )
    end
end
