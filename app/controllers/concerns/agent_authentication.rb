# Bearer tokens on the HTTP API and the MCP endpoint, an agent's or a
# person's: each request carries `Authorization: Bearer <token>` (the scheme
# in any case, no other scheme; see AccessToken) and is answered 401 without
# a working one.
# Requests are limited per token; the API and MCP share one count, and a
# refusal says when to try again.
module AgentAuthentication
  extend ActiveSupport::Concern

  RATE_LIMIT = 300 # requests per token
  RATE_WINDOW = 1.minute
  BEARER = /\ABearer[ \t]+([^\s,]+)[ \t]*\z/i

  included do
    before_action :authenticate_agent
    rate_limit to: RATE_LIMIT, within: RATE_WINDOW, by: -> { @access_token.id }, scope: "agent-api", with: :too_many_requests
  end

  private
    def authenticate_agent
      token = request.authorization.to_s[BEARER, 1]
      @access_token = Current.access_token = AccessToken.authenticate(token)
      return if @access_token

      response.headers["WWW-Authenticate"] = %(Bearer realm="cairn")
      render_error "A working agent token is needed: Authorization: Bearer <token>.", :unauthorized
    end

    def too_many_requests
      response.headers["Retry-After"] = RATE_WINDOW.to_i.to_s
      render_error "Too many requests; wait a minute and try again.", :too_many_requests
    end

    # The member acting: the token's agent or person.
    def current_agent
      @access_token.member
    end

    def agent_api
      @agent_api ||= Cairn::AgentApi.new(current_agent, base_url: request.base_url)
    end

    def render_error(message, status)
      render json: { error: message }, status: status
    end
end
