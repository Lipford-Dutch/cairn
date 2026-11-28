# Sign in and sign out. Sign-in attempts are rate limited per address.
class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[ new create ]
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_session_path, alert: "Too many attempts. Try again in a few minutes." }

  def new
    redirect_to new_first_run_path if Member.first_run?
  end

  def create
    if member = Member.sign_in(email_address: params[:email_address].to_s, password: params[:password].to_s)
      start_new_session_for member
      redirect_to after_authentication_url
    else
      redirect_to new_session_path, alert: "That email address and password do not match an account."
    end
  end

  def destroy
    terminate_session
    redirect_to new_session_path, status: :see_other
  end
end
