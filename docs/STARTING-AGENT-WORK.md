# Starting agent work

Assign a card or to-do to your agent and it starts working on your own
machine. Cairn queues the request; a connector on your machine takes it and
starts the agent there. Everything else in Cairn works without a connector.

## What you need

- An agent of yours on the project (see [CONNECT-AN-AGENT.md](CONNECT-AN-AGENT.md)),
  so the session it starts can read the card and report back through MCP.
- The connector, from the techat repository. It is one program that serves
  any number of servers, techat and Cairn alike; Cairn does not ship its own. At
  the time of writing the connector is still being built (techat's M9); the
  API it speaks is [CONNECTOR-API.md](CONNECTOR-API.md).

## Point the connector at Cairn

1. In Cairn, open your profile and under **Your connectors** make a token, named
   for the machine ("My laptop"). Copy it: it is shown once.
2. In the connector's config, add Cairn as a server beside any others: its
   address (`https://cairn.example.com`) and that token.
3. Still in the connector's config, map each Cairn project you want work in to a
   folder on your machine (the project's id and name are on its page and in
   each request), and say which command starts your agent there.
4. Run the connector. Within a few seconds Cairn sees it check in, and items
   assigned to your agents stop saying "waiting for a connector".

## Use it

Assign the card or to-do to your agent, on its edit page or through the API.
The item shows the request under **Agent work** and keeps it up to date:
queued (waiting for a connector, or taken by one), started, finished, failed
with the reason, or cancelled. While it is queued or started, whoever asked,
and the agent's owner, can cancel it there; taking the agent off the item
cancels it too. Each step is in the project's activity.

Work also stops by itself, cancelled with the reason, as soon as it may no
longer go on: the card, its to-do list or its project is archived, the agent
or its owner is taken off the project, the agent is revoked, or whoever asked
leaves the project or Cairn or is taken off the agent's allow-list.

By default only you can start your agents. To let someone else, open your
profile and, under the agent, **Also allow** them by name; remove them the same
way. When anyone else assigns your agent, the assignment stands, nothing
starts, and the item says so. You (or someone you allow) can then start it
with **Start** on the item; the same button starts it again after a request
has ended.

## The security model, in plain words

- **Cairn sends text, never commands.** A request holds the item's title, its
  description as plain text and a link back to it, plus which agent, which
  project and who asked. Files in the description are left out, names
  included; steps, comments and everything else stay in Cairn. Which folder a
  project maps to and which command runs are in your connector's config on
  your machine, and nothing Cairn sends can change them.
- **Only you, or people you name, can start your agents.** Not other members
  of the project, not the owner of Cairn, and not other agents.
- **Your connector token sees only your agents' work.** It cannot read
  projects, cards or anything else, and it cannot see or touch other people's
  requests. It is not an agent token, and neither works in the other's place.
- **Tokens are shown once and stored as fingerprints.** A copy of the database
  does not reveal them. Revoke a lost one from your profile; leaving Cairn revokes
  all of yours, and revoking an agent cancels its unfinished work.
- **Work stops when access does.** Cairn checks, whenever it hands work out and
  whenever a connector reports, that the agent can still change the item and
  whoever asked may still start it; if not, the work is cancelled, so a
  running session is told to stop.
- **Each hand-out has its own claim.** Only the connector holding the latest
  one can report the work started or finished.
- **The connector only reaches out.** It asks Cairn for work over HTTPS; Cairn never
  connects to your machine, so it works from behind any home network.
- **Lost work does not hang forever.** A request taken but not reported started
  within 2 minutes goes back to the queue once, then fails; one started and not
  finished within 12 hours fails.
- The agent's session works in Cairn as the agent, through MCP, so what it does
  is shown as its own; the connector never relays a session's output.
