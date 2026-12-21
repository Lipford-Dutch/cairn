# The owner's page: everyone in Cairn, open invitations, removing a member and
# restoring a removed person; and, for one person, changing their email or
# handing them ownership.
class MembersController < ApplicationController
  before_action :require_owner
  before_action :set_person, only: %i[ edit update ownership ]

  def index
    @members = Member.active.by_name.includes(:owned_by)
    @invitations = Invitation.newest_first.includes(:used_by, :project).limit(20)
    @projects = Project.active.by_name
    @removed = Member.person.where.not(removed_at: nil).by_name
  end

  def edit
  end

  def update
    if @member.change_email(to: params.expect(member: [ :email_address ])[:email_address], by: Current.member)
      redirect_to members_path, notice: "#{@member.name} now signs in with #{@member.email_address}.", status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  # Asks for the owner's password; they stay on as a member.
  def ownership
    Current.member.hand_over_ownership!(to: @member, password: params[:current_password])
    redirect_to root_path, notice: "#{@member.name} is now the owner of Cairn. You are a member.", status: :see_other
  rescue NotAllowed => e
    @ownership_error = "#{e.message.upcase_first}."
    render :edit, status: :unprocessable_entity
  end

  def destroy
    member = Member.find(params[:id])
    member.remove!(by: Current.member)
    redirect_to members_path, notice: "#{member.name} is removed.", status: :see_other
  end

  def restore
    member = Member.find(params[:id])
    member.restore!(by: Current.member)
    redirect_to members_path, notice: "#{member.name} is restored and can sign in again.", status: :see_other
  end

  private
    # Your own address is changed on your profile, with your password.
    def set_person
      @member = Member.person.active.find(params[:id])
      redirect_to profile_path(anchor: "email-form"), status: :see_other if @member == Current.member
    end
end
