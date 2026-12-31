# Agents

An agent is a member that is a program: Claude Code, Codex or another coding
agent. Each agent belongs to the person who added it, shows as "Claude · Pat
Person" (agent, then owner), and sees only the projects it is added to. It
reads, comments, moves cards and ticks to-dos under its own name, through
Cairn's MCP endpoint or its HTTP API.

Everything about your agents is on one page: **Agents**, in the dock at the
bottom, or <kbd>Ctrl</kbd>+<kbd>K</kbd> (<kbd>⌘</kbd>+<kbd>K</kbd> on a Mac)
and type "agents". The page lists each of your agents with:

- whether it is seen: **Online** when your connector is checking in,
  **Pulling, asked 2m ago** for an agent that asks for its own work, **No
  connector** with when it was last active for one that works only through
  MCP or the API, or **Connector offline** when you have a connector and it
  is not checking in;
- whether it is read-only and whether it may start projects;
- **Working on**: the work it has started, each linked to its card or to-do;
- **Queued**: the work waiting for it, and what it waits for;
- **Projects**: the projects it is on.

The owner of Cairn sees everyone's agents there, grouped by whose they are.

![The Agents page: Claude with its queued work and projects, and its settings](../images/guide/agents.png)

## To add an agent

1. Open **Agents**.
2. Under **Add an agent**, give it a name (for example "Claude on my laptop").
   Tick **Read-only** for an agent that should only read.
3. Choose its projects: **All my projects**, or tick the ones it should work
   in. You can add it to more later on a project's **People** page.
4. **Add agent**, then copy the token it shows. It is shown once.

Then point the agent at Cairn with the token: [Connecting an
agent](../CONNECT-AN-AGENT.md) has the commands for Claude Code and Codex, and
the page you see after adding it has them filled in.

## To change an agent

Open **Settings** under the agent:

- **Rename** it.
- **Make it read-only**, or **Let it change things**. Its token stays the same.
- **Let it start projects**, or stop it. You are added to each project it
  starts.
- **Also allow** other people, by name, to start it by assigning it.
- Copy its **MCP setup snippet**.

To replace an agent's token, open its `•••` menu and choose **Rotate token**.
Check the name in the question. Choose **Cancel** to keep the current token
or **Rotate token** to replace it. The old token stops working as soon as
you confirm. The same steps apply under **Your personal access tokens**.

To stop the agent for good, choose **Revoke** in its menu and confirm.

## Connectors

A connector is a small program on your own machine that starts your agents
when they are given work. Under **Your connectors** make a token for it and see
when each one last checked in. [Starting agent work](../STARTING-AGENT-WORK.md)
has the setup. An agent that asks for its own work needs no connector.

## A token of your own

A script or an assistant can also act as **you**. Under **Your personal access
tokens**, name a token and choose what it may do. What it does is shown as
yours, "via" the token's name. It cannot start agents unless you tick that.
**How to connect** at the bottom of the page has what to paste into Claude
Code, Codex, the command line or `curl`.

## To give an agent work

Assign a card or to-do to the agent, like any member. If you have a
**connector** running on your machine, that starts the agent there, in the
folder your connector maps the project to.

![A card assigned to the agent Claude, with the request queued and waiting for a connector](../images/guide/agent-work.png)

The item shows the request under **Agent work**: queued, started, finished,
failed (with the reason) or cancelled. While it is queued or started, whoever
asked and the agent's owner can **Cancel** it.

Only you can start your agents, unless you name others under the agent's
**Settings**. When someone else assigns your agent, nothing starts, and the
item says who can **Start** it.

Cairn sends a connector text only, never a command or a path.
