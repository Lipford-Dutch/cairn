# The owner makes and revokes invitation links, from the members page.
class InvitationsController < ApplicationController
  def create
    Invitation.issue!(by: Current.member)
    redirect_to members_path, notice: "Invitation link made. Send it to the person you want to join."
  end

  def destroy
    Invitation.find(params[:id]).revoke!(by: Current.member)
    redirect_to members_path, notice: "Invitation revoked.", status: :see_other
  end
end
