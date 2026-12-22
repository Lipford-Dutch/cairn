# Link v1 endpoints (SPEC §5 to §8): JSON in and out, every error in the
# protocol's shape ({ "error": { "code", "message" } }). Authenticated ones
# take the bearer token Cairn issued the peer at pairing (ldlink_), which is
# a connection's and nothing else's: it is never a person's, an agent's or an
# MCP token, and it can never start an agent.
class Api::LinkV1::BaseController < ActionController::API
  MAX_BODY = 1.megabyte
  BEARER = /\ABearer[ \t]+([^\s,]+)[ \t]*\z/i
  RATE_LIMIT = 300 # requests per connection per minute

  wrap_parameters false

  before_action :refuse_large_bodies
  before_action :authenticate_connection
  before_action :refuse_unless_active

  rate_limit to: RATE_LIMIT, within: 1.minute, by: -> { @connection&.id || request.remote_ip }, scope: "link-v1",
    with: -> { render_link_error Link::Error.new("rate_limited", "Too many requests; wait a minute.", status: 429, retry_after: 60) }

  # Rails tries the handler declared last first, so the general one comes first.
  rescue_from StandardError, with: :internal_error
  rescue_from Link::Error, with: :render_link_error

  private
    def authenticate_connection
      @connection = Link::Connection.authenticate(request.authorization.to_s[BEARER, 1])
      return if @connection

      response.headers["WWW-Authenticate"] = %(Bearer realm="cairn-link")
      raise Link::Error.new("unauthorized", "A Link v1 connection token is needed: Authorization: Bearer ldlink_…", status: 401)
    end

    def refuse_unless_active
      raise Link::Error.new("connection_revoked", "This connection was disconnected.", status: 401) if @connection.revoked?
      raise Link::Error.new("connection_paused", "This connection is paused on Cairn (#{@connection.status_reason}).", status: 423) if @connection.paused?
    end

    def require_scope(scope)
      return if @connection.granted_to_peer?(scope)

      raise Link::Error.new("scope_missing", "This connection was not granted #{scope}.", status: 403)
    end

    def refuse_large_bodies
      return unless request.content_length.to_i > MAX_BODY || request.raw_post.to_s.bytesize > MAX_BODY

      raise Link::Error.new("invalid_request", "The request body is larger than 1 MiB.", status: 413)
    end

    # The raw body as JSON (never through Rails' params, so it is read as sent).
    def json_body
      @json_body ||= JSON.parse(request.raw_post.to_s)
    rescue JSON::ParserError
      raise Link::Error.new("invalid_request", "The request body is not valid JSON.", status: 400)
    end

    # Answers a command once per Idempotency-Key (SPEC §3.1), kept a day per
    # connection: 201 with what the block returns (200 when it says
    # created: false), then 200 with the same answer and created: false for
    # the same key and body; the same key with
    # a different body, or while the first still runs, is 409.
    def once(key)
      raise Link::Error.new("invalid_request", "Idempotency-Key is at most 255 characters.", status: 400) if key.length > Link::IdempotencyKey::MAX_LENGTH
      raise Link::Error.new("invalid_request", "Idempotency-Key must be plain ASCII characters.", status: 400) unless key.ascii_only?

      fingerprint = Link::IdempotencyKey.fingerprint(request.request_method, request.path, JSON.generate(IdempotencyKey.canonical(json_body)))
      attempt = Link::IdempotencyKey.take!(@connection, key, fingerprint)
      return render(json: JSON.parse(attempt.body).merge("created" => false), status: :ok) if attempt.replay?

      begin
        answer = yield
        status = answer[:created] == false ? 200 : 201
        attempt.update!(status: status, body: answer.to_json)
        render json: answer, status: status
      ensure
        attempt.delete unless attempt.status
      end
    rescue Link::IdempotencyKey::Conflict => error
      raise Link::Error.new("idempotency_conflict", error.message, status: 409)
    end

    def render_link_error(error)
      response.headers["Retry-After"] = error.retry_after.to_s if error.retry_after
      render json: error.as_json, status: error.status
    end

    # In tests an unexpected error fails the test instead of hiding in a 500.
    def internal_error(error)
      raise error if Rails.env.test?

      Rails.error.report(error)
      render_link_error Link::Error.new("internal_error", "Something went wrong on Cairn; try again later.", status: 500)
    end
end
