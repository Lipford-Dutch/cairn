# The connector API

A connector is a small program on a person's own machine that starts their
agents when someone asks them to work. Cairn does not ship one: it serves this
API, and the connector from the techat repository speaks it, so one connector
serves both apps (techat's own rooms become a different `scope.kind`). This
page is the contract. Setting a connector up is in
[STARTING-AGENT-WORK.md](STARTING-AGENT-WORK.md).

Cairn sends text and nothing else. The folder a scope maps to and the command
that starts a session come from the connector's own config; nothing in a
request is a command, a path on disk, a flag or an environment value.

## Auth

Every request carries `Authorization: Bearer <connector token>`. The scheme is
`Bearer` in any case; no other scheme is accepted.

- A connector token belongs to a person. They make and revoke their own on
  their profile (**Your connectors**). It is `cairnc_` and 43 base58 characters,
  shown once and stored only as a SHA-256 digest.
- It sees work only for the agents that person owns. Work for anyone else's
  agents is `404`.
- It is not an agent token: it is refused (`401`) by every other API route and
  by `/mcp`, and an agent token is refused (`401`) here.
- Every authenticated connector API call updates the connector's check-in and
  live presence (`last_seen_at`), so long-running sessions stay marked online.
  Send `X-Connector-Machine: <name>` (preferred; falls back to `X-Cairn-Machine`
  and `?machine=`) to report the machine name shown in the Agent Command Center.
  While none of a person's connectors has checked in within the last 2 minutes,
  an item assigned to their agent says the request is waiting for a connector.
- At most 600 requests a minute per token, across all connector routes; more is
  `429` with `Retry-After: 60`.
- Request bodies are capped at 64 KB; larger bodies receive `413`.

## States

```
                   take (GET /work)             started + claim            finished + claim, exit 0
 assigned ─> queued ────────────────> queued ─────────────────> started ──────────────────────────> finished
               ▲                    (handed out,                   │   finished + claim, exit ≠ 0
               │                     with a claim)                 └──────────────────────────────> failed
               │   not started in 2 min, first time: the claim stops working
               └────────────────────────┘
             not started in 2 min, second time ──────────────────────────────────────────────────> failed
             started and not finished in 12 hours ───────────────────────────────────────────────> failed
 queued or started ─ cancelled by whoever asked or the agent's owner, or the agent unassigned ──> cancelled
 queued or started ─ access lost (see below), or the item deleted ───────────────────────────────> cancelled
```

`queued`, `started`, `finished`, `failed` and `cancelled` are the only values
of `status`. A request handed to a connector stays `queued`, with
`handed_out: true`, until it is reported started; it is never handed to
another connector meanwhile. `finished`, `failed` and `cancelled` are final.

**Access lost.** Work stops (`cancelled`, with `reason`) as soon as any of
these happens, and Cairn checks them again whenever it hands a request out and on
every request a connector makes about one, so it never sends a request that
should have stopped and a running session always reads `cancelled`:

| `reason` | When |
|---|---|
| `its agent was revoked` | The agent was revoked, or its owner left Cairn |
| `its agent is no longer on the project` | The agent, or its owner, was taken off the project |
| `its agent can no longer change it` | The agent can see the item but not change it |
| `its project was archived` | The project was archived |
| `its card was archived` | The card was archived |
| `its to-do list was archived` | The to-do's list was archived |
| `whoever asked was removed` | The person who assigned the agent was removed from Cairn |
| `whoever asked can no longer see its item` | They were taken off the project |
| `whoever asked may no longer start its agent` | The agent's owner took them off its allow-list |
| `its item was deleted` | The card or to-do was deleted; the request is kept so a connector reads `cancelled`, not `404` |
| `its agent was unassigned` | Someone took the agent off the item |

A request cancelled by a person has `reason: null`.

## The request

Every route answers with this one shape (or `204`, or an error):

```json
{
  "id": 41,
  "status": "queued",
  "agent": { "id": 7, "name": "Claude on my laptop" },
  "scope": { "kind": "project", "id": 3, "name": "Website" },
  "source": { "kind": "card", "id": 88, "title": "Fix the sign-in page",
              "url": "https://cairn.example.com/projects/3/cards/88" },
  "text": "Fix the sign-in page\n\nThe button does nothing on Safari.\n\nhttps://cairn.example.com/projects/3/cards/88",
  "requested_by": { "id": 2, "name": "Pat" },
  "requested_at": "2026-11-28T21:04:05Z",
  "handed_out": true,
  "started_at": null,
  "ended_at": null,
  "exit_status": null,
  "reason": null,
  "cancelled_by": null,
  "claim": "4fT9qWm2Zr8KbXc1Hs7Lp3Ad"
}
```

| Field | What it is |
|---|---|
| `id` | The request's id, for the routes below |
| `status` | One of the five states |
| `agent` | The agent asked to work: its id and name as its owner gave it. The connector maps this to the agent tool it runs |
| `scope` | Where the work belongs, which the connector maps to a folder: in Cairn always `{"kind": "project", "id": .., "name": ".."}` |
| `source` | The item: `kind` is `card` or `todo`, its `id`, its `title`, and `url`, the link back to it |
| `text` | What to give the session: the item's title, its description (a to-do's notes) as plain text, and the link, separated by blank lines. The description is left out when empty. Files in the description are left out entirely, name and caption included; a mention reads `@Name`. Nothing else from the item (steps, comments, assignees, dates, files) is ever in it |
| `requested_by` | Who assigned or started the agent (its owner, or a person the owner allows by name) |
| `requested_at` | When, ISO 8601 |
| `handed_out` | Whether a connector holds it now |
| `started_at`, `ended_at` | When it was reported started, and when it reached a final state; `null` until then |
| `exit_status` | The whole number reported with `finished`; `null` until then, and for a request that failed or was cancelled without one |
| `reason` | Why it failed or was cancelled, in words: `"ended with exit status 2"` (or plain-English reasons for exit codes `125`, `126`, `127`), `"no connector reported it started"`, `"did not finish within 12 hours"`, a declined reason, or one of the access reasons above; otherwise `null` |
| `cancelled_by` | Who cancelled it, `{"id": .., "name": ".."}`, when a person did; otherwise `null` |
| `claim` | **Only in the answer to the take that handed it out.** A fresh random value for this hand-out, sent back with `started` and `finished` |

`title` and `text` are what the item said when the agent was asked; editing
the item afterwards does not change them.

## Routes

`:id` is digits only, with no format suffix: `/work/1.0` or `/work/1.json` is
`404`, never request 1.

### `GET /api/connector/work?wait=<seconds>`

The next request for this person's agents, oldest first, handed to this caller
alone.

- `200` with the request, now `handed_out`, and its `claim`.
- `204` with no body when none came within `wait` seconds.
- `wait` is a whole number from 0, default 0. Any larger value, of any size, is
  taken as 25. The server polls its database once a second until work arrives
  or the time is up.
- Each server process lets only so many connectors wait at once (see "Limits").
  When every waiting place is taken, it looks once and answers `204` with
  `Retry-After: 5`.
- `422` for a `wait` that is not a whole number from 0
  (`"wait must be a whole number."`, `"wait must be 0 or more."`).

Handing a request out is one conditional database update, so two connectors
asking at once never get the same one.

### `POST /api/connector/work/:id/started`

The session began. Body: `{"claim": "<the claim from the take>"}`.

- `200` with the request, now `started`.
- `409` when the request is not queued and handed out (it was cancelled, or
  already started, or never taken), or when the claim is not the current one:
  the hand-out expired and the request went back to the queue, perhaps to
  another connector. The body is `{"error": "...", "work": <the request as it
  stands>}`. Do not start a session.
- `422` when `claim` is missing or not text.

Report started within 2 minutes of taking a request. Later, the request goes
back to the queue (once; the second time it fails) and that claim stops
working.

### `POST /api/connector/work/:id/finished`

The session ended. Body: `{"claim": "<the claim>", "exit_status": <whole number>}`.

- `200` with the request: `finished` when `exit_status` is 0, `failed` for
  anything else. Exit codes `125`, `126`, and `127` map to plain-English
  reasons (failed to start, not executable, command not found).
- `409` when the request is not `started` (for one cancelled while it ran,
  `work.status` is `cancelled` and the cancel stands), or the claim is not the
  current one.
- `422` when `claim` is missing or not text, or `exit_status` is missing or not
  a JSON whole number that fits in 32 bits. A string such as `"0"` is refused.

### `POST /api/connector/work/:id/declined`

The connector cannot run a handed-out request (for example, no folder mapping
or unconfigured agent). Body: `{"claim": "<the claim>", "reason": "no_mapping"}`.

- `reason` is optional. Known codes `no_mapping`, `agent_not_configured`, and
  `busy` map to plain-English reasons; any other text is stored as given (up to
  200 characters).
- `200` with the request, now `failed`, recording a `work_failed` event and
  notifying the requester.
- `409` when the request is not queued and handed out, or the claim does not
  match.
- `422` when `claim` is missing or not text.

### `POST /api/connector/work/:id/progress`

Streams a live progress line for a running request into the Agent Command
Center. Body: `{"claim": "<the claim>", "message": "Running tests", "kind": "info"}`.

- `kind` is optional (`info`, `tool`, `error`; default `info`).
- `201` with the created log entry.
- `409` when the request is not `started`, or the claim does not match.
- `422` when `claim` or `message` is missing or blank, or `kind` is unknown.

### `GET /api/connector/work/:id`

The request as it stands, so a connector running a session can see a cancel
(`status` is `cancelled`) and stop it. `200`. It never carries the claim.

### Errors

Errors are JSON, `{"error": "..."}`. A `422` names the field as it is sent,
for example `"exit_status must be a whole number."` or `"claim is required."`.

| Status | When |
|---|---|
| 400 | The body is not valid JSON |
| 401 | No connector token, or one that is unknown or revoked, or whose person was removed; an agent token |
| 404 | No such request, one for an agent this person does not own, or an id that is not digits |
| 409 | A report the request's state or claim does not allow, with `work` |
| 413 | The request body exceeds 64 KB |
| 422 | A field of the wrong shape, named in the message |
| 429 | Over 600 requests a minute for this token; see `Retry-After` |

## A connector's loop

1. `GET /api/connector/work?wait=25`. On `204`, wait for `Retry-After` if it is
   there, and ask again.
2. On `200`, keep the `claim`, and look up `scope` and `agent` in the local
   config. With no mapping, report `POST .../declined` with `reason: "no_mapping"`
   (or `agent_not_configured` / `busy`).
3. `POST .../started` with the claim. On `409`, drop it.
4. Run the session with `text` as its prompt, in the mapped folder, with the
   configured command. While it runs, `GET .../:id` now and then; on
   `cancelled`, stop the session.
5. `POST .../finished` with the claim and the exit status.

## A worked session

```bash
export CAIRN=http://localhost:3000 CONNECTOR=cairnc_...

$ curl -s -H "Authorization: Bearer $CONNECTOR" "$CAIRN/api/connector/work?wait=25"
{"id":41,"status":"queued","agent":{"id":7,"name":"Claude on my laptop"},
 "scope":{"kind":"project","id":3,"name":"Website"},
 "source":{"kind":"card","id":88,"title":"Fix the sign-in page","url":"http://localhost:3000/projects/3/cards/88"},
 "text":"Fix the sign-in page\n\nThe button does nothing on Safari.\n\nhttp://localhost:3000/projects/3/cards/88",
 "requested_by":{"id":2,"name":"Pat"},"requested_at":"2026-11-28T21:04:05Z","handed_out":true,
 "started_at":null,"ended_at":null,"exit_status":null,"reason":null,"claim":"4fT9qWm2Zr8KbXc1Hs7Lp3Ad"}

$ curl -s -o /dev/null -w '%{http_code}\n' -H "Authorization: Bearer $CONNECTOR" "$CAIRN/api/connector/work?wait=0"
204

$ curl -s -X POST -H "Authorization: Bearer $CONNECTOR" -H 'Content-Type: application/json' \
    -d '{"claim":"4fT9qWm2Zr8KbXc1Hs7Lp3Ad"}' "$CAIRN/api/connector/work/41/started"
{"id":41,"status":"started",...,"started_at":"2026-11-28T21:04:07Z",...}

$ curl -s -H "Authorization: Bearer $CONNECTOR" "$CAIRN/api/connector/work/41"
{"id":41,"status":"started",...}

$ curl -s -X POST -H "Authorization: Bearer $CONNECTOR" -H 'Content-Type: application/json' \
    -d '{"claim":"4fT9qWm2Zr8KbXc1Hs7Lp3Ad","exit_status":0}' "$CAIRN/api/connector/work/41/finished"
{"id":41,"status":"finished",...,"ended_at":"2026-11-28T21:19:42Z","exit_status":0,"reason":null}
```

`scripts/accept.sh` runs this session against a live server.

## Limits

- `wait` is at most 25 seconds; the server polls once a second and holds no
  database connection while it sleeps.
- A waiting connector holds one Puma thread. Each server process lets
  `CAIRN_CONNECTOR_WAITS` connectors wait at once, 2 by default and never
  more than `RAILS_MAX_THREADS` (5) less one, leaving threads for pages. Others get an immediate `204` with
  `Retry-After: 5`.
- Not started within 2 minutes of being taken: back to the queue once, then
  failed. Started and not finished within 12 hours: failed.
