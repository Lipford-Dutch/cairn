# POST /api/projects with a Link v1 token (SPEC §11.2): a connected CRM starts
# a project from a won deal, once a person there clicked Start project.
# Scope projects:write, and an Idempotency-Key always (kept a day per
# connection): sending it again answers 200 with created: false; the same key
# with a different body is 409 idempotency_conflict. A deal this connection
# already started a project from answers 200 with that project and
# created: false, whatever the key (Link::ProjectStart).
class Api::LinkV1::ProjectsController < Api::LinkV1::BaseController
  def create
    require_scope "projects:write"
    key = request.headers["Idempotency-Key"].to_s
    raise Link::Error.new("invalid_request", "Start project needs an Idempotency-Key header.", status: 400) if key.empty?

    once(key) { Link::ProjectStart.new(@connection).call(json_body) }
  end
end
