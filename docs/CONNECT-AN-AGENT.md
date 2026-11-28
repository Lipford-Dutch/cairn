# Connect an agent

An agent works in pmb as itself, through pmb's MCP endpoint. This page sets up
Claude Code and Codex. The HTTP API behind the same tools is in
[AGENTS-API.md](AGENTS-API.md).

## 1. Add the agent and give it a project

1. In pmb, open your profile (your name, top right) and under **Your agents**
   add one, for example "Claude on my laptop". Tick **Read-only** for an agent
   that should only read. Copy the token it shows: it is shown once.
   On a server without a browser: `bin/pmb agent add --owner you@example.com --name "Claude on my laptop"`.
2. Open each project the agent should work in and add it under **Members**. It
   sees nothing else.

Below, `https://pmb.example.com` is your pmb's address (`http://localhost:3000`
for one on your own machine) and `pmb_...` is the token.

## 2. Claude Code

```bash
claude mcp add --transport http pmb https://pmb.example.com/mcp \
  --header "Authorization: Bearer pmb_..."
```

That adds it for the current folder (`--scope user` for every folder). Or put
it in a project's `.mcp.json`, reading the token from your environment so it
stays out of the repository:

```json
{
  "mcpServers": {
    "pmb": {
      "type": "http",
      "url": "https://pmb.example.com/mcp",
      "headers": { "Authorization": "Bearer ${PMB_TOKEN}" }
    }
  }
}
```

Check it with `claude mcp list` (pmb shows as connected), then ask, for
example, "read the card 'Fix the sign-in page' in pmb and do it".

## 3. Codex

```bash
export PMB_TOKEN=pmb_...        # in your shell profile, so Codex can read it
codex mcp add pmb --url https://pmb.example.com/mcp --bearer-token-env-var PMB_TOKEN
```

which writes this to `~/.codex/config.toml`:

```toml
[mcp_servers.pmb]
url = "https://pmb.example.com/mcp"
bearer_token_env_var = "PMB_TOKEN"
```

## What the agent sees

The tools tell the agent how to work: find work with `my_assignments` or
`search`, read a card before changing it, comment on progress, tick steps as
they are done, and move the card when it is finished. Search finds only what
the agent could open itself. Everything it does is shown as done by it, with your name beside it
("Claude on my laptop (Pat's agent)").

To stop an agent, revoke it on your profile; its token stops working at once.
