# Opening, closing, and reopening a partnership vote on a card or message.
# A vote is the team's: a client finds nothing here, whatever they can see.
class VotesController < ApplicationController
  include ProjectScoped, VotePanel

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
end
