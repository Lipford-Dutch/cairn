# Pinning a message to the top of the board (create) and unpinning it (destroy).
class Messages::PinsController < ApplicationController
  include ProjectScoped
  before_action :set_message

  def create
    @message.pin!(by: Current.member)
    redirect_to [ @project, @message ], notice: "Message pinned.", status: :see_other
  end

  def destroy
    @message.unpin!(by: Current.member)
    redirect_to [ @project, @message ], notice: "Message unpinned.", status: :see_other
  end

  private
    def set_message
      @message = access.readable(@project.messages).find(params[:message_id])
    end
end
