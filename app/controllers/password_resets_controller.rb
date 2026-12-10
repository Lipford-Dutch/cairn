# Self-service password reset via SMTP, using Rails 8's signed
# password_reset token (15-minute expiry, invalidated when the password changes).
class PasswordResetsController < ApplicationController
  allow_unauthenticated_access
  rate_limit to: 10, within: 3.minutes, only: :create,
    with: -> { redirect_to new_password_reset_path, alert: "Try again later." }

  before_action :require_smtp, only: %i[ new create ]
  before_action :set_member_by_token, only: %i[ edit update ]

  def new
  end

  def create
    if (member = Member.active.person.find_by(email_address: params[:email_address].to_s.strip.downcase))
      NotificationMailer.password_reset(member, member.generate_token_for(:password_reset)).deliver_later
    end
    redirect_to new_session_path, notice: "If that email is on this Cairn, a password reset link is on its way."
  end

  def edit
  end

  def update
    attrs = password_params
    if attrs[:password].blank?
      @member.errors.add(:password, "can't be blank")
      render :edit, status: :unprocessable_entity
    elsif @member.update(attrs)
      @member.sessions.destroy_all
      redirect_to new_session_path, notice: "Password reset. Sign in with your new password.", status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  private
    def require_smtp
      unless Cairn::Smtp.configured?
        redirect_to new_session_path, alert: "Password reset email is not configured on this Cairn."
      end
    end

    def set_member_by_token
      @member = Member.active.person.find_by_token_for(:password_reset, params[:token].to_s)
      unless @member
        redirect_to new_password_reset_path, alert: "That password reset link is invalid or has expired."
      end
    end

    def password_params
      params.expect(member: [ :password, :password_confirmation ]).to_h.symbolize_keys
    end
end
