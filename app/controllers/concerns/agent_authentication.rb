# Bearer tokens for agents, on the HTTP API and the MCP endpoint: each
# request carries `Authorization: Bearer <token>` (the scheme in any case, no
# other scheme; see AgentToken) and is answered 401 without a working one.
# Requests are limited per token; the API and MCP share one count, and a
# refusal says when to try again.
module AgentAuthentication
  extend ActiveSupport::Concern

  RATE_LIMIT = 300 # requests per token
  RATE_WINDOW = 1.minute
  BEARER = /\ABearer[ \t]+([^\s,]+)[ \t]*\z/i

  included do
    before_action :authenticate_agent
    rate_limit to: RATE_LIMIT, within: RATE_WINDOW, by: -> { @agent_token.id }, scope: "agent-api", with: :too_many_requests
  end

  private
    def authenticate_agent
      token = request.authorization.to_s[BEARER, 1]
      @agent_token = AgentToken.authenticate(token)
      return if @agent_token

      response.headers["WWW-Authenticate"] = %(Bearer realm="cairn")
      render_error "A working agent token is needed: Authorization: Bearer <token>.", :unauthorized
    end

    def too_many_requests
      response.headers["Retry-After"] = RATE_WINDOW.to_i.to_s
      render_error "Too many requests; wait a minute and try again.", :too_many_requests
    end

    def current_agent
      @agent_token.agent
    end

    def agent_api
      @agent_api ||= Cairn::AgentApi.new(current_agent)
    end

    def render_error(message, status)
      render json: { error: message }, status: status
    end
end
