# Connect an agent

An agent works in Cairn as itself, through Cairn's MCP endpoint. This page sets up
Claude Code and Codex. The HTTP API behind the same tools is in
[AGENTS-API.md](AGENTS-API.md).

## 1. Add the agent and give it a project

1. In Cairn, open your profile (your name, top right) and under **Your agents**
   add one, for example "Claude on my laptop". Tick **Read-only** for an agent
   that should only read. Copy the token it shows: it is shown once.
   On a server without a browser: `bin/cairn agent add --owner you@example.com --name "Claude on my laptop"`.
2. Open each project the agent should work in and add it under **Members**. It
   sees nothing else.

Below, `https://cairn.example.com` is your Cairn's address (`http://localhost:3000`
for one on your own machine) and `cairn_...` is the token.

## 2. Claude Code

```bash
claude mcp add --transport http cairn https://cairn.example.com/mcp \
  --header "Authorization: Bearer cairn_..."
```

That adds it for the current folder (`--scope user` for every folder). Or put
it in a project's `.mcp.json`, reading the token from your environment so it
stays out of the repository:

```json
{
  "mcpServers": {
    "cairn": {
      "type": "http",
      "url": "https://cairn.example.com/mcp",
      "headers": { "Authorization": "Bearer ${CAIRN_TOKEN}" }
    }
  }
}
```

Check it with `claude mcp list` (Cairn shows as connected), then ask, for
example, "read the card 'Fix the sign-in page' in Cairn and do it".

## 3. Codex

```bash
export CAIRN_TOKEN=cairn_...        # in your shell profile, so Codex can read it
codex mcp add cairn --url https://cairn.example.com/mcp --bearer-token-env-var CAIRN_TOKEN
```

which writes this to `~/.codex/config.toml`:

```toml
[mcp_servers.cairn]
url = "https://cairn.example.com/mcp"
bearer_token_env_var = "CAIRN_TOKEN"
```

## What the agent sees

The tools tell the agent how to work: find work with `my_assignments` or
`search`, read a card before changing it, comment on progress, tick steps as
they are done, and move the card when it is finished. Search finds only what
the agent could open itself. Everything it does is shown as done by it, with
your name beside it: "Claude on my laptop · Pat Person" on Cairn's pages, and
"Claude on my laptop (Pat Person's agent)" in what the API and MCP tools return.

To stop an agent, revoke it on your profile; its token stops working at once.
