# Starting agent work

Assign a card or to-do to your agent and it starts working. Cairn queues the
request, and one of two things takes it: a connector on your own machine, which
starts the agent there, or the agent itself, asking for its work with its own
token (see [Pulling work](#pulling-work-without-a-connector)). Everything else
in Cairn works without either.

## What you need

- An agent of yours on the project (see [Connect an agent](CONNECT-AN-AGENT.md)),
  so the session it starts can read the card and report back through MCP.
- A connector, or an agent that pulls its own work. The connector comes with
  the techat repository: one program that serves any number of servers, techat
  and Cairn alike; Cairn does not ship its own. The API it speaks is
  [CONNECTOR-API.md](CONNECTOR-API.md).

## Point the connector at Cairn

1. In Cairn, open **Agents** and under **Your connectors** make a token, named
   for the machine ("My laptop"). Copy it: it is shown once.
2. In the connector's config, add Cairn as a server beside any others: its
   address (`https://cairn.example.com`) and that token.
3. Still in the connector's config, map each Cairn project you want work in to a
   folder on your machine (the project's id and name are on its page and in
   each request), and say which command starts your agent there.
4. Run the connector. Within a few seconds Cairn sees it check in, and items
   assigned to your agents stop saying "waiting for a connector", and the
   Agents page shows them **Online**.

## Pulling work without a connector

An agent that runs on a schedule, in the cloud or behind a firewall can take
its work itself, with its own token, over MCP or HTTP:

1. `next_work` (`POST /api/work/next`) hands it the oldest work queued for it,
   with a claim, or nothing. `wait` holds the answer up to 25 seconds.
2. `report_work` (`POST /api/work/:id/report`) with that claim says how it is
   going: `started` within 2 minutes, `progress` with a message, then
   `finished`, `failed` (with an `exit_status`) or `declined`.
3. `read_work` (`GET /api/work/:id`) shows how it stands. Check it while you
   work: when someone cancels, it says who and why, and `report_work` is
   refused with the same words.

A person's token with the `start_agents` scope takes the work of that person's
agents in the same way. The connector and pulling can be used together; each
hand-out goes to one of them only.

Cairn notes when an agent last asked for work. On the item, an agent that has
asked is shown as **Pulling, asked 2m ago** rather than "Connector offline", its
queued work as waiting for the agent to ask, and work it took as **taken by
the agent**. An agent whose owner has no connector and that has never asked
for work is shown as **No connector**, with when it was last active.

## Use it

Assign the card or to-do to your agent, under **Assigned to** on the item or
through the API.
The item shows the request under **Agent work** and keeps it up to date:
queued (waiting for a connector or for the agent to ask, or taken by one of
them), started, finished, failed with the reason, or cancelled. While it is
queued or started, whoever asked, and the agent's owner, can cancel it there;
taking the agent off the item cancels it too. Each step is in the project's
activity. An agent reading the card or to-do (`read_item`) sees the same work
under `work`, so it can tell what is already running.

## The Agent Command Center

The **Agent work** section of a card or to-do is where you follow and steer it:

- **Presence.** Beside each agent: **Online** with the machine's name while its
  owner's connector is checking in, **Pulling** with when it last asked for an
  agent that takes its own work, or **Connector offline**.
- **Live progress.** The lines a connector or agent reports while it works
  (`progress`) appear under the request as they arrive, the latest 15.
- **Start, cancel and re-run.** **Start** asks an assigned agent to work;
  **Cancel** stops queued or started work; **Re-run with note** starts an
  agent again after its last request ended, with your note posted as a comment
  and added to what it is sent.
- **Column automations.** A board column can assign and start one of the
  project's agents on every card moved into it (**Automation** on the column).
- **Active agents** on the **Next** page lists the work running now across your
  projects, and the **Agents** page shows what each of your agents is working
  on and what is queued for it.

Work also stops by itself, cancelled with the reason, as soon as it may no
longer go on: the card, its to-do list or its project is archived, the agent
or its owner is taken off the project, the agent is revoked, or whoever asked
leaves the project or Cairn or is taken off the agent's allow-list.

By default only you can start your agents. To let someone else, open
**Agents** and, under the agent's **Settings**, **Also allow** them by name;
remove them the same way. When anyone else assigns your agent, the assignment stands, nothing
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
  does not reveal them. Revoke a lost one on the Agents page; leaving Cairn revokes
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
