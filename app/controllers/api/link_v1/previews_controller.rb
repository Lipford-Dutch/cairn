# POST /api/link/v1/previews (SPEC §7): plain-text badges for up to 25 of
# Cairn's projects, cards and to-do lists. Scope previews:read.
class Api::LinkV1::PreviewsController < Api::LinkV1::BaseController
  def create
    require_scope "previews:read"
    problems = Link::Schema.errors("previews-request", json_body)
    raise Link::Error.new("invalid_request", "The previews request is not valid: #{problems.to_sentence}", status: 400) if problems.any?

    render json: Link::Previews.new(@connection, origin: @connection.local_origin).answer(json_body["refs"])
  end
end
