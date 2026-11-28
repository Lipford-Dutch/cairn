# The MCP endpoint over streamable HTTP, built the way the mcp gem documents
# for a Rails controller: a server per request for the agent acting
# (Pmb::Mcp), a stateless transport and one JSON answer per request.
# DNS-rebinding protection is off because every request must carry a bearer
# token, which a browser never adds on its own; Rails' host check still runs.
class McpController < ActionController::API
  include AgentAuthentication

  def handle
    transport = MCP::Server::Transports::StreamableHTTPTransport.new(Pmb::Mcp.server(agent_api),
      stateless: true, enable_json_response: true, serve_subscriptions_listen: false, dns_rebinding_protection: false)
    status, headers, body = transport.handle_request(request)

    headers.except("Content-Type", "content-type").each { |name, value| response.headers[name] = value }
    content_type = headers["Content-Type"] || headers["content-type"] || "application/json"
    render body: Array(body).join, status: status, content_type: content_type
  end
end
