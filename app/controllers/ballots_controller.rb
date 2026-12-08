# Casting, updating, or withdrawing a human member's ballot on a vote.
class BallotsController < ApplicationController
  include ProjectScoped

  before_action :set_votable
  before_action :set_vote

  def create
    cast_and_respond
  end

  def update
    cast_and_respond
  end

  def destroy
    @vote.withdraw_ballot(by: Current.member)
    respond_to do |format|
      format.turbo_stream { render_panel }
      format.html { redirect_to [ @project, @votable ], status: :see_other }
    end
  end

  private
    def cast_and_respond
      ballot_attrs = params.expect(ballot: [ :choice, :note ]).to_h.symbolize_keys
      ballot = @vote.cast_ballot(by: Current.member, **ballot_attrs)
      respond_to do |format|
        format.turbo_stream { render_panel(error: ballot.errors.full_messages.to_sentence.presence) }
        format.html do
          flash[:alert] = ballot.errors.full_messages.to_sentence unless ballot.persisted? && ballot.errors.empty?
          redirect_to [ @project, @votable ], status: :see_other
        end
      end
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

    def set_vote
      @vote = @votable.vote || raise(ActiveRecord::RecordNotFound)
    end

    def render_panel(error: nil)
      render turbo_stream: turbo_stream.replace(
        helpers.dom_id(@votable, :vote_panel),
        partial: "votes/panel",
        locals: { votable: @votable.reload, project: @project, ballot_error: error }
      )
    end
end
