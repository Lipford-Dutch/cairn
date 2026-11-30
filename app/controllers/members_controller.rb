# The owner's page: everyone in Cairn, open invitations, and removing a member.
class MembersController < ApplicationController
  before_action :require_owner

  def index
    @members = Member.active.by_name.includes(:owned_by)
    @invitations = Invitation.newest_first.includes(:used_by).limit(20)
  end

  def destroy
    member = Member.find(params[:id])
    member.remove!(by: Current.member)
    redirect_to members_path, notice: "#{member.name} is removed.", status: :see_other
  end
end
