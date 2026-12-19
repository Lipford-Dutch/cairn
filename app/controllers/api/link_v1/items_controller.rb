# POST /api/projects/:project_id/items with a Link v1 token (SPEC §12.3):
# "Send to Cairn…" from a connected chat makes a card or a to-do in a project
# linked to one of its rooms, once a person there clicked it. Scope
# items:write, and an Idempotency-Key always: sending it again answers 200
# with created: false; the same key with a different body is 409
# idempotency_conflict. Nothing it makes starts an agent (Link::ItemCreate).
class Api::LinkV1::ItemsController < Api::LinkV1::BaseController
  def create
    require_scope "items:write"
    key = request.headers["Idempotency-Key"].to_s
    raise Link::Error.new("invalid_request", "Send to Cairn needs an Idempotency-Key header.", status: 400) if key.empty?

    once(key) { Link::ItemCreate.new(@connection).call(params[:project_id], json_body) }
  end
end
