# The signed-in member's own profile: name, picture, and the optional title,
# location and status. The password form on the same page posts to
# PasswordsController.
class ProfilesController < ApplicationController
  def show
    @member = @saved = Current.member
  end

  def update
    @member = Member.find(Current.member.id)
    if @member.update(profile_params)
      redirect_to profile_path, notice: notice_for(profile_params)
    else
      # The picture shown is the saved one, never the refused upload.
      @saved = Member.find(@member.id)
      render :show, status: :unprocessable_entity
    end
  end

  def remove_avatar
    Member.find(Current.member.id).remove_avatar
    redirect_to profile_path, notice: "Your picture is removed.", status: :see_other
  end

  private
    def profile_params
      @profile_params ||= params.expect(member: [ :name, :title, :location, :status, :avatar ])
    end

    def notice_for(attributes)
      attributes.keys == [ "avatar" ] ? "Your picture is saved." : "Your profile is saved."
    end
end
