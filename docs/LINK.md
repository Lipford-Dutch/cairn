# Connected apps (Link v1)

Cairn can pair with another app you run, such as a CRM or a team chat, so
each shows the other's records and hears what happens to them. The two apps speak Link v1, a
small HTTP and JSON protocol whose contract lives in the `link-protocol`
repository (`SPEC.md`, JSON Schemas and fixtures). Cairn keeps a copy of the
schemas in `config/link_v1/schemas` and of the fixtures and signing vectors in
`test/fixtures/files/link_v1`, both from commit `3425444`, which has two
profiles: `rapport <-> cairn` (a CRM, SPEC §11) and `cairn <-> techat` (a team
chat, SPEC §12).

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

Nothing is ticked until you choose. **A CRM** ticks `previews:read`,
`events:read`, `events:write` and `projects:write`; **A team chat** ticks the
same with `items:write` in place of `projects:write`. **Change permissions** on
a connection changes what it may do here, and the templates it may start
projects from, after pairing; the other app reads the change from
`GET /api/link/v1/connection`.

Cairn reads the other app's `/.well-known/lipford-dutch.json`, sends its own
credentials with the code, keeps what comes back and confirms the connection.
Each side issues the credentials for its own inbound direction: a bearer token
(`ldlink_…`), which Cairn keeps only as a SHA-256 digest, and a Standard
Webhooks signing secret (`whsec_…`). Tokens and secrets Cairn must present or
check later are encrypted with a key derived from `SECRET_KEY_BASE`. None is
shown again or logged. A connection's token is its own kind: it is never an
agent's or a person's token, works on no other route, and can never start an
agent: `Access` grants a connection nothing, so `Access#start?` is false for it
whatever its scopes.

Every problem with a code (unknown, expired, used, voided after five failed
attempts) gets the same answer, so the pairing endpoint cannot be used to probe
for codes; it takes at most ten attempts a minute from one address.

## What a connected app may do

| Scope | Lets the other app |
|---|---|
| `previews:read` | Show a preview of a linked project, card or to-do list: title, status, progress, address and time, as plain text |
| `events:read` | Read the events of linked projects from the pull feed |
| `events:write` | Push its own events to Cairn |
| `projects:write` | Start a Cairn project when a person there clicks **Start project** on a won deal (a CRM) |
| `items:write` | Add a card or to-do to a linked project when a person there clicks **Send to Cairn…** on a message (a chat) |

A connected app sees only projects linked to it: one it started, or one a
person linked to its records, here or in that app; and, of a project it is not
linked to, only a card or to-do sent from it. A link made in that app
(its `link.created` event tells Cairn) waits on the project's page until a
team member who may change the project accepts it; until then the app gets
no previews, events or items from it. **Decline** takes it away and tells the
app. A preview of anything else is the same `null` as a record
that does not exist. A chat sees projects, cards and to-dos. A connection
whose signing secret can no longer be read accepts no pushed event.

## Events

Cairn tells a connected app, for each project linked to it, the events of
its profile:

| Event | When | CRM | Chat |
|---|---|---|---|
| `project.created` | A project was started from one of its records | ✓ | |
| `todo_list.completed` | The last open to-do on a list was completed (with the whole project's progress) | ✓ | ✓ |
| `card.moved` | A card moved to another column (the two columns' names) | | ✓ |
| `hill_chart.milestone` | A list or board on the hill chart crossed 50 going downhill (`over_the_hill`) or reached 100 (`done`) | ✓ | ✓ |
| `check_in.answered` | Someone answered a check-in's round for the first time (the question and how many answered, never the answer) | | ✓ |
| `project.archived` | The project was archived | ✓ | ✓ |
| `project.restored` | The project was restored | ✓ | |
| `link.created`, `link.deleted` | A person here linked the project to a chat room, or unlinked it | | ✓ |

A chat hears a project's events in the rooms linked to the project, never in
a message or thread a card came from.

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
projects or mirror a link a person made there (a deal to a project, a chat
room to a project, card or to-do), which waits for Cairn's team to accept it. They never make a card, start an agent or
carry a CRM's or a chat's content into Cairn.

## A team chat (the `cairn <-> techat` profile)

Pair a chat as any app, granting it `items:write` (and what else it should
have); it grants Cairn `previews:read`, `events:read` and `events:write`.

- **Linking a room.** On a project's page, a team member who may change the
  project opens **Link a chat room** and pastes the room's address. Cairn asks
  the chat for that address's preview, keeps the room (only a room, never a
  thread or message) and tells the chat, which mirrors it. Linking it again
  does nothing; **Unlink** takes it away and tells the chat. A room linked
  from the chat's side waits on the project's page, saying so, until a team
  member who may change the project clicks **Accept** (or **Decline**, which
  tells the chat); linking the same room here accepts it too.
- **Open project chat.** A linked room shows on the project's page as an
  **Open project chat** chip with the room's name and status, loaded after
  the page, for the project's team only.
- **Send to Cairn….** When a person in the chat clicks it on a message or
  thread in a linked room, the chat sends
  `POST /api/projects/:project_id/items` with its token and an
  `Idempotency-Key` (required): a card (into the column named, or the first
  column with no automation) or a to-do (into the list named, or the first
  open list not shown to clients; a list shown to clients is refused, `403`),
  titled as the person chose, with the message or thread kept on it as a
  team-only **Sent from** link, which follows it if it moves to another
  project. It is made in the name of the person who paired the chat, and the
  activity says so: "Olive Owner via Techat". The same key and body answers `200` with
  `created: false`; the same key with another body is `409`. A project not
  linked to one of the chat's rooms is `404`, like one that does not exist.
- **No agent ever starts from chat.** A connection never passes
  `Access#start?`; a column whose automation assigns an agent (or opens a
  vote) when a card arrives is refused (`403`) and skipped by default; nobody
  is assigned; and the body is closed, so agent-start fields, message bodies,
  attachments and secrets are refused (`400`).
- **Clients see none of it.** Every link to a connected app is kept with
  `visible_to_clients: false`. The chip, the link form, **Sent from** and their
  routes are not found for a project's clients, even on a card shown to them.
- **Unpaired, paused or disconnected**, nothing of the chat shows: no
  **Open project chat**, no **Unlink**, no form; existing links become plain
  addresses.

## The project header

On a project linked to a record in a connected app, the project's team sees a
chip on the project's page: the record's title, its company, its status and
how old that is ("as of 3 minutes ago"), loaded after the page so a slow app
never holds it up; for a chat room, **Open project chat**. A project's clients
never see it, and its route is not found for them. A deal's value and a
chat's messages are never part of it.

## Pausing, disconnecting and restores

- **Pause** stops everything in both directions until **Resume**, which first
  asks the other app whether it still knows this connection, with the same
  install it paired with. Events made meanwhile wait and are sent on resume.
- **Disconnect** stops at once, tells the other app (tried for a day), then
  destroys the credentials. Links become plain addresses.
- **Forget locally** stops on this side only, without telling the other app.

`bin/cairn restore` pauses every active connection, and every active outbound
webhook, before Cairn serves a request (one already paused keeps its reason,
so resuming what the restore paused never resumes it), so a restored copy can never post as the live install.
The Connected apps screen and each project's Integrations page say so on each
one, and **Admin** lists them all under "Paused by a restore". On the live
install, **Resume all** there. On a copy (staging, a test restore), **Forget
locally**: a connection paused by a restore offers no **Disconnect**, since
disconnecting from a copy would cut off the live install. For a genuine recovery of the live
install, `bin/cairn restore FILE --replace --keep-connections` leaves them as
they were.

## Moving Cairn and `SECRET_KEY_BASE`

The keys of every connection are locked with a key derived from
`SECRET_KEY_BASE`, which a backup does not hold. Restored on a machine with
another one, they can no longer be read: nothing is sent and no pushed event
checks out, and **Connected apps** says "Pair again" on each connection. Carry
the old `SECRET_KEY_BASE` over when moving (`docs/DEPLOY.md`, "Moving Cairn to
another machine"), or forget each connection and pair it again.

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
| `POST /api/projects` | `projects:write` | Start a project from a won deal, with `Idempotency-Key` (required). Once per deal: a deal this connection already started a project from answers `200` with that project and `created: false` |
| `POST /api/projects/:project_id/items` | `items:write` | Send to Cairn: a card or to-do in a project linked to a chat room, with `Idempotency-Key` (required) |

The last two answer only a Link token (`ldlink_…`); with any other token the
path is the HTTP API's, which has no such route for items.
