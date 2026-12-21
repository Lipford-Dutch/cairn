# Sign in and sign out. Sign-in attempts are rate limited per address.
class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[ new create ]
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_session_path, alert: "Too many attempts. Try again in a few minutes." }

  # Someone already signed in goes home rather than to a second sign-in.
  def new
    if Member.first_run?
      redirect_to new_first_run_path
    elsif authenticated?
      redirect_to root_path
    end
  end

  def create
    if member = Member.sign_in(email_address: params[:email_address].to_s, password: params[:password].to_s)
      start_new_session_for member
      redirect_to after_authentication_url
    else
      # Shown again, not redirected, so the email address typed stays (B44).
      flash.now[:alert] = "That email address and password do not match an account."
      render :new, status: :unprocessable_entity
    end
  end

  def destroy
    terminate_session
    redirect_to new_session_path, status: :see_other
  end
end
