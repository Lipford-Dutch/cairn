# POST /api/projects with a Link v1 token (SPEC §11.2): a connected CRM starts
# a project from a won deal, once a person there clicked Start project.
# Scope projects:write. With an Idempotency-Key (kept a day per connection),
# sending it again answers 200 with created: false; the same key with a
# different body is 409 idempotency_conflict.
class Api::LinkV1::ProjectsController < Api::LinkV1::BaseController
  def create
    require_scope "projects:write"
    key = request.headers["Idempotency-Key"].to_s
    return render(json: Link::ProjectStart.new(@connection).call(json_body), status: :created) if key.empty?

    once(key) { Link::ProjectStart.new(@connection).call(json_body) }
  end
end
