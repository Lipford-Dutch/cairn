# Requests that change something and carry an Idempotency-Key header are done
# once: sending one again, within a day, with the same token, key and content
# answers what the first did, marked Idempotency-Replayed. The same key with
# different content is refused (422), and while the first still runs so is the
# second (409). Only a success is kept; a refusal changed nothing, so the key
# can be used again.
module Idempotent
  extend ActiveSupport::Concern

  included do
    around_action :do_once, if: -> { !request.get? && !request.head? && request.headers["Idempotency-Key"].present? }
  end

  private
    def do_once
      key = request.headers["Idempotency-Key"].to_s
      return render_error("Idempotency-Key is at most #{IdempotencyKey::MAX_LENGTH} characters.", :bad_request) if key.length > IdempotencyKey::MAX_LENGTH
      return render_error("Idempotency-Key must be plain ASCII characters.", :bad_request) unless key.ascii_only?

      fingerprint = IdempotencyKey.fingerprint(request.request_method, request.path,
        [ request.query_parameters, request.request_parameters, request.headers["If-Match"] ])
      attempt = IdempotencyKey.take!(@access_token, key, fingerprint)
      return replay(attempt) if attempt.replay?

      begin
        yield
        attempt.finish!(response.status, response.body) if response.successful?
      ensure
        attempt.delete unless attempt.replay?
      end
    rescue IdempotencyKey::Conflict => error
      render_error "#{error.message.upcase_first}.", error.kind == :running ? :conflict : :unprocessable_entity
    end

    def replay(attempt)
      response.headers["Idempotency-Replayed"] = "true"
      render body: attempt.body, status: attempt.status, content_type: "application/json"
    end
end
