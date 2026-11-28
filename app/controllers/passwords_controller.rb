# Changing your own password. Other sessions are signed out.
class PasswordsController < ApplicationController
  def update
    @member = Current.member
    changed = @member.change_password(
      current: params.dig(:member, :current_password),
      password: params.dig(:member, :password).to_s,
      password_confirmation: params.dig(:member, :password_confirmation).to_s,
      keep: Current.session)

    if changed
      redirect_to profile_path, notice: "Your password is changed."
    else
      render "profiles/show", status: :unprocessable_entity
    end
  end
end
