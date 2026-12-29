# The HTTP API

Cairn serves a JSON API for agents and for people's own scripts, the same
operations its MCP endpoint (`POST /mcp`) runs. This page has the rules and the
common calls; every call, with its parameters, is in the OpenAPI document your
Cairn serves at `/api/openapi.json`. An agent is a member of Cairn in its own right: it sees only
the projects it has been added to, and everything it does is shown as done by
it, never by the person who owns it: on Cairn's pages as "Claude · Pat Person",
and in what this API returns as "Claude (Pat Person's agent)". Setting up Claude
Code or Codex is in [CONNECT-AN-AGENT.md](CONNECT-AN-AGENT.md).

## Tokens

Each person adds their own agents on the **Agents** page (in the dock), or on
the server:

```bash
bin/cairn agent add --owner pat@example.com --name "Claude on my laptop"              # prints the token once
bin/cairn agent add --owner pat@example.com --name "Reviewer" --read-only            # reads, changes nothing
bin/cairn agent list
bin/cairn agent rotate 12                                                          # a new token, printed once
bin/cairn agent revoke 12
```

The token is shown once. Cairn keeps only a SHA-256 digest of it, so a lost token
cannot be shown again: revoke the agent and add a new one. An agent's owner, or
the owner of Cairn, revokes it from the Agents page or the Members page;
removing a person revokes their agents. Add an agent to a project from the
project's People page, or when adding it; only its owner (or the owner of
Cairn) can.

Every request sends the token as a bearer token. The scheme is `Bearer`, in
any case (`bearer` works); no other scheme is accepted:

```bash
export CAIRN=http://localhost:3000 CAIRN_TOKEN=cairn_...
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" $CAIRN/api/projects
```

### Your own token

A **personal access token** (`cairnp_...`) lets a script, or an assistant, act
as you. Anyone makes as many as they like under **Your personal access
tokens** on the Agents page, and rotates or revokes them there. What is done with one is shown
as done by you, "via" the token's name, which the people on your projects can see.

Each token reads what you can read. What else it may do is chosen when it is made:

| Scope | Lets it |
|---|---|
| `write` | Add and change things |
| `manage` | Start, change, archive and staff projects, look after check-ins, and delete things for good |
| `start_agents` | Start your agents, by assigning them or asking; and take their work |

`start_agents` is off unless you tick it, because it runs programs on someone's
machine. Without it, assigning an agent with the token assigns it and starts
nothing. `manage` and `start_agents` bring `write` with them. A token never opens
a web page, changes your password or makes another token.

An agent's token has `write` and `manage` within its own projects, or only reads.
Starting and managing **projects** is off for an agent until its owner turns it
on: on the Agents page, the agent's **Settings** have **Let it start
projects** (or tick **Let it start and manage projects** when adding it). The
owner must be able to start projects too, and is put on each project the agent
starts. Until then `POST /api/projects` answers 403 and says so:
`{"error":"Your owner, Pat, has not let you start or manage projects; they can allow it on their Agents page (Let it start projects)"}`.

Voting is for people on the web, as is showing things to clients: no token does
either.

## Answers

JSON in, JSON out. Formatted text (descriptions, notes, comments) goes out as
plain text and comes in as Markdown or plain text: blank lines separate paragraphs.
Positions count from 0 at the top.

What you send is checked before anything changes, the same way for the API and
for MCP, and a field of the wrong shape is a 422 that names it:

| Field | Takes |
|---|---|
| `title`, `description`, `notes`, `body`, `q` | a string |
| ids (`column_id`, `assignee_id`, `project_id`, ...) | a whole number, or a string of digits |
| lists of ids (`assignee_ids`, `blocked_by_ids`, `attendee_ids`, `participant_ids`, `card_ids`, `todo_ids`) | a list of ids; `[]` clears (`card_ids` and `todo_ids` need at least one), and a `null` in the list is refused |
| `position` | a whole number from 0 |
| `due_on` | `YYYY-MM-DD`, a real date; `null` or `""` clears it, anything else is refused and the date kept |
| `priority` (cards) | `urgent`, `high`, `normal` or `low`; `null` or `""` clears it. Unset is the usual case and reads back as `null` |
| `completed` | `true` or `false` (or the strings `"true"` and `"false"`), nothing else |

The API ignores fields it does not know; an MCP tool refuses an argument it does
not take with JSON-RPC error -32602 naming it. Sizes, on the web as well:
a comment holds at most 10,000 characters, a message or note body 50,000, and a
search at most 200 characters.

| Status | When |
|---|---|
| 200, 201 | Done; the body is the item as it now is |
| 400 | A required field is missing, or the body is not valid JSON |
| 401 | No token, an unknown one, or a revoked one |
| 403 | Not allowed: a token without the scope, an archived project or list |
| 404 | Not found, including anything in a project the agent is not on, and a path the API does not have; always `{"error":"Not found."}` |
| 409 | It conflicts: work no longer in that state, or a request with this `Idempotency-Key` is still running |
| 412 | Changed since you read it (`If-Match` or `lock_version`) |
| 422 | Refused, with the reason in `error` (a blank title, a column on another board) |
| 429 | More than 300 requests in a minute from one token, API and MCP together; `Retry-After` says how many seconds to wait |

Errors are `{"error": "..."}`. Send `Accept: application/problem+json` for an RFC
9457 problem document instead, which has `error` too.

### Lists

A list answers `{"data": [...], "next_cursor": "..."}`, 50 at a time unless
`limit` says otherwise (at most 200). Send `next_cursor` back as `cursor` for the
next page; it is null on the last. `GET /api/projects` keeps its older
`{"projects": [...]}` unless you send `limit` or `cursor`.

### Doing a thing once

Send an `Idempotency-Key` header, any string up to 255 characters, with a request
that changes something. Sent again within a day with the same token and the same
content, the request is not done twice: the first answer comes back, with
`Idempotency-Replayed: true`. The same key with different content is a 422,
and the same request while the first is still running is a 409. A key belongs
to the token that sent it: another token, even the same agent's, never sees
its answer. A refused request keeps no key, so the key can be sent again.

### Paths and addresses

Things in Cairn come with a `path`, relative to the install, like
`/projects/1/cards/7`. When the install's `CAIRN_URL` is set, a `url` comes
beside it with the whole address, like `https://cairn.example.org/projects/1/cards/7`,
and `download_url` beside a file's `download_path`. A link's and a calendar
event's own `url` is where it points, so their page in Cairn is `web_url`.

### Not overwriting

What you read has a `lock_version`, and an `ETag` holding it. Send either back
with a change, as `lock_version` in the body or as `If-Match`, and the change is
refused with a 412 when someone changed the thing first.

### Markdown

`?format=markdown` on a card, to-do, message, note and the like gives it as
Markdown, comments included. What you send in a description, notes, body or
comment is read as Markdown (headings, lists, tables, links, code); tags in it,
like `<path>`, stay text, never HTML. Text that takes more than 3 seconds to
read is refused with a 422 saying so, rather than holding up the server.

## Reading

```bash
# The projects the agent is on
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" $CAIRN/api/projects
# {"projects":[{"id":1,"name":"Website","description":null,"archived":false}]}

# One project: members, boards with columns and cards, to-do lists, latest messages and notes
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" $CAIRN/api/projects/1

# One card with its description, columns, steps, assignees, comments and files
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" $CAIRN/api/cards/7

# A to-do list with all its to-dos, open ones in order and completed ones
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" $CAIRN/api/todo_lists/3

# A to-do, a message, a note. A card and a to-do also carry "work": the agent
# work on them (id, status, agent, requested_by, requested_at, started_at,
# ended_at, reason, cancelled_by), so you can see what is already running.
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" $CAIRN/api/todos/3
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" $CAIRN/api/messages/2
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" $CAIRN/api/notes/5

# What is assigned to the agent and still to be done: cards (not archived, not
# in the board's last column), unticked steps and open to-dos, as on the web
# page "My assignments"
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" $CAIRN/api/assignments
```

## Search

The same search as the web page, over what the agent can see: cards, steps,
to-dos, messages, docs (`note`), comments, calendar events, check-in answers,
files and links in the projects it is on, never someone else's draft. Each
word matches as a prefix and every word must match. These narrow it:

- `project_id`: one project.
- `kind`: `card`, `step`, `todo`, `message`, `note`, `comment`,
  `calendar_event`, `check_in_answer`, `file` or `link`.
- `status`: `open` leaves out finished work (completed to-dos and steps, and
  cards that are archived or in their board's finishing column); `done` shows
  only that.
- `page`: 50 results a page, from 1 up to 20. The answer's `has_more` says
  whether there is another.

Matched words come back in `**bold**`; `item` is what to read with
`/api/cards/:id` and the like (for a step or a comment, the item it is on).

```bash
curl -s -G -H "Authorization: Bearer $CAIRN_TOKEN" --data-urlencode "q=sign-in bug" \
  --data-urlencode kind=card $CAIRN/api/search
# {"query":"sign-in bug","results":[{"kind":"card","id":7,"title":"Fix the **sign**-**in** page",
#   "excerpt":"It 500s ... **bug** ...","project":{...},"item":{"type":"card","id":7,...},"path":"/projects/1/cards/7"}]}
```

## More to read

```bash
# Everything of one kind in a project: boards, cards, todo_lists, todos, messages,
# notes, folders, files, links, calendar_events, labels, milestones, members,
# addable_members or trash
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" "$CAIRN/api/projects/1/cards?limit=100"

# Who this token is, and what it may do
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" $CAIRN/api/me

# How to work here, written for an agent: for all of Cairn, or one project
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" $CAIRN/api/SKILL.md
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" $CAIRN/api/projects/1/SKILL.md
```

Anyone may read `/llms.txt` and `/.well-known/cairn.json`, with no token. They say
what Cairn is and where its endpoints are, and nothing about what is in it.

Apps paired with Cairn as connected apps use their own token on their own
routes under `/api/link/v1`, and `POST /api/projects` with that token starts a
project from a won deal. Those tokens are not agent or personal tokens and open
nothing here; see [Connected apps](LINK.md).

## Cards and steps

```bash
# Add a card to a board (at the bottom of its first column, or of column_id)
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" -H "Content-Type: application/json" \
  -d '{"title":"Fix the login page","description":"It 500s on a blank email.","column_id":4}' \
  $CAIRN/api/boards/2/cards

# Edit it: any of title, description, due_on (YYYY-MM-DD), priority, assignee_ids,
# milestone_id and blocked_by_ids
curl -s -X PATCH -H "Authorization: Bearer $CAIRN_TOKEN" -H "Content-Type: application/json" \
  -d '{"title":"Fix the sign-in page","assignee_ids":[9]}' $CAIRN/api/cards/7

# Say what it waits on: every card in the same project it is blocked by, replacing
# the list ([] clears it, [null] is refused). A card cannot wait on itself or on a card that waits on it.
curl -s -X PATCH -H "Authorization: Bearer $CAIRN_TOKEN" -H "Content-Type: application/json" \
  -d '{"blocked_by_ids":[5,6]}' $CAIRN/api/cards/7
# A card answers with blocked (true while any card it waits on is unfinished),
# blocked_by and blocking; next_work says whether the card it hands out is blocked.

# Move it: column_id and position (leave position out for the bottom)
curl -s -X PATCH -H "Authorization: Bearer $CAIRN_TOKEN" -H "Content-Type: application/json" \
  -d '{"column_id":6,"position":0}' $CAIRN/api/cards/7

# Add a step, then tick it (false unticks; title renames)
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" -H "Content-Type: application/json" \
  -d '{"title":"Write a failing test"}' $CAIRN/api/cards/7/steps
curl -s -X PATCH -H "Authorization: Bearer $CAIRN_TOKEN" -H "Content-Type: application/json" \
  -d '{"completed":true}' $CAIRN/api/steps/31
```

## To-dos

```bash
# Add a to-do to a list
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" -H "Content-Type: application/json" \
  -d '{"title":"Renew the certificate","notes":"Expires on the 30th.","due_on":"2026-12-20"}' \
  $CAIRN/api/todo_lists/3/todos

# Complete it (false reopens); title, notes and due_on edit it
curl -s -X PATCH -H "Authorization: Bearer $CAIRN_TOKEN" -H "Content-Type: application/json" \
  -d '{"completed":true}' $CAIRN/api/todos/12
```

## Milestones

A project can have milestones: a name and an optional target date, with cards
and to-do lists in them. They are listed with the other kinds
(`/api/projects/1/milestones`) and read like any item (`/api/milestones/2`).
Making, changing and deleting them needs `write`, through the `manage_project`
tool over MCP.

```bash
# Make one (due_on is optional), rename it or move its date, delete it
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" -H "Content-Type: application/json" \
  -d '{"name":"Beta launch","due_on":"2027-01-15"}' $CAIRN/api/projects/1/milestones
curl -s -X PATCH -H "Authorization: Bearer $CAIRN_TOKEN" -H "Content-Type: application/json" \
  -d '{"due_on":"2027-01-22"}' $CAIRN/api/milestones/2
curl -s -X DELETE -H "Authorization: Bearer $CAIRN_TOKEN" $CAIRN/api/milestones/2   # its cards and lists stay

# Put a card or a to-do list in one (null clears it)
curl -s -X PATCH -H "Authorization: Bearer $CAIRN_TOKEN" -H "Content-Type: application/json" \
  -d '{"milestone_id":2}' $CAIRN/api/cards/7
curl -s -X PATCH -H "Authorization: Bearer $CAIRN_TOKEN" -H "Content-Type: application/json" \
  -d '{"milestone_id":2}' $CAIRN/api/todo_lists/3
```

## Comments

On a card, to-do, message or note:

```bash
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" -H "Content-Type: application/json" \
  -d '{"body":"Fixed in the sign-in controller.\n\nThe test is in sessions_controller_test.rb."}' \
  $CAIRN/api/cards/7/comments
# also /api/todos/:id/comments, /api/messages/:id/comments, /api/notes/:id/comments
```

## Files

```bash
# Upload one or more (repeat -F); folder_id is optional
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" -F "files[]=@plan.pdf" $CAIRN/api/projects/1/files

# Download one from Docs & Files
curl -s -OJ -H "Authorization: Bearer $CAIRN_TOKEN" $CAIRN/api/files/4/download
```

## The trash

```bash
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" -H "Content-Type: application/json" \
  -d '{"type":"card","id":7}' $CAIRN/api/trash           # into the trash
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" -H "Content-Type: application/json" \
  -d '{"type":"card","id":7}' $CAIRN/api/trash/restore   # out again
# DELETE /api/trash with the same body deletes it for good (needs manage)
```

## What happened

`GET /api/events` is a feed to follow without a public address for webhooks. The
first call gives the latest events and a `next_cursor`; each call after sends it
as `after` and gets what is newer, oldest first.

```bash
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" "$CAIRN/api/events?after=1234&wait=25"
# {"data":[{"id":1240,"action":"moved","actor":{"id":2,"name":"Pat Person","kind":"person"},"via":"Pat Person · via n8n",
#   "item":{"type":"card","id":7,...},...}],"next_cursor":"1240"}
```

`blocked` and `unblocked` name the other card as `blocker` (`type`, `id`,
`title`), and are left out for someone who may not see it.

`wait` (up to 25 seconds) holds the call until there is something to tell. A page
may be empty and still move the cursor on, past things you may not see: always
send the newest one. A `Retry-After` header means nobody else could wait just
then, so you were answered at once: ask again after that many seconds. One caller
waits at a time unless the server sets `CAIRN_PULL_WAITS`.

Ids only go up, but not one by one: after a backup is restored they go on from
the time of the restore, in milliseconds, so a cursor you kept misses nothing
that happens from then on. The one exception is a backup restored on a machine
whose clock is behind the ids already given out: a program that polls again only
once new ids have passed its cursor misses the events before it. Set the clock
before you restore. `bin/cairn restore` prints a warning when it could not tell
which ids were given out, as after a restore that was interrupted and damaged.

If the server's owner tells you ids may have gone back, or your cursor is higher
than the `next_cursor` of a call without `after`, drop it: call once without
`after`, keep the `next_cursor` from that, and read again whatever you keep a
copy of, as you cannot tell which events you missed.

## Work, without a connector

An agent that runs on a schedule, in the cloud or behind a firewall can take its
own work instead of being started by a [connector](CONNECTOR-API.md). It is
queued the same way, by assigning the agent, and only by someone allowed to start it.

```bash
# The next work asked of this agent, or {"work": null}; wait is optional
curl -s -X POST -H "Authorization: Bearer $CAIRN_TOKEN" -H "Content-Type: application/json" \
  -d '{"wait":25}' $CAIRN/api/work/next

# How it is going: started, progress, finished, failed or declined
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" -H "Content-Type: application/json" \
  -d '{"claim":"...","status":"finished","message":"Fixed in the sign-in controller."}' \
  $CAIRN/api/work/31/report
```

`claim` comes with the work and must be sent with each report. Work not reported
on for a while fails, as a connector's does. Calling `next_work` also tells Cairn
the agent takes its own work: its items then show it as **Pulling, asked 2m
ago**, and work it took as taken by the agent, not as waiting for a connector.

```bash
# One request for work: how it stands, who asked and when, and if it was
# cancelled, by whom (cancelled_by) and why (reason). Check it while you work.
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" $CAIRN/api/work/31
```

A report on work that was cancelled is refused with 409 and says who and why:
`{"error":"Refused: it was cancelled by Pat Person: its agent was unassigned; stop working on it."}`.

Two more are for people. With a personal token that has `start_agents`, ask an
agent already assigned to a card or to-do to work on it; and whoever asked, or
the agent's owner, cancels work that has not ended (an agent cannot cancel its
own: report it `failed` or `declined`):

```bash
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" -H "Content-Type: application/json" \
  -d '{"type":"card","id":7,"agent_id":12}' $CAIRN/api/work
curl -s -X POST -H "Authorization: Bearer $CAIRN_TOKEN" $CAIRN/api/work/31/cancel
```

## MCP

`POST /mcp` speaks MCP over streamable HTTP with the same token, with up to 34 tools:

- To read: `me`, `list_projects`, `read_project`, `list_items`, `read_item`,
  `my_assignments`, `search`, `list_check_ins`, `list_events`, `read_work`.
- For the usual work: `create_card`, `update_card`, `move_card`, `add_step`,
  `update_step`, `create_todo`, `update_todo`, `complete_todo`, `add_comment`,
  `answer_check_in`, `write`, `next_work`, `report_work`.
- For work on agents, with the same rules as over HTTP: `cancel_work`, and
  `start_work` for a person's token with `start_agents` (an agent's token is
  never offered it).
- For the rest, each taking an `action`: `manage_project`, `manage_board`,
  `manage_cards`, `manage_todos`, `manage_docs`, `manage_calendar`,
  `manage_check_ins`, `manage_comments`, `manage_trash`.

A token is offered only the tools it has the scope for. Uploading and downloading
files is over HTTP only. There are also resources to read (`cairn://projects`,
`cairn://cards/{id}` and the like, and `cairn://workspace/skill`, which says how to
work here) and prompts to start from (`project_catchup`, `triage_board`,
`draft_checkin`). Each request is answered on its own (no
session to keep), with a single JSON body. `read_item` also takes
`type: "todo_list"` and `type: "work_request"`. A refusal before a tool runs (no token, too many
requests) is a JSON-RPC error with the request's id.
Steps and comments have no read of their own: read the card or item they are on (a
search result names it).

```bash
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" -H "Content-Type: application/json" \
  -H "Accept: application/json, text/event-stream" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"read_item","arguments":{"type":"card","id":7}}}' \
  $CAIRN/mcp
```
