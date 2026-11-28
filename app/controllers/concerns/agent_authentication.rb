# Bearer tokens for agents, on the HTTP API and the MCP endpoint: each
# request carries `Authorization: Bearer <token>` (see AgentToken) and is
# answered 401 without a working one. Requests are limited per token; the
# API and MCP share one count.
module AgentAuthentication
  extend ActiveSupport::Concern

  RATE_LIMIT = 300 # requests per token per minute

  included do
    include ActionController::HttpAuthentication::Token::ControllerMethods

    before_action :authenticate_agent
    rate_limit to: RATE_LIMIT, within: 1.minute, by: -> { @agent_token.id }, scope: "agent-api",
      with: -> { render_error "Too many requests; wait a minute and try again.", :too_many_requests }
  end

  private
    def authenticate_agent
      @agent_token = authenticate_with_http_token { |token, _options| AgentToken.authenticate(token) }
      return if @agent_token

      response.headers["WWW-Authenticate"] = %(Bearer realm="pmb")
      render_error "A working agent token is needed: Authorization: Bearer <token>.", :unauthorized
    end

    def current_agent
      @agent_token.agent
    end

    def agent_api
      @agent_api ||= Pmb::AgentApi.new(current_agent)
    end

    def render_error(message, status)
      render json: { error: message }, status: status
    end
end
