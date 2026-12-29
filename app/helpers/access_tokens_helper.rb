# Tokens, and what to paste where to use one.
module AccessTokensHelper
  SCOPE_LABELS = {
    "write" => "Add and change things",
    "manage" => "Manage projects, and delete things for good",
    "start_agents" => "Start agents. This runs programs on someone's machine"
  }.freeze

  # "Reads, adds and changes things": what a token may do.
  def scopes_summary(token)
    words = { "read" => "read", "write" => "change", "manage" => "manage", "start_agents" => "start agents" }
    "Can #{token.granted_scopes.map { |scope| words.fetch(scope) }.to_sentence}"
  end

  # What to paste to connect each kind of program, filled in with this
  # host and token.
  def connection_snippets(slug, token)
    [
      { id: "snippet-mcp", label: "MCP config (JSON)", hint: "For .mcp.json, or any client that reads one.", copy: "Copy MCP",
        text: mcp_json(slug, token) },
      { id: "snippet-cli", label: "CLI (Claude Code)", copy: "Copy CLI",
        text: %(claude mcp add --transport http #{slug} #{cairn_base_url}/mcp --header "Authorization: Bearer #{token}") },
      { id: "snippet-codex", label: "Codex", hint: "Put this in ~/.codex/config.toml, and set CAIRN_TOKEN to the token.", copy: "Copy Codex",
        text: "[mcp_servers.#{slug}]\nurl = \"#{cairn_base_url}/mcp\"\nbearer_token_env_var = \"CAIRN_TOKEN\"" },
      { id: "snippet-cairn", label: "cairn command", hint: "From a copy of Cairn's source; it asks for the token.", copy: "Copy command",
        text: "bin/cairn login --url #{cairn_base_url}" },
      { id: "snippet-curl", label: "curl", copy: "Copy curl", text: curl_setup_snippet(token: token) }
    ]
  end

  # The JSON an MCP client reads.
  def mcp_json(slug, token)
    JSON.pretty_generate(mcpServers: { slug => { type: "http", url: "#{cairn_base_url}/mcp", headers: { Authorization: "Bearer #{token}" } } })
  end
end
