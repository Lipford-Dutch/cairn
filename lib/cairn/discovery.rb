module Cairn
  # How a program connects, said to anyone: no names, no counts, no version.
  module Discovery
    extend self

    def document(base_url)
      { name: "Cairn", description: "A self-hosted project manager for people and coding agents.",
        authentication: { type: "bearer", header: "Authorization: Bearer <token>", get_a_token: "#{base_url}/connect" },
        api: { base: "#{base_url}/api", openapi: "#{base_url}/api/openapi.json", skill: "#{base_url}/api/SKILL.md", events: "#{base_url}/api/events" },
        mcp: { url: "#{base_url}/mcp", transport: "streamable-http" } }
    end

    def llms_txt(base_url)
      <<~TEXT
        # Cairn

        > A self-hosted project manager for people and coding agents: projects of boards, to-do lists, messages, docs and calendars.

        Everything here needs a token, sent as `Authorization: Bearer <token>`. A person makes one at #{base_url}/connect, for an agent or for themselves. Never ask for or use a person's password.

        ## Connect

        - [MCP](#{base_url}/mcp): the Model Context Protocol over streamable HTTP
        - [SKILL.md](#{base_url}/api/SKILL.md): how to work here, and what your token can do (needs the token)
        - [OpenAPI](#{base_url}/api/openapi.json): the HTTP API (needs the token)
        - [Connection details](#{base_url}/.well-known/cairn.json): the above as JSON
      TEXT
    end
  end
end
