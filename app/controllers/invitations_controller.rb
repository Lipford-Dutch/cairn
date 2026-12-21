# The owner makes and revokes invitation links, from the members page.
class InvitationsController < ApplicationController
  def create
    project = Project.find(params[:project_id]) if params[:project_id].present?
    # The role is chosen for a project; without one the person joins the team.
    role = project ? params[:role].presence || "member" : "member"
    Invitation.issue!(by: Current.member, project: project, role: role, email_address: params[:email_address].presence)
    redirect_to members_path, notice: "Invitation link made. Send it to the person you want to join."
  rescue ActiveRecord::RecordInvalid => e
    redirect_to members_path, alert: e.record.errors.full_messages.to_sentence
  end

  def destroy
    Invitation.find(params[:id]).revoke!(by: Current.member)
    redirect_to members_path, notice: "Invitation revoked.", status: :see_other
  end
end
