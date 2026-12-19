# Events (SPEC §8): POST /api/link/v1/events takes one pushed event, signed
# with Standard Webhooks headers and verified over the raw body; scope
# events:write. GET /api/link/v1/events?after=<cursor> is the pull feed of
# Cairn's events for this connection; scope events:read.
class Api::LinkV1::EventsController < Api::LinkV1::BaseController
  def index
    require_scope "events:read"
    render json: Link::Feed.new(@connection).page(after: request.query_parameters["after"], limit: request.query_parameters["limit"])
  end

  def create
    Link::Inbound.new(@connection).receive(request.raw_post.to_s,
      id: request.headers["webhook-id"].to_s, timestamp: request.headers["webhook-timestamp"].to_s,
      signature: request.headers["webhook-signature"].to_s)
    head :no_content
  end
end
