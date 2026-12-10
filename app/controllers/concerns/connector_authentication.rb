# Bearer tokens for connectors on /api/connector: `Authorization: Bearer
# <connector token>` (see ConnectorToken), answered 401 without a working
# one. An agent token is not a connector token, so it gets 401 here, as a
# connector token does on the agent API. Requests are limited per token.
module ConnectorAuthentication
  extend ActiveSupport::Concern

  RATE_LIMIT = 600 # requests per token
  RATE_WINDOW = 1.minute
  MAX_BODY_BYTES = 64.kilobytes

  included do
    before_action :authenticate_connector
    before_action :enforce_body_size_limit
    rate_limit to: RATE_LIMIT, within: RATE_WINDOW, by: -> { @connector_token.id }, scope: "connector-api",
      with: :too_many_requests
  end

  private
    def authenticate_connector
      token = request.authorization.to_s[AgentAuthentication::BEARER, 1]
      @connector_token = ConnectorToken.authenticate(token)
      return connector_token_stopped unless @connector_token

      machine_name = request.headers["X-Connector-Machine"].presence ||
        request.headers["X-Cairn-Machine"].presence ||
        params[:machine].presence
      @connector_token.record_presence!(machine_name: machine_name)
    end

    def enforce_body_size_limit
      return if request.get? || request.head?
      return unless request.content_length.to_i > MAX_BODY_BYTES || request.raw_post.bytesize > MAX_BODY_BYTES

      render_error "Request body is too large (at most 64 KB).", :content_too_large
    end

    def connector_token_stopped(_error = nil)
      response.headers["WWW-Authenticate"] = %(Bearer realm="cairn connector")
      render_error "A working connector token is needed: Authorization: Bearer <token>.", :unauthorized
    end

    def too_many_requests
      response.headers["Retry-After"] = RATE_WINDOW.to_i.to_s
      render_error "Too many requests; wait a minute and try again.", :too_many_requests
    end

    def connector_api
      @connector_api ||= Cairn::Work::ConnectorApi.new(@connector_token, base_url: request.base_url)
    end

    def render_error(message, status)
      render json: { error: message }, status: status
    end
end
