# GET and DELETE /api/link/v1/connection (SPEC §6.1): Cairn's view of the
# calling app's connection, which works while paused so the peer can say why,
# and revoking it from the other side. DELETE is idempotent.
class Api::LinkV1::ConnectionsController < Api::LinkV1::BaseController
  skip_before_action :refuse_unless_active

  def show
    raise Link::Error.new("connection_revoked", "This connection was disconnected.", status: 401) if @connection.revoked?

    render json: @connection.document
  end

  def destroy
    @connection.revoke!(reason: "peer_revoked") unless @connection.revoked?
    render json: @connection.document
  end
end
