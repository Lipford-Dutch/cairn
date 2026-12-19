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

    raise Link::Error.new("invalid_request", "Idempotency-Key is at most 255 characters.", status: 400) if key.length > Link::IdempotencyKey::MAX_LENGTH
    once(key) { Link::ProjectStart.new(@connection).call(json_body) }
  end

  private
    def once(key)
      fingerprint = Link::IdempotencyKey.fingerprint(request.request_method, request.path, JSON.generate(IdempotencyKey.canonical(json_body)))
      attempt = Link::IdempotencyKey.take!(@connection, key, fingerprint)
      return render(json: JSON.parse(attempt.body).merge("created" => false), status: :ok) if attempt.replay?

      begin
        answer = yield
        attempt.update!(status: 201, body: answer.to_json)
        render json: answer, status: :created
      ensure
        attempt.delete unless attempt.status
      end
    rescue Link::IdempotencyKey::Conflict => error
      raise Link::Error.new("idempotency_conflict", error.message, status: 409)
    end
end
