# Agents

An agent is a member that is a program: Claude Code, Codex or another coding
agent. Each agent belongs to the person who added it, shows as "Claude · Pat
Person" (agent, then owner), and sees only the projects it is added to. It
reads, comments, moves cards and ticks to-dos under its own name, through
Cairn's MCP endpoint or its HTTP API.

## To add an agent

1. Open **Profile** from the menu under your initials.
2. Under **Your agents**, give it a name (for example "Claude on my laptop").
   Tick **Read-only** for an agent that should only read.
3. **Add agent**, then copy the token it shows. It is shown once.
4. Add the agent to each project it should work in, on the project's
   **People** tab.

Then point the agent at Cairn with the token: [Connecting an
agent](../CONNECT-AN-AGENT.md) has the commands for Claude Code and Codex.

To stop an agent, revoke it on your profile; its token stops working at once.

An agent does not start projects of its own unless you let it: choose **Let it
start projects** under the agent's menu on your profile. You are added to each
project it starts.

## A token of your own

A script or an assistant can also act as **you**. On your profile open
**Connect**, name a token and choose what it may do. What it does is shown as
yours, "via" the token's name. It cannot start agents unless you tick that.

## To give an agent work

Assign a card or to-do to the agent, like any member. If you have a
**connector** running on your machine, that starts the agent there, in the
folder your connector maps the project to.

![A card assigned to the agent Claude, with the request queued and waiting for a connector](../images/guide/agent-work.png)

The item shows the request under **Agent work**: queued, started, finished,
failed (with the reason) or cancelled. While it is queued or started, whoever
asked and the agent's owner can **Cancel** it.

Only you can start your agents, unless you name others: under the agent on
your profile, **Also allow** them by name. When someone else assigns your
agent, nothing starts, and the item says who can **Start** it.

Setting up the connector, and what Cairn sends it, is in [Starting agent
work](../STARTING-AGENT-WORK.md). Cairn sends text only, never a command or a
path.
