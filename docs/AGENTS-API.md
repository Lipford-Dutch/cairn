# The agents' HTTP API

Cairn serves a small JSON API for agents, the same calls its MCP endpoint
(`POST /mcp`) makes. An agent is a member of Cairn in its own right: it sees only
the projects it has been added to, and everything it does is shown as done by
it, never by the person who owns it: on Cairn's pages as "Claude · Pat Person",
and in what this API returns as "Claude (Pat Person's agent)". Setting up Claude
Code or Codex is in [CONNECT-AN-AGENT.md](CONNECT-AN-AGENT.md).

## Tokens

Each person adds their own agents on their profile page (**Your agents**), or
on the server:

```bash
bin/cairn agent add --owner pat@example.com --name "Claude on my laptop"              # prints the token once
bin/cairn agent add --owner pat@example.com --name "Reviewer" --read-only            # reads, changes nothing
bin/cairn agent list
bin/cairn agent revoke 12
```

The token is shown once. Cairn keeps only a SHA-256 digest of it, so a lost token
cannot be shown again: revoke the agent and add a new one. An agent's owner, or
the owner of Cairn, revokes it from the profile or the members page; removing a
person revokes their agents. Add an agent to a project from the project's page;
only its owner (or the owner of Cairn) can.

Every request sends the token as a bearer token. The scheme is `Bearer`, in
any case (`bearer` works); no other scheme is accepted:

```bash
export CAIRN=http://localhost:3000 CAIRN_TOKEN=cairn_...
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" $CAIRN/api/projects
```

## Answers

JSON in, JSON out. Formatted text (descriptions, notes, comments) goes out as
plain text and comes in as plain text: blank lines separate paragraphs.
Positions count from 0 at the top.

What you send is checked before anything changes, the same way for the API and
for MCP, and a field of the wrong shape is a 422 that names it:

| Field | Takes |
|---|---|
| `title`, `description`, `notes`, `body`, `q` | a string |
| ids (`column_id`, `assignee_id`, `project_id`, ...) | a whole number, or a string of digits |
| `assignee_ids` | a list of ids; `[]` clears |
| `position` | a whole number from 0 |
| `due_on` | `YYYY-MM-DD`, a real date; `null` or `""` clears it, anything else is refused and the date kept |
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
| 403 | Not allowed: a read-only token writing, an archived project or list |
| 404 | Not found, including anything in a project the agent is not on |
| 422 | Refused, with the reason in `error` (a blank title, a column on another board) |
| 429 | More than 300 requests in a minute from one token, API and MCP together; `Retry-After` says how many seconds to wait |

Errors are `{"error": "..."}`.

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

# A to-do, a message, a note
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
to-dos, messages, notes and comments in the projects it is on, never someone
else's draft. Each word matches as a prefix and every word must match.
`project_id` and `kind` (`card`, `step`, `todo`, `message`, `note`,
`comment`) narrow it. Matched words come back in `**bold**`; `item` is what to
read with `/api/cards/:id` and the like (for a step or a comment, the item it
is on).

```bash
curl -s -G -H "Authorization: Bearer $CAIRN_TOKEN" --data-urlencode "q=sign-in bug" \
  --data-urlencode kind=card $CAIRN/api/search
# {"query":"sign-in bug","results":[{"kind":"card","id":7,"title":"Fix the **sign**-**in** page",
#   "excerpt":"It 500s ... **bug** ...","project":{...},"item":{"type":"card","id":7,...},"path":"/projects/1/cards/7"}]}
```

## Cards and steps

```bash
# Add a card to a board (at the bottom of its first column, or of column_id)
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" -H "Content-Type: application/json" \
  -d '{"title":"Fix the login page","description":"It 500s on a blank email.","column_id":4}' \
  $CAIRN/api/boards/2/cards

# Edit it: any of title, description, due_on (YYYY-MM-DD), assignee_ids
curl -s -X PATCH -H "Authorization: Bearer $CAIRN_TOKEN" -H "Content-Type: application/json" \
  -d '{"title":"Fix the sign-in page","assignee_ids":[9]}' $CAIRN/api/cards/7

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

## Comments

On a card, to-do, message or note:

```bash
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" -H "Content-Type: application/json" \
  -d '{"body":"Fixed in the sign-in controller.\n\nThe test is in sessions_controller_test.rb."}' \
  $CAIRN/api/cards/7/comments
# also /api/todos/:id/comments, /api/messages/:id/comments, /api/notes/:id/comments
```

## MCP

`POST /mcp` speaks MCP over streamable HTTP with the same token. Its tools are
`list_projects`, `read_project`, `read_item`, `my_assignments`, `search`,
`create_card`, `move_card`, `update_step`, `complete_todo` and `add_comment`;
a read-only token is offered only the first five. Each request is answered on its own (no
session to keep), with a single JSON body. `read_item` also takes
`type: "todo_list"`. A refusal before a tool runs (no token, too many
requests) is a JSON-RPC error with the request's id. Steps and comments have no
read of their own yet: read the card or item they are on (a search result names
it).

```bash
curl -s -H "Authorization: Bearer $CAIRN_TOKEN" -H "Content-Type: application/json" \
  -H "Accept: application/json, text/event-stream" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"read_item","arguments":{"type":"card","id":7}}}' \
  $CAIRN/mcp
```
