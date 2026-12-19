# Connected apps (Link v1)

Cairn can pair with another app you run, such as a CRM, so each shows the
other's records and hears what happens to them. The two apps speak Link v1, a
small HTTP and JSON protocol whose contract lives in the `link-protocol`
repository (`SPEC.md`, JSON Schemas and fixtures). Cairn keeps a copy of the
schemas in `config/link_v1/schemas` and of the fixtures and signing vectors in
`test/fixtures/files/link_v1`, both from commit `416d2b4`.

Link is opt-in. Until the owner pairs an app, nothing of it shows: no menu
item, no panel, no badge, and no mention of any other app. Pairing is not
shared login, a shared database or a sync engine; each app keeps its own
data, secrets and sign-in.

## Pairing

Only the install's owner pairs apps, on **Admin → Connected apps**
(`/admin/connected_apps`). Either side can start:

- **Pair an app** makes a one-use code (`ldpair_…`) that works for ten minutes.
  Choose what the other app may do here, whether it may use private addresses
  (this machine, a home network or a tailnet), and which templates it may
  start projects from. Paste Cairn's address and the code into the other app.
- **Connect to an app** takes the other app's address (`https://host`, nothing
  after it) and the code its owner made, and what that app may do here.

Cairn reads the other app's `/.well-known/lipford-dutch.json`, sends its own
credentials with the code, keeps what comes back and confirms the connection.
Each side issues the credentials for its own inbound direction: a bearer token
(`ldlink_…`), which Cairn keeps only as a SHA-256 digest, and a Standard
Webhooks signing secret (`whsec_…`). Tokens and secrets Cairn must present or
check later are encrypted with a key derived from `SECRET_KEY_BASE`. None is
shown again or logged. A connection's token is its own kind: it is never an
agent's or a person's token, works on no other route, and can never start an
agent.

Every problem with a code (unknown, expired, used, voided after five failed
attempts) gets the same answer, so the pairing endpoint cannot be used to probe
for codes; it takes at most ten attempts a minute from one address.

## What a connected app may do

| Scope | Lets the other app |
|---|---|
| `previews:read` | Show a preview of a linked project, card or to-do list: title, status, progress, address and time, as plain text |
| `events:read` | Read the events of linked projects from the pull feed |
| `events:write` | Push its own events to Cairn |
| `projects:write` | Start a Cairn project when a person there clicks **Start project** on a won deal |

A connected app sees only projects linked to it: one it started, or one a
person linked to its records in that app (its `link.created` event tells
Cairn). A preview of anything else is the same `null` as
a record that does not exist.

## Events

Cairn tells a connected app, for each project linked to it:

| Event | When |
|---|---|
| `project.created` | A project was started from one of its records |
| `todo_list.completed` | The last open to-do on a list was completed (with the whole project's progress) |
| `hill_chart.milestone` | A list or board on the hill chart crossed 50 going downhill (`over_the_hill`) or reached 100 (`done`) |
| `project.archived`, `project.restored` | The project was archived or restored |

Each event is written to an outbox in the same transaction as the change, and
pushed as one signed POST (Standard Webhooks headers `webhook-id`,
`webhook-timestamp`, `webhook-signature: v1,…`) to an app that takes pushes. A
failed push is tried again after 1 minute, 5, 30, 2 hours, 6 and 12; three
dead pushes in a row pause the connection. Every app can also read the events
from `GET /api/link/v1/events?after=<cursor>`, kept for seven days.

Events carry plain text only: names, titles, statuses, progress, addresses and
times, and a person's display name, never an email, a note, a message body or
money.

Events from the other app are checked the same way in reverse (the timestamp
within five minutes, the signature over the body exactly as sent, the schema,
and the id, which is acted on once). They only refresh the chip on linked
projects or mirror a link a person made there. They never make a card, start an
agent or carry a CRM's content into Cairn.

## The project header

On a project linked to a record in a connected app, the project's team sees a
chip on the project's page: the record's title, its company, its status and
how old that is ("as of 3 minutes ago"), loaded after the page so a slow app
never holds it up. A project's clients never see it. A deal's value is never
part of it.

## Pausing, disconnecting and restores

- **Pause** stops everything in both directions until **Resume**, which first
  asks the other app whether it still knows this connection, with the same
  install it paired with. Events made meanwhile wait and are sent on resume.
- **Disconnect** stops at once, tells the other app (tried for a day), then
  destroys the credentials. Links become plain addresses.
- **Forget locally** stops on this side only, without telling the other app.

`bin/cairn restore` pauses every connection, and every outbound webhook, before
Cairn serves a request, so a restored copy can never post as the live install.
The Connected apps screen says so on each one. On the live install, resume
them. On a copy (staging, a test restore), **Forget locally**: disconnecting
from a copy would cut off the live install. For a genuine recovery of the live
install, `bin/cairn restore FILE --replace --keep-connections` leaves them as
they were.

## Endpoints

All under `/api/link/v1`, JSON in and out, errors as
`{ "error": { "code": "…", "message": "…" } }`.

| Route | Auth | |
|---|---|---|
| `GET /.well-known/lipford-dutch.json` | none | Protocol, app, version, install id, endpoints. No names, counts or emails |
| `POST /api/link/v1/pair` | the one-use code | Pairing (Cairn as the issuer) |
| `GET /api/link/v1/connection` | connection token | Cairn's view of the connection; works while paused |
| `DELETE /api/link/v1/connection` | connection token | Revoke from the other side; idempotent |
| `POST /api/link/v1/previews` | `previews:read` | Up to 25 refs by URL or type and id |
| `POST /api/link/v1/events` | `events:write` | One signed event |
| `GET /api/link/v1/events` | `events:read` | The pull feed |
| `POST /api/projects` | `projects:write` | Start a project from a won deal, with `Idempotency-Key` |
