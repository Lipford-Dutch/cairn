# Sign in and sign out. Sign-in attempts are rate limited per address, and per
# account tried, so changing address buys no more guesses at one account. The
# account's limit is the higher, and counts only what the address's let
# through, so no one address can keep someone else from signing in.
class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[ new create show ]
  TOO_MANY = -> { redirect_to new_session_path, alert: "Too many attempts. Try again in a few minutes." }
  rate_limit to: 10, within: 3.minutes, only: :create, with: TOO_MANY, name: "address"
  rate_limit to: 30, within: 3.minutes, only: :create, with: TOO_MANY, name: "account", by: -> { account_tried }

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

  # Whether a page made for the member it names is still theirs to see: yes or
  # no, for a page the browser kept and brings back (kept_page.js).
  def show
    still_theirs = authenticated? && Current.member.id.to_s == params[:member]
    head still_theirs ? :no_content : :forbidden
  end

  def destroy
    terminate_session
    redirect_to new_session_path, status: :see_other
  end

  private
    # The email address given, as Member keeps it, hashed for the cache's key.
    # Attempts that give none count by address alone.
    def account_tried
      email = Member.normalize_value_for(:email_address, params[:email_address].to_s)
      email.present? ? OpenSSL::Digest::SHA256.hexdigest(email) : "address:#{request.remote_ip}"
    end
end
