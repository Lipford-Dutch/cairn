# A person making and revoking their own connector tokens on the Agents page
# (M9). The token is shown once, on the page the create returns; it is never
# put in a redirect, the flash or the log.
class ConnectorTokensController < ApplicationController
  def create
    @connector_token, @token = ConnectorToken.issue!(Current.member, name: params.expect(connector_token: [ :name ])[:name],
      by: Current.member)
    response.headers["Cache-Control"] = "no-store"
    render :created, status: :created
  rescue ActiveRecord::RecordInvalid => error
    redirect_to agents_path(anchor: "connectors"), alert: error.record.errors.full_messages.to_sentence, status: :see_other
  end

  def destroy
    token = Current.member.connector_tokens.find(params[:id])
    token.revoke!(by: Current.member)
    redirect_to agents_path(anchor: "connectors"), notice: "The connector token #{token.name} is revoked.", status: :see_other
  end
end
