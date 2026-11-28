# The connector API

A connector is a small program on a person's own machine that starts their
agents when someone asks them to work. pmb does not ship one: it serves this
API, and the connector from the techat repository speaks it, so one connector
serves both apps (techat's own rooms become a different `scope.kind`). This
page is the contract. Setting a connector up is in
[STARTING-AGENT-WORK.md](STARTING-AGENT-WORK.md).

pmb sends text and nothing else. The folder a scope maps to and the command
that starts a session come from the connector's own config; nothing in a
request is a command, a path on disk, a flag or an environment value.

## Auth

Every request carries `Authorization: Bearer <connector token>`. The scheme is
`Bearer` in any case; no other scheme is accepted.

- A connector token belongs to a person. They make and revoke their own on
  their profile (**Your connectors**). It is `pmbc_` and 43 base58 characters,
  shown once and stored only as a SHA-256 digest.
- It sees work only for the agents that person owns. Work for anyone else's
  agents is `404`.
- It is not an agent token: it is refused (`401`) by every other API route and
  by `/mcp`, and an agent token is refused (`401`) here.
- Each use marks the connector as checked in. While none of a person's
  connectors has checked in within the last 2 minutes, an item assigned to
  their agent says the request is waiting for a connector.
- At most 120 requests a minute per token; more is `429` with `Retry-After`.

## States

```
                     take (GET /work)          started              finished, exit 0
  assigned ──> queued ───────────────> queued ─────────> started ───────────────────> finished
                 ▲                    (handed out)          │   finished, exit ≠ 0
                 │   not started in 2 min, first time        └──────────────────────> failed
                 └────────────────────────┘
               not started in 2 min, second time ─────────────────────────────────> failed
               started and not finished in 12 hours ──────────────────────────────> failed
  queued or started ── the requester cancels, or the agent is unassigned ─────────> cancelled
  queued or started ── the agent is revoked ──────────────────────────────────────> failed
```

`queued`, `started`, `finished`, `failed` and `cancelled` are the only values
of `status`. A request handed to a connector stays `queued`, with
`handed_out: true`, until it is reported started; it is never handed to
another connector meanwhile. `finished`, `failed` and `cancelled` are final.

## The request

Every route answers with this one shape (or `204`, or an error):

```json
{
  "id": 41,
  "status": "queued",
  "agent": { "id": 7, "name": "Claude on my laptop" },
  "scope": { "kind": "project", "id": 3, "name": "Website" },
  "source": { "kind": "card", "id": 88, "title": "Fix the sign-in page",
              "url": "https://pmb.example.com/projects/3/cards/88" },
  "text": "Fix the sign-in page\n\nThe button does nothing on Safari.\n\nhttps://pmb.example.com/projects/3/cards/88",
  "requested_by": { "id": 2, "name": "Pat" },
  "requested_at": "2026-11-28T21:04:05Z",
  "handed_out": true,
  "started_at": null,
  "ended_at": null,
  "exit_status": null,
  "failure": null
}
```

| Field | What it is |
|---|---|
| `id` | The request's id, for the routes below |
| `status` | One of the five states |
| `agent` | The agent asked to work: its id and name as its owner gave it. The connector maps this to the agent tool it runs |
| `scope` | Where the work belongs, which the connector maps to a folder: in pmb always `{"kind": "project", "id": .., "name": ".."}` |
| `source` | The item: `kind` is `card` or `todo`, its `id`, its `title`, and `url`, the link back to it |
| `text` | What to give the session: the item's title, its description (a to-do's notes) as plain text, and the link, separated by blank lines. The description is left out when empty. Nothing else from the item (steps, comments, assignees, dates, files) is ever in it |
| `requested_by` | Who assigned the agent (its owner, or a person the owner allows by name) |
| `requested_at` | When, ISO 8601 |
| `handed_out` | Whether a connector has taken it |
| `started_at`, `ended_at` | When it was reported started, and when it reached a final state; `null` until then |
| `exit_status` | The whole number reported with `finished`; `null` until then, and for a request that failed or was cancelled without one |
| `failure` | Why it failed, in words (`"ended with exit status 2"`, `"no connector reported it started"`, `"did not finish within 12 hours"`, `"its agent was revoked"`); otherwise `null` |

`title` and `text` are what the item said when the agent was assigned; editing
the item afterwards does not change them.

## Routes

### `GET /api/connector/work?wait=<seconds>`

The next request for this person's agents, oldest first, handed to this caller
alone.

- `200` with the request, which is now `handed_out`.
- `204` with no body when none came within `wait` seconds.
- `wait` is a whole number from 0, default 0, capped at 25. The server polls its
  database once a second until work arrives or the time is up.
- Each server process lets only so many connectors wait at once (see "Limits").
  When every waiting place is taken, it looks once and answers `204` with
  `Retry-After: 5`.
- `422` for a `wait` that is not a whole number from 0.

Handing a request out is one conditional database update, so two connectors
asking at once never get the same one.

### `POST /api/connector/work/:id/started`

The session began. No body.

- `200` with the request, now `started`.
- `409` when the request is not queued and handed out: it was cancelled, or it
  already started, or it was never taken. The body is
  `{"error": "...", "work": <the request as it stands>}`. Do not start a session.

Report started within 2 minutes of taking a request. Later, the request goes
back to the queue (once; the second time it fails), and a `started` sent after
that is `409`.

### `POST /api/connector/work/:id/finished`

The session ended. Body: `{"exit_status": <whole number>}`.

- `200` with the request: `finished` when `exit_status` is 0, `failed` for
  anything else.
- `409` when the request is not `started` (for one cancelled while it ran:
  `work.status` is `cancelled`; the cancel stands).
- `422` when `exit_status` is missing or not a whole number.

### `GET /api/connector/work/:id`

The request as it stands, so a connector running a session can see a cancel
(`status` is `cancelled`) and stop it. `200`.

### Errors

Errors are JSON, `{"error": "..."}`:

| Status | When |
|---|---|
| 400 | The body is not valid JSON |
| 401 | No connector token, or one that is unknown or revoked, or whose person was removed; an agent token |
| 404 | No such request, or one for an agent this person does not own |
| 409 | A report the request's state does not allow, with `work` |
| 422 | A field of the wrong shape, named in the message |
| 429 | Over 120 requests a minute for this token; see `Retry-After` |

## A connector's loop

1. `GET /api/connector/work?wait=25`. On `204`, wait for `Retry-After` if it is
   there, and ask again.
2. On `200`, look up `scope` and `agent` in the local config. With no mapping,
   start nothing (pmb fails the request after 2 minutes twice over; a later
   connector version may report it).
3. `POST .../started`. On `409`, drop it.
4. Run the session with `text` as its prompt, in the mapped folder, with the
   configured command. While it runs, `GET .../:id` now and then; on
   `cancelled`, stop the session.
5. `POST .../finished` with the exit status.

## A worked session

```bash
export PMB=http://localhost:3000 CONNECTOR=pmbc_...

$ curl -s -H "Authorization: Bearer $CONNECTOR" "$PMB/api/connector/work?wait=25"
{"id":41,"status":"queued","agent":{"id":7,"name":"Claude on my laptop"},
 "scope":{"kind":"project","id":3,"name":"Website"},
 "source":{"kind":"card","id":88,"title":"Fix the sign-in page","url":"http://localhost:3000/projects/3/cards/88"},
 "text":"Fix the sign-in page\n\nThe button does nothing on Safari.\n\nhttp://localhost:3000/projects/3/cards/88",
 "requested_by":{"id":2,"name":"Pat"},"requested_at":"2026-11-28T21:04:05Z","handed_out":true,
 "started_at":null,"ended_at":null,"exit_status":null,"failure":null}

$ curl -s -o /dev/null -w '%{http_code}\n' -H "Authorization: Bearer $CONNECTOR" "$PMB/api/connector/work?wait=0"
204

$ curl -s -X POST -H "Authorization: Bearer $CONNECTOR" "$PMB/api/connector/work/41/started"
{"id":41,"status":"started",...,"started_at":"2026-11-28T21:04:07Z",...}

$ curl -s -H "Authorization: Bearer $CONNECTOR" "$PMB/api/connector/work/41"
{"id":41,"status":"started",...}

$ curl -s -X POST -H "Authorization: Bearer $CONNECTOR" -H 'Content-Type: application/json' \
    -d '{"exit_status":0}' "$PMB/api/connector/work/41/finished"
{"id":41,"status":"finished",...,"ended_at":"2026-11-28T21:19:42Z","exit_status":0,"failure":null}
```

`scripts/accept.sh` runs this session against a live server.

## Limits

- `wait` is at most 25 seconds; the server polls once a second and holds no
  database connection while it sleeps.
- A waiting connector holds one Puma thread. Each server process lets
  `PMB_CONNECTOR_WAITS` connectors wait at once, by default
  `RAILS_MAX_THREADS` less one: with the default 3 threads, 2 waiting
  connectors, leaving a thread for pages. Others get an immediate `204` with
  `Retry-After: 5`.
- Not started within 2 minutes of being taken: back to the queue once, then
  failed. Started and not finished within 12 hours: failed.
