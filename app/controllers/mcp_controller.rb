# The MCP endpoint over streamable HTTP, built the way the mcp gem documents
# for a Rails controller: a server per request for the agent acting
# (Cairn::Mcp), a stateless transport and one JSON answer per request.
# DNS-rebinding protection is off because every request must carry a bearer
# token, which a browser never adds on its own; Rails' host check still runs.
# Refusals before the transport (no token, too many requests) are JSON-RPC
# errors, so an MCP client can read them.
class McpController < ActionController::API
  include AgentAuthentication

  def handle
    transport = MCP::Server::Transports::StreamableHTTPTransport.new(Cairn::Mcp.server(agent_api),
      stateless: true, enable_json_response: true, serve_subscriptions_listen: false, dns_rebinding_protection: false)
    status, headers, body = transport.handle_request(request)

    headers.except("Content-Type", "content-type").each { |name, value| response.headers[name] = value }
    content_type = headers["Content-Type"] || headers["content-type"] || "application/json"
    render body: Array(body).join, status: status, content_type: content_type
  end

  private
    # The JSON-RPC id of the request, when its body says one, for the error.
    def render_error(message, status)
      id = request_id
      code = status == :too_many_requests ? -32029 : -32001
      render json: { jsonrpc: "2.0", id: id.is_a?(String) || id.is_a?(Integer) ? id : nil,
        error: { code: code, message: message } }, status: status
    end

    def request_id
      body = JSON.parse(request.raw_post)
      body["id"] if body.is_a?(Hash)
    rescue JSON::ParserError
      nil
    end
end
