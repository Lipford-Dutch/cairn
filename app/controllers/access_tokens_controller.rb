# A person making, rotating and revoking their own personal access tokens.
# The token is shown once, on the page returned; it is never put in a
# redirect, the flash or the log.
class AccessTokensController < ApplicationController
  before_action :set_access_token, only: %i[ rotate destroy ]

  def create
    attributes = params.expect(access_token: [ :name, scopes: [] ])
    @access_token, @token = AccessToken.issue_personal!(Current.member, name: attributes[:name], scopes: attributes[:scopes], by: Current.member)
    show_once :created
  rescue ActiveRecord::RecordInvalid => error
    redirect_to agents_path(anchor: "access-tokens"), alert: error.record.errors.full_messages.to_sentence, status: :see_other
  end

  def rotate
    @access_token, @token = @access_token.rotate!(by: Current.member)
    @rotated = true
    show_once :ok
  end

  def destroy
    @access_token.revoke!(by: Current.member)
    destination = access.client_only? ? profile_path : agents_path(anchor: "access-tokens")
    redirect_to destination, notice: "The token #{@access_token.name} is revoked.", status: :see_other
  end

  private
    def set_access_token
      @access_token = Current.member.access_tokens.active.find(params[:id])
    end

    def show_once(status)
      response.headers["Cache-Control"] = "no-store"
      render :created, status: status
    end
end
