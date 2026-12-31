# Connect an agent

An agent works in Cairn as itself, through Cairn's MCP endpoint. This page sets up
Claude Code and Codex. The HTTP API behind the same tools is in
[AGENTS-API.md](AGENTS-API.md).

## 1. Add the agent and give it a project

1. In Cairn, open **Agents** (in the dock at the bottom) and under **Add an
   agent** name one, for example "Claude on my laptop". Tick **Read-only** for
   an agent that should only read, and choose its projects: **All my
   projects**, or open **Choose projects** and tick the ones you want.
   Choose **Add agent**, then copy the token it
   shows: it is shown once.
   On a server without a browser: `bin/cairn agent add --owner you@example.com --name "Claude on my laptop"`.
2. To put it on another project later, add it on that project's **People**
   page. It sees nothing else.

In the commands below, replace `https://cairn.example.com` with your Cairn's
address and `cairn_...` with the agent's token.

For the desktop app's **Local Workspace**, keep Cairn open. Read the number
in `local-port` in the [app data folder](DESKTOP.md#where-local-data-lives).
For example, if it says `41234`, use `http://127.0.0.1:41234` as the address.
If Cairn picks a different port on startup, update the address.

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

## 4. Anything else

**How to connect**, at the bottom of the Agents page, has the same snippets
filled in with your address. **Your personal access tokens**, on the same
page, makes a token for a script or assistant that should act as you rather
than as an agent of its own
([what a token may do](AGENTS-API.md#your-own-token)).

- A program that can start an MCP server but not call one over HTTP:
  `bin/cairn mcp` ([the cairn command](CLI.md)).
- A program that reads instructions: point it at `/llms.txt`, or with a token at
  `/api/SKILL.md`.

## What the agent sees

The tools tell the agent how to work: find work with `my_assignments` or
`search`, read a card before changing it, comment on progress, tick steps as
they are done, and move the card when it is finished. Search finds only what
the agent could open itself. Everything it does is shown as done by it, with
your name beside it: "Claude on my laptop · Pat Person" on Cairn's pages, and
"Claude on my laptop (Pat Person's agent)" in what the API and MCP tools return.

On the **Agents** page, open the agent's `•••` menu. Choose **Rotate token**
to replace its token or **Revoke** to stop the agent for good. Check the
agent's name before you confirm. Either choice stops the old token as
soon as you confirm.
