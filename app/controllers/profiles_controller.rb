# The signed-in member's own name; the password form on the same page posts
# to PasswordsController.
class ProfilesController < ApplicationController
  def show
    @member = Current.member
  end

  def update
    @member = Member.find(Current.member.id)
    if @member.update(params.expect(member: [ :name ]))
      redirect_to profile_path, notice: "Your name is saved."
    else
      render :show, status: :unprocessable_entity
    end
  end
end
