# Opening an invitation link: the person chooses a name and password and joins.
class JoinsController < ApplicationController
  allow_unauthenticated_access
  before_action :set_invitation

  def new
    @member = Member.new
  end

  def create
    @member = @invitation.accept!(**member_params.to_h.symbolize_keys)
    if @member.persisted?
      start_new_session_for @member
      destination = @invitation.project ? project_path(@invitation.project) : root_path
      redirect_to destination, notice: "Welcome to Cairn, #{@member.name}."
    else
      render :new, status: :unprocessable_entity
    end
  rescue Invitation::ProjectGone
    render :project_gone, status: :gone
  rescue Invitation::Unusable
    render :unusable, status: :gone
  end

  private
    def set_invitation
      @invitation = Invitation.find_by(token: params[:token].to_s)
      if @invitation&.status == :project_gone
        render :project_gone, status: :gone
      elsif !@invitation&.usable?
        render :unusable, status: :gone
      end
    end

    def member_params
      params.expect(member: [ :name, :email_address, :password, :password_confirmation ])
    end
end
