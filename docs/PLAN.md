# Cairn — Build Plan

Status: **active**. M0 to M12 are released; `CHANGELOG.md` has each version since.

The plan was written from the original brief,
the decisions made the same day (section 9) and the research in `docs/RESEARCH.md`,
which says what was checked and what was not.

## 1. Goal

A self-hosted project manager for a few people who run many projects, some of them
for clients, and work with coding agents. A project holds **boards** of cards,
**to-do lists**, and **messages and docs**, with comments and attachments on all of
them. A cross-project view shows what is assigned to you and what is next.

Agents are members. An agent reads a project, comments, moves cards and ticks
to-dos through an MCP endpoint and an HTTP API the app serves itself. Assigning a
card or to-do to your agent starts a session on your own machine, through a
connector, and the agent reports back on the card.

It exists because Basecamp caps projects and users by plan (3 projects on $29 a
month, 8 on $79, unlimited at $199, per its pricing page on 2026-11-28). Cairn has no
such limit. It runs as one Rails application with SQLite, in Docker behind a
tunnel, first at `cairn.example.com` on a Mac Studio. v1 is done when every row marked
**v1** in section 3 works on Linux and macOS and `scripts/accept.sh` passes from a
clean clone.

## 2. Inspirations and what to skip

From `docs/RESEARCH.md`. Licences other than Fizzy's are unchecked.

| Source | Take the idea | Skip |
|---|---|---|
| Basecamp | A project as a small set of tools; agents as real people in the account; one card with steps as a unit of work | Its name, look and code; project and user caps; chat. (Some tool names, such as Docs & Files and Message Board, are common words Cairn uses too: section 9, 2026-12-21) |
| Fizzy (37signals) | That a kanban board can be a small Rails and Hotwire app | **Its code.** Fizzy is under the O'Saasy licence, not MIT; nothing is copied from it |
| Linear | Assign an issue to an agent and work starts | Running the agent in the vendor's cloud |
| Kanboard, Vikunja, Kaneo | How small a useful tracker can be | Board-only or task-only; none treats an agent as a member |
| Plane, OpenProject, Taiga | Nothing specific | Several services to run; sprints, Gantt, portfolios |

Most tools that let agents in do it through the signed-in person's own access, so
an agent's work looks like yours. Cairn gives each agent its own identity, owned by
a person.

## 3. Feature matrix

**v1** = in scope now. **Later** = not in v1, and not ruled out. **Drop** = deliberately never.

| # | Feature | Decision | Milestone | Notes |
|---|---|---|---|---|
| 1 | Sign-in with local accounts; first run creates the owner; people join by invite link | v1 | M1 | |
| 2 | Projects: create, rename, archive; choose who is on each; a project home showing its boards, to-do lists and messages | v1 | M2 | No limit on projects or people. Since the 2026-12-21 review a new project starts with Boards, To-dos and Docs & Files on; every project page has one frame (breadcrumb, title, Tools menu) |
| 3 | Boards: columns and cards; drag a card between columns and reorder it; changes appear live for others | v1 | M3 | Later: Board, Table and Calendar views, a filter kept in the address, select mode, a finishing column per board, and archiving a board |
| 4 | Cards: title, formatted description, assignees, due date, and steps (a checklist inside the card) | v1 | M3 | Steps are how a milestone list fits on one card. Since v0.5 an optional priority (`urgent`, `high`, `normal`, `low`; unset shows nothing) on Board, Table, My assignments, the API and MCP (#66) |
| 5 | To-do lists: lists of to-dos with assignees, due dates, notes and completion | v1 | M4 | |
| 6 | Messages and docs: a message board for announcements and discussion, and docs for longer pieces, both with formatted text | v1 | M5 | Notes became docs in Docs & Files (row 18): one word, "doc", and no separate Notes tool; the model is still `Note` |
| 7 | Comments on cards, to-dos, messages and docs; @mentions | v1 | M6 | |
| 8 | Attachments: files and images on cards, to-dos, messages, docs and comments, stored on local disk | v1 | M6 | |
| 9 | My assignments across every project; a per-project activity feed; a "what is next" view across projects | v1 | M7 | The cross-project view is the reason to leave a capped plan. The dock holds Projects, Next, Mine, Calendar, Agents and Activity |
| 10 | Agents as members: each person adds and revokes their own; an agent shows whose it is and is added to projects by its owner | v1 | M8 | Since the 2026-12-21 review all of it is on the Agents page (in the dock): presence, what each agent works on and has queued, settings, connectors and tokens |
| 11 | HTTP API and MCP endpoint served by the app: read a project, comment, create and move cards, tick to-dos and steps | v1 | M8 | Streamable HTTP with the agent's token |
| 12 | Work requests: assigning a card or to-do to an agent queues work for that agent's connector, with its state shown on the item | v1 | M9 | Same connector API as techat, so one connector serves both |
| 13 | Notifications: phone push through an installed web app, and email through the owner's SMTP, for assignments, mentions and finished work | v1 | M10 | |
| 14 | Search across everything you can see | v1 | M11 | SQLite FTS5 |
| 15 | Docker image, compose file, Cloudflare Tunnel guide, backup and restore | v1 | M12 | Written and tested against Docker on a Mac Studio at `cairn.example.com` |
| 16 | Import from Basecamp through its JSON export | v0.4 | | `bin/cairn import basecamp` and `/admin/import` |
| 17 | Client access: a client sees one project and only the items shown to them | v0.4 | | `client` role on a membership; `visible_to_clients` on cards, to-do lists, messages, docs, files and links; client-only accounts cannot create projects or folders; enforced in `Access`. Since v0.6: View as client (read-only, `Access#client_view?`) and client invitations that must name a project |
| 18 | Project templates; a schedule; recurring check-ins; Docs & Files Vault | v0.3–v0.4 | | Vault (`v0.3`), Schedule/Calendar + `.ics` (`v0.3`), Automatic Check-ins (`v0.3`), Project Templates & Hill Charts (`v0.4`) |
| 19 | Posting Cairn events into techat rooms | Later | | |
| 20 | A hosted or managed service | Later | | Not ruled out. The licence lets anyone offer one |
| 21 | A native mobile or desktop app | v0.5 (desktop); Later (mobile) | | Desktop apps for macOS, Windows and Linux (Tauri v2, `desktop/`, `docs/DESKTOP.md`): a Local Workspace or a remote Cairn. On a phone the installed web app is the client |
| 22 | Gantt charts, portfolios, time tracking, single sign-on | Later | | No need seen yet |
| 23 | Chat | Drop | | That is techat |
| 24 | Per-seat or per-project limits | Drop | | The reason Cairn exists |
| 25 | Connected apps: pair with another app (Link v1), previews, signed events and a pull feed, starting a project from a won deal, and a team chat's room links and Send to Cairn | v0.6 | | Opt-in and owner-only; `docs/LINK.md`; conforms to `link-protocol` at `3425444` (`rapport <-> cairn` and `cairn <-> techat` profiles); issue #64 |
| 26 | Milestones: a name and target date, with cards and to-do lists in them; progress on the hub, on the calendar and in feeds; a board filter | v0.6 | | Optional, none until one is made; API and MCP (`manage_project`) |
| 27 | Card dependencies: a card blocked by other cards in its project, a Blocked mark on Board and Table, no cycles | v0.6 | | `blocked_by_ids` in the API and MCP; `next_work` says whether the card is blocked. Clients see the rows only for cards shown to them (section 9, 2026-12-22) |
| 28 | Public links: read-only share links for a card, doc or message, listed per project (People) and for the install (Admin), with Revoke | v0.4; lists v0.6 | | A link stops with its maker's removal and while a card's board is archived |
| 29 | Accounts: invitations tied to an email, change an email, restore a removed person, hand over ownership, password reset by email | v0.6 (the reset is older) | | `bin/cairn user restore` and `user owner` do the same on the server |
| 30 | Nightly backups in the data folder, keeping 14, shown on Admin, and a streamed Download backup | v0.6 | | `NightlyBackupJob`, `Cairn::Backup::KEEP_NIGHTLY` |

## 4. Architecture

**Ruby on Rails 8.1 with SQLite.** Rails is used the way it ships:
server-rendered views with Hotwire through import maps, so there is no Node
toolchain; the built-in authentication generator; Solid Queue, Solid Cache and Solid
Cable on SQLite, so there is no Redis; Action Text for formatted text; Active
Storage on local disk for attachments; Minitest; the generated Dockerfile.

```
app/models/          projects, boards, cards, to-dos, messages, comments, members; the rules live here
app/controllers/     one resourceful controller per record type
app/controllers/api/ the HTTP API for agents and connectors
app/views/           ERB with Turbo frames and streams
app/javascript/      a few Stimulus controllers (drag and drop); no bundler
lib/cairn/mcp/         MCP tools over the same model calls as the web UI
lib/cairn/work/        work requests and the connector queue
test/                models, controllers, system tests, fixtures
bin/cairn              the command-line entry point
```

Rules:
- Business rules live in models and plain Ruby objects, never in controllers or
  views. The web UI, the HTTP API and the MCP endpoint call the same code.
- Access is decided in one place for the member acting, person or agent: a member
  sees a project only if they are on it. That place is `Access`
  (`app/models/access.rb`, from M2); see "The access check" below.
- Each project tool keeps to its own files: its routes go in its
  own `config/routes/<tool>.rb` (drawn from `config/routes.rb`) and its part of the
  project home in `app/views/projects/sections/_<tool>.html.erb`, which
  `app/views/projects/show.html.erb` lists.
- A change is saved before it is broadcast, so a browser that reconnects catches up
  from the database.
- SQLite is the only database; attachments live on disk under the data folder. The
  search index is a rebuildable cache.
- Stay on the Rails defaults. Adding a gem needs a reason written in this table.

### Stored files (decided in M6)

Files live in an item's formatted text: the editor's (Lexxy's) upload button,
drag and drop and paste all upload through Action Text, so cards, to-dos, messages, docs and
comments attach files one way. Cairn serves them itself; nothing new is added.
- Active Storage's own routes are not drawn (`config.active_storage.draw_routes
  = false`): its blob, representation and redirect routes serve any signed id to
  anyone. `config/routes/files.rb` draws only what uploading needs, under the
  names Action Text looks for: `POST /uploads` (`UploadsController`, signed in,
  size-checked by `Upload.start`), the disk service's `PUT` with the token that
  start returns, and `GET /files/:signed_id/*filename` (`FilesController`).
- A file is fetched only after `Access#see_file?`: a member who can see an item
  it is on (a comment's item decides for the comment), or its uploader before it
  is on one. Anyone else gets 404.
- A file may go into an item's text only if it is new and its uploader can see
  the item, or it is already on an item of the same project
  (`Upload.allowed_on?`), so a signed id seen once cannot carry a file into
  another project.
- PNG, JPEG, GIF and WebP whose first bytes agree with their type are shown
  inline. Everything else, HTML and SVG included, is sent as
  `application/octet-stream` with `Content-Disposition: attachment`; every file
  response also carries `X-Content-Type-Options: nosniff` and
  `Content-Security-Policy: default-src 'none'; sandbox` (`Upload::Serving`).
- `CAIRN_MAX_FILE_MB` (default 25) caps a file; the server refuses a larger upload
  before any bytes are sent, and the bytes sent must match the declared size.
- No previews or variants are made (`previewers = []`); images show at their
  own size, scaled down by CSS.
- Files uploaded straight to Docs & Files (v0.3, `ProjectFile`) are stored
  and served the same way: a plain multipart form (no Active Storage route),
  the same size limit, `/files/...` after `Access#see_file?` (the file record
  is the item it is on), and the same inline-or-download rules.
- Formatted text never makes a reader's browser fetch from elsewhere. On save
  (`FormattedText::Cleaning`) every `<img>` and every attachment that is not a
  stored file or a member is dropped, including Action Text's "remote image"
  from a `url` attribute; on render (`FormattedText::Scrubber`) an image is
  kept only if it is a `/files/...` path, an attachment's `url` and `href` are
  dropped, and remote images render nothing. Pages carry a
  Content-Security-Policy (`config/initializers/content_security_policy.rb`):
  everything from `'self'`, images also from `data:` and `blob:` (the editor's
  previews), scripts by a per-session nonce, inline styles allowed (the editor
  and Turbo add them).
- The editor is Lexxy (v0.2, replacing Trix). It writes code blocks
  (`<pre data-language>`), tables, highlights, strike-through and underline;
  the render sanitiser allows exactly those, keeps a `style` attribute only on
  `<mark>`/`<span>` and only for Lexxy's own `var(--highlight-N)` colours, and
  drops everything else as before. Of a `class` it keeps only the names formatted
  text is written with (`FormattedText::Scrubber::CLASSES`), as the text is drawn,
  so nothing stored is rewritten; a class the editor or a converter starts to
  write is added there. The editor is given a file's look from Cairn's own view of
  it, not from the stored markup. A remote video attachment (Lexxy's
  `RemoteVideo`) is dropped on save like a remote image. Code is coloured in
  the reader's browser by Lexxy's bundled highlighter; nothing is fetched.
  `@` opens a `<lexxy-prompt>` listing the project's mentionable members, and
  the pick is an `application/vnd.cairn.mention` attachment as before.
- An upload's size must be a positive whole number. A file on no item is its
  uploader's alone for a day (`Upload::UNATTACHED_FOR`), after which no one can
  fetch or attach it and `PurgeUnattachedFilesJob` (hourly, in
  `config/recurring.yml`) removes it. Files of a deleted item or comment are
  purged straight away when jobs run, and fall to the same rule if not. The
  recurring job runs wherever Solid Queue's supervisor runs (in production,
  `SOLID_QUEUE_IN_PUMA` or `bin/jobs`); M12 decided: in Puma, set in the
  Dockerfile, so one container runs everything.

### Search (decided in M11)

- One SQLite FTS5 table, `search_entries`, made by a migration with Rails'
  `create_virtual_table`, which `db/schema.rb` dumps and loads (FTS5's own
  shadow tables are left out of the dump), so there is no `structure.sql`.
  It holds one row per card, step, to-do, message, doc and comment: the
  title and the plain text of its formatted text (Action Text's
  `to_plain_text`, never the HTML), with the item's type, id, project and,
  for a draft or a comment on one, the draft's author as unsearched columns.
- The `Searchable` concern (one `include` per model) rewrites an item's row
  on every save and removes it on destroy, inside the same transaction, so an
  edit is found by its new text only and a deleted item (with the steps and
  comments it takes with it) is not found. Publishing a draft rewrites the
  rows of its comments too. Positions are written with `update_all` and touch
  no text, so they skip the index.
- `Search.new(member, query, project_id:, kind:)` is the one way in, for the
  web page, the HTTP API and the MCP endpoint. It narrows rows
  to `Access#projects` and to drafts of the member's own, then loads every hit
  and keeps only what `Access#see?` allows, so a stale row cannot leak.
  Results are best first (FTS5's bm25), at most 50.
- Each word typed becomes a quoted prefix term (`"depl"*`), all of them
  required, so nothing typed is read as FTS5 syntax. The tokenizer is
  `unicode61` with diacritics folded; no stemming, since FTS5's Porter stemmer
  stems prefix terms too and then "deploy" misses "deployments".
- The index is a cache: `bin/cairn search rebuild` drops it, creates it from
  `SearchEntry::COLUMNS` (a test keeps that equal to the migration) and fills
  it from the records. Run it after a restore from a backup that predates
  M11. Files attached to items are not searched.

### The access check

`Access` is a plain Ruby object and the only place that decides who may see or
change what. The web controllers use it now; the HTTP API and the MCP endpoint
(M8) must use it the same way, with the agent as the member. Do not write a
second check.

```ruby
access = Access.new(member)   # a person or an agent; nil means no access
access.projects               # scope of projects they can see: find records through it
access.see?(record)           # may they read it?
access.change?(record)        # may they edit it? false in an archived project
access.see!(record)           # the same two, raising NotAllowed
access.change!(record)
access.readable(scope)        # messages or docs they can see: published, and their own drafts
access.restore?(project)      # the one change allowed on an archived project
access.create_project?
access.see_file?(blob)        # a stored file: seen through the items it is on (M6)
access.upload?
access.start?(agent)          # may they start this agent working by assigning it? (M9)
```

An agent (M8) is asked about like any member. It is never the install's owner,
so it sees only the projects it is on; it cannot start a project; and one acting
through a read-only token (`Member#read_only?`, set for the request by
`AgentToken.authenticate`) gets `false` from every `change?`, `restore?` and
`upload?`.

A record is a `Project` or anything that answers `#project`, so a board, card or
to-do needs no rules of its own: give it a `project` and ask `Access`. A record
that answers `#draft?` (a message or doc, M5) is seen and changed by its author
alone while it is a draft; list such records through `access.readable(scope)` so
someone else's draft is not found. The rules: a
removed member has no access; the install's owner sees and changes everything;
anyone else sees a project through a membership on it and changes it when their
role allows and the project is not archived.

How callers use it:
- Look records up through `access.projects` (or a project found that way), so a
  project you are not on is *not found* (404), never confirmed to exist.
- Model methods that change things take `by:` and call `Access.new(by).change!`
  themselves, so every caller gets the check. `NotAllowed` becomes 403 on the web
  and should become 403 in the API.
- Build a new `Access` per request; it caches roles for its lifetime.
- `test/controllers/project_isolation_test.rb` walks every route with a
  `:project_id`, so a nested route added later is checked for 404 automatically.
  A shallow route (`/cards/:id`) must find its record through `access.projects`
  and get its own isolation test.

### The connector

Starting agent work means running a program on a person's own machine. Cairn does
not ship its own program for that. It implements the same connector API as techat
(queue, started, finished, cancel), so the one connector a person already runs for
techat serves Cairn too, by listing both servers in its config. The connector lives
in the techat repository.

Cairn's side of the bargain:
- It sends text and nothing else: the item's title, description and a link back.
  Which folder a project maps to, and which command starts a session, come from the
  connector's local config.
- By default only an agent's owner can start it by assignment. The owner can allow
  named other members, per agent.
- Everything except starting work runs without a connector. With none online, an
  assignment to an agent says it is waiting for one.

### Agents, tokens and the agent endpoints (decided in M8)

- An agent is a `members` row of kind `agent` with `owned_by` (the person who
  added it), a name, no email and no password (`Member::Agency`). A person adds
  their own on the Agents page (`/agents`), or `bin/cairn agent add --owner EMAIL --name NAME
  [--read-only]` on the server; the install's owner may add one for anyone.
  Its owner or the install's owner revokes it (it is removed, as a person is,
  and its tokens are revoked), and removing a person revokes their agents.
  Only its owner or the install's owner adds it to a project
  (`Project::Roster#add_member!`; the add form offers no one else's agents).
- An agent shows as "Name · Owner" on Cairn's pages (`MembersHelper#member_label`)
  and as "Name (Owner's agent)" in the API's JSON, MCP answers and
  `bin/cairn` (`Member#display_name`). It acts as
  `by:` like anyone, so everything it does (comments, cards, completions, and
  M7's activity) is attributed to it, not its owner.
- Tokens (`agent_tokens`, since v0.5 `access_tokens`): `cairn_` and 43 base58 characters from SecureRandom
  (about 250 bits), shown once, stored as a SHA-256 hex digest (a fast hash is
  enough for a random secret this long), found by digest and compared with
  `secure_compare`. A token is read-only or not; an agent may have more than
  one. `Authorization` joins the log filters; tests and `scripts/accept.sh`
  check the token is in no log and nowhere in the database files.
- Both endpoints authenticate with `AgentAuthentication` and are limited to
  300 requests a minute per token, API and MCP counted together (Rails'
  `rate_limit` on the cache store), answering 429.
- `Cairn::AgentApi` (`lib/cairn/agent_api.rb`) is the one place the API and the MCP
  tools share: it finds records through the agent's `Access`, calls the model
  methods the web UI calls with the agent as `by:`, and shapes the JSON
  (`Cairn::AgentApi::Shapes`). Formatted text goes out as plain text and comes in
  as plain text, escaped into paragraphs, so an agent cannot inject markup.
- Input is checked in one place, `Cairn::AgentApi::Input`, before any model
  is called, so the API and the MCP tools refuse the same shapes with the same
  messages (422 naming the field; -32602 for an argument a tool does not take).
  The models the web shares are safe on their own too: an unreadable due date
  is an error that keeps the saved one (`DueDate`, on cards, steps and to-dos),
  assignees must be ids, `Search` ignores malformed filters, and comments
  (10,000 characters), message and doc bodies (50,000) and search queries
  (200) are capped. The API accepts only the `Bearer` scheme, in any case, and
  a 429 carries `Retry-After`. A failing MCP tool is logged by name and error
  class only.
- `POST /mcp` follows the gem's Rails controller pattern: an `MCP::Server` per
  request with the agent's tools (`Cairn::Mcp`; a read-only token gets only the
  ten that read), a stateless transport and one JSON answer per request, so
  nothing is kept between requests and any number of Puma workers can serve
  it. The gem's DNS-rebinding check is off: it guards servers that trust a
  browser on the same machine, and every Cairn request needs a bearer token,
  which a browser never sends by itself; Rails' own host check still applies.

### Operations and tokens (decided for v0.5)

- `Cairn::Operations` is the one list of what a program can do. Each operation
  says its name, parameters, answer, the scope it needs and which web actions it
  matches, and runs a method of `Cairn::AgentApi`. The API's routes, the MCP
  tools, `/api/openapi.json` and `SKILL.md` are made from it.
  `test/integration/operations_parity_test.rb` fails when a web route that writes
  is neither matched by an operation nor in `Cairn::Operations::Exemptions` with
  the reason. Votes, showing things to clients, share links, webhooks, column
  automations, members and tokens are exempt: people, on the web.
- Agents' and people's tokens share one table, `access_tokens` (it was
  `agent_tokens`). A personal access token starts `cairnp_`, acts as its person
  and has scopes; the token used is kept on each event (`events.token_id`), so the
  activity feed and API say "via" it. A person's token without `start_agents`
  never starts an agent, by assigning, by a column's automation or by finishing
  the step before an agent's. That is asked of the member acting, not of the
  request, so work its person already asked for goes on.
- `members.create_project` lets an agent start and manage projects, off unless its
  owner turns it on. Its owner is on every project it starts.
- MCP has 34 tools, not one per operation (there are 88): the common ones
  alone, the rest grouped with an `action`, so that a client's context is not
  filled. An agent is offered 33 (never `start_work`, which needs a person's
  `start_agents` scope) and a read-only token 10.
- `lock_version` is the record's `updated_at` in microseconds, not a column:
  nothing had to be added to eleven tables.
- The pull feed and `next_work` wait out of a pool of their own
  (`CAIRN_PULL_WAITS`), so they never take a connector's place or the last thread.
- `bin/cairn`'s remote commands use Ruby's standard library alone and start before
  Rails would.
- Left for later: an OAuth issuer, webhooks coming in, GitLab.

### Work requests and the connector (decided in M9)

- Assigning an agent to a card or to-do asks it to work. `AgentWork` (one
  `include` in `Card` and `Todo`) wraps `#revise`, the one way assignees
  change, and a to-do made with assignees: for each agent newly assigned it
  calls `WorkRequest.ask`, and for each taken off it cancels that agent's
  unfinished request on the item. So the web, the HTTP API and the MCP
  endpoint all queue work by the same call. `#start_agent!` (a **Start**
  button on the item) asks an agent already assigned, for whoever may start
  it, when an assignment started nothing or to go again; one agent has at
  most one unfinished request per item that way.
- `Access#start?(agent)` is who may start an agent: its owner, or an active
  person on its allow-list (`agent_starters`, kept by its owner alone on the
  Agents page; `Member::Work`). Never another agent, and the install's owner only
  if allowed. When the one assigning may not, the assignment stands, no
  request is made, and the item says "Assigned, not started" and who can
  start it (`AgentWork#agent_work`, which pairs each agent assignee with the
  request its current assignment made, and every unfinished one).
- A `WorkRequest` holds what is sent, as it was when asked for: the title, the
  description as plain text and the path to the item. The plain text is
  Action Text's `to_plain_text` after every attachment that is not a mention
  is removed (`AgentWork#work_description`), since Action Text writes a file
  as `[filename]` and a file's name is anyone's to choose. The
  connector's `text` is those three, with the path made a full URL from the
  address the connector called. `Cairn::Work::Shapes` adds only the agent, the
  project as `scope`, who asked and the request's own state; a test checks
  the exact keys and that steps, comments, assignees and dates are absent.
- States `queued`, `started`, `finished`, `failed`, `cancelled`
  (`WorkRequest::Reporting`). Handing out is one conditional `UPDATE ...
  WHERE handed_out_at IS NULL`, so two connectors never get the same request
  (`test/models/work_request_concurrency_test.rb` takes from four processes at
  once). Each report rereads the row in a write transaction; one the state
  does not allow is `WorkRequest::Conflict` (409). Each hand-out sets a fresh
  random `claim`, returned only to the connector that took it and required on
  `started` and `finished`, so a connector whose hand-out expired cannot
  report on a request handed to another. The requester or the agent's owner
  cancels.
  Handed out and not started within 2 minutes: back to the queue once, then
  failed; started and not finished within 12 hours: failed
  (`WorkRequest::Expiry`, run on every connector poll and every minute by
  `ExpireWorkRequestsJob` in `config/recurring.yml`).
- **Work stops when access does** (`WorkRequest::Rechecking`). A request may
  go on only while its agent is active and can see and change the item, the
  item, its list and its project are not archived, and whoever asked is
  active, can see the item and may still start the agent. The models that
  change those things recheck their requests at once and cancel them with a
  reason: archiving a card (`AgentWork`), a to-do list (`TodoList::AgentWork`)
  or a project, and taking a member off a project (`Project::AgentWork`);
  revoking an agent, removing a person and changing an allow-list
  (`Member::Work`). Handing out rechecks each candidate before it is claimed,
  and every connector read and report rechecks the request, so a change no
  callback saw still cannot send text or keep a session running. Deleting an
  item cancels its unfinished requests and keeps the rows, so a connector
  reads `cancelled`, not 404.
- Every change of state writes an `Event` (`work_requested`, `work_started`,
  `work_finished`, `work_failed`, `work_cancelled`) on the item, with
  `events.work_request_id` set, so M10 finds who asked
  (`event.work_request.requested_by`) when work finishes or fails. Each change
  also refreshes the item's page through its board's or to-do lists' stream,
  as other changes do.
- Connector tokens (`connector_tokens`) are made the way agent tokens are
  (`cairnc_` and 43 base58 characters, SHA-256 digest, shown once) but in their
  own table, so neither kind works in the other's place. A person makes and
  revokes their own; removing a person revokes theirs. Each use marks the
  connector checked in; with none in the last 2 minutes, a queued request
  says it is waiting for a connector.
- `Cairn::Work::ConnectorApi` (`lib/cairn/work/`) is what the connector routes call,
  checking input with the agent API's `Input` (`Input.integer` was added: `wait`
  of any size above 25 is taken as 25; `exit_status` must be a JSON whole
  number in 32 bits). The routes take digits-only ids with no format suffix. The contract is `docs/CONNECTOR-API.md`; techat's
  plan names the same four routes and no shapes yet, so these become the
  shapes its connector speaks.
- **The bounded wait.** `GET /api/connector/work?wait=` polls the database
  once a second for at most 25 seconds and releases its database connection
  while it sleeps; it holds a Puma thread throughout. Each process lets
  `CAIRN_CONNECTOR_WAITS` connectors wait at once (default 2, and at most
  `RAILS_MAX_THREADS` less one); past that the answer is an immediate 204 with `Retry-After: 5`.
  With the default Puma settings (one process, 5 threads) an install carries
  **2 waiting connectors** at once with three threads left for pages; a third
  connector still gets its work, within about 5 seconds instead of at once.
  Raising both settings (the database pool follows `RAILS_MAX_THREADS`)
  carries more.


### Notifications (decided in M10)

- **Driven from events and mentions.** `Event` and `Mention` each include
  `Notifiable`, which queues `NotifyJob` once the row commits; nothing else in
  the models calls out. `Notifier` (`app/models/notifier.rb`) is the one place
  that decides, for an event or a mention, who is told and what: the assignee
  of an `assigned` event; the member a `Mention` names; for a `commented`
  event, the item's assignees (a card's step assignees too) and its writer,
  less anyone the comment mentions, who hears it once, as a mention. Nobody is
  told about their own action, only people are told (`Member#person?`; an
  agent never is), removed members are not, and nobody is told about anything
  `Access#see?` says they cannot see. For M9's `work_finished` and
  `work_failed` events, whoever asked (the work request's `requested_by`) is
  told, with the reason when it failed; `work_cancelled`, `work_requested` and
  `work_started` tell no one.
- **Asked again at the send.** A notification keeps its `subject` (the item,
  or the comment on it). `Notification#deliverable?` asks `Access#see?` again
  right before each push (`PushJob`) and each email batch, so someone taken off
  the project, or an item deleted, between the event and the send is told
  nothing, and a waiting email about it is dropped. A comment on a draft
  writes no event and no mention for anyone but its author, and a stray
  mention row would still fail the check.
- **Assignments are events.** M7 wrote no event for them, so M10 adds an
  `assigned` action with an `assignee` (the member given the card, step or
  to-do; a step's is recorded on its card with the step's title as detail).
  The Activity concerns write it, so the web, the HTTP API and the MCP endpoint
  all produce it, and it shows in the activity feed ("assigned X to Sam").
  Only newly added assignees are recorded, so saving a card again tells no one.
- **How each person hears.** `NotificationPreference` holds push and email on or
  off per kind (`assigned`, `mentioned`, `commented`, `work`); no row means
  both on.
  `Notification.deliver` writes a `notifications` row (title, a one-line body,
  the item's path) only when the member hears about it somewhere, queues a
  `PushJob` per device, and marks it `email_pending`.
- **Email** goes through `NotificationMailer` with the SMTP settings in
  `Cairn::Smtp` (`CAIRN_SMTP_HOST`, `_PORT`, `_USERNAME`, `_PASSWORD`, `_FROM`,
  `_TLS` = starttls, tls or none), read on every send. With no
  `CAIRN_SMTP_HOST`, email is off: nothing is marked pending or queued and the
  settings page says so. **Batching:** the first notification waiting for
  email queues `EmailBatchJob` two minutes out (`Notification::EMAIL_WAIT`);
  whatever else arrives for that member meanwhile joins the same email. A
  mail server that fails is tried five times over about six minutes; after
  that, or if the job was lost, `SweepPendingEmailsJob` (every 15 minutes)
  queues the batch again, until the mail is a day old, when it is left to the
  in-app inbox. One member's batches never run side by side. Jobs
  run on Solid Queue in production.
- **Push.** A `push_subscriptions` row is one browser: endpoint, `p256dh` and
  `auth` keys, a device name from the user agent, and the session that turned
  it on, so signing out, changing the password or being removed stops push to
  it. Endpoints must be https (the test environment also takes http, for the
  local fake push service). The web-push gem encrypts (aes128gcm) and signs
  (VAPID); Cairn sends the request itself (`PushSubscription::Delivery`), so the
  answer decides: 2xx sent, 404 or 410 removes the subscription, 429 or 5xx
  is tried again (five attempts), anything else is logged and dropped.
- **VAPID keys** (`Cairn::Vapid`) are made on first use as `vapid.json` in the
  data folder, mode 0600, put in place by a hard link so two processes starting
  at once agree on one pair. They are never in the repository; losing them
  means every device has to turn push on again. The VAPID subject is
  `CAIRN_URL` when it is https, else `mailto:` the sender; Apple refuses a
  subject of localhost, so set `CAIRN_URL` on a real install. `CAIRN_URL` also
  makes the links in email.
- **The installed app.** Rails' generated `manifest.json` and
  `service-worker.js` (`app/views/pwa/`) are served at the root to anyone. The
  service worker shows a push as a notification (its `tag` is the item's path,
  so a second push about the same item replaces the first) and, when tapped,
  focuses a Cairn window already on the item or opens it; it opens only Cairn's
  own pages and fetches and caches nothing. The page policy needed no change:
  the manifest and the worker come from `'self'`, and the browser's own push
  service is not fetched by the page. The settings page
  (`/settings/notifications`) turns push on for this device, lists and
  removes devices, sets the choices and sends a test push and email.
- **Tests never reach a real service.** `FakePushService` and
  `FakeSmtpServer` (`test/test_helpers/`) listen on free local ports; the push
  fake decrypts what it gets with the browser's keys and the tests check the
  VAPID signature. `scripts/accept.sh` runs both through
  `scripts/fake_services.rb` and runs the live app's jobs in its own threads
  (`CAIRN_TEST_JOBS=async`, test environment only). How to install Cairn and turn
  push on for iPhone, Android and desktop is in `docs/notifications.md`.

### Deployment (decided in M12)

How to run it is `docs/DEPLOY.md`; what was decided, and why:

- **One image, one volume.** The Rails-generated `Dockerfile`, unchanged in
  shape, builds for `linux/amd64` and `linux/arm64` (the base image and every
  native gem in `Gemfile.lock` come for both). It sets `CAIRN_DATA=/data`, made
  and owned by the image's non-root user, so a new named volume holds the
  four databases, the stored files and `vapid.json`; and
  `SOLID_QUEUE_IN_PUMA=1`, so jobs run in the web container (about 230 MB in
  all, under a 1 GB `mem_limit`). `compose.yml` adds cloudflared with
  `network_mode: service:cairn`, publishes the app only on `127.0.0.1`, and
  takes every setting from `.env`. `scripts/docker-check.sh` proves the
  image end to end; it is too slow for `scripts/accept.sh`.
- **Secrets from the environment.** There is no credentials file and no
  master key: `SECRET_KEY_BASE` (64 characters or more) and `CAIRN_URL` are
  required, and production refuses to boot without them with a sentence
  saying what to set (`Cairn::Deployment`). The image builds without them
  (`SECRET_KEY_BASE_DUMMY`).
- **HTTPS behind the proxy.** Rails' `assume_ssl` and `force_ssl` stay on:
  every cookie is `Secure`, HSTS is sent, and redirects say https. Hosts are
  limited to `CAIRN_URL`'s name and `CAIRN_HOSTS`; `/up` answers on any host for
  Docker's health check.
- **Who is asking** (`Cairn::ClientIp`, a middleware before Rails' `RemoteIp`).
  Rails takes `X-Forwarded-For` from any peer, so a client reaching the app
  directly could choose its own sign-in rate-limit bucket. Forwarding
  headers are now dropped unless the peer is loopback or in
  `CAIRN_TRUSTED_PROXIES`, which is also Rails' `trusted_proxies` (the private
  ranges Rails trusts by default are not). With `CAIRN_TUNNEL=cloudflare` (set
  in `compose.yml`), a request from loopback that carries `CF-Connecting-IP`
  is from that address: only cloudflared, sharing the app's network, can
  connect from loopback. The sign-in limit and `sessions.ip_address` follow;
  the agent and connector limits were already per token.
- **Sessions expire.** A session lasts 30 days from its last use
  (`Session::LIFETIME`); a use moves that on at most once an hour, and the
  cookie's expiry with it, so a cookie is no longer permanent. The web and
  Action Cable both find sessions through `Session.resume`;
  `ExpireSessionsJob` removes old rows daily, which also stops push to their
  devices (M10).
- **The session cookie is `cairn_session_id`** (after v0.5.0, #64). It was
  `session_id`, a name other apps on the same host use too, so one signed the
  other out on `localhost`. It holds the session's token, and the web and
  Action Cable both read it through `Session.from_cookies`. The old name was
  read for 0.6 and is no longer; sessions from before 0.6.0, which have no
  token, were removed after it.
- **Upload quotas.** Files on items have no per-member quota: everyone on the
  project sees them, and Cairn has no per-seat limits. A member's files waiting
  unattached, which no one else sees, may total ten times the file limit
  (`Upload.waiting_limit`, 250 MB by default); past that, uploads are refused
  until some are saved into an item or expire after a day.
- **Backup and restore** (`Cairn::Backup`, `Cairn::Restore`, `bin/cairn backup` and
  `restore`). A backup is one `.tar.gz`: a manifest, the main database copied
  with `VACUUM INTO` (one consistent snapshot while the app writes), then the
  stored files, then `vapid.json`. The cache, queue and cable databases are
  left out; they are remade empty. A restore unpacks into a scratch folder in
  the data folder, refuses unsafe paths, checks the manifest's format and
  SQLite's `integrity_check`, and only then touches anything. Over an install
  with people or files it needs `--replace`, and writes a safety copy to
  `safety/` first.
  The database, files folder and keys go in together
  (`Cairn::RestoreInstall`). Everything for that is in `.cairn-restore/` in the
  data folder: a restore is made ready in `staging/`, with a checksum of each
  of the three, and one rename to `pending-N-ENV/` decides it, named for
  the environment, as no other one may finish it or take its place. From then on it goes
  forward, by a rename for each part, and is finished by the next start if it
  is interrupted; a part counts as done only when what is in place has its
  checksum. On any doubt Cairn does not start, and another restore can take its
  place. Loading Cairn (`config/application.rb`) takes a shared `flock` there
  for as long as the process runs and a restore needs it alone, so a restore
  is refused while Cairn runs, and a start waits for a restore. A `current`
  link to a folder of data per restore would make the swap itself one step, but
  would move every install's database and files; this keeps them where they
  are. `-` streams a backup through
  stdout or stdin, which is how the guide moves it in and out of the
  container. The search index is in the main database, so it comes back
  with it.

### The desktop app

`desktop/` is a small, self-contained pattern the other Lipford-Dutch Tauri v2
apps can copy; `docs/DESKTOP.md` is how to use it.

| File | Responsibility |
| --- | --- |
| `desktop/src-tauri/src/profiles.rs` | Pure-Rust `ProfileStore` (persisted as `server-profiles.json` with `0600` permissions on Unix), `validate_and_normalize_origin`, `evaluate_navigation`, and `plan_switch` state machine with unit tests. |
| `desktop/src-tauri/src/main.rs` | Native menu (`Switch Server / Workspace…` on `CmdOrCtrl+Shift+S`, `Reload` on `CmdOrCtrl+R`), programmatic `WebviewWindowBuilder::from_config` with `.on_navigation(...)`, generation-guarded lifecycle transitions (stopping the bundled local server when remote), remote TCP/HTTP reachability probe, and Tauri IPC commands. |
| `desktop/src-tauri/tauri.conf.json` | Enables `"withGlobalTauri": true` for the zero-bundler UI and sets `"create": false` on the `main` window so `setup()` attaches the navigation guard before first load. |
| `scripts/desktop-floor.rb` | Reads every compiled file of the finished app and fails if one needs a newer system than the oldest that `docs/DESKTOP.md` names. |
| `scripts/desktop-version.rb` | Fails unless the installers, the apps in them and the Cairn those carry are all the version of the commit and of the tag. |
| `scripts/desktop-start.sh` | Opens the finished app, waits for its server and its window's first page, and quits it. The release workflow runs it on macOS 15, on Ubuntu 24.04 in a minimal container (`scripts/desktop-start-ubuntu.sh`) and on Windows Server 2022. |
| `scripts/publish.py` | Attaches the four installers to the GitHub release once all have started: all or none. It never replaces a published file. |
| `desktop/ui/index.html` | Zero-dependency launcher, offline/error recovery screen, and profile switcher UI (add, edit, remove, connect, and return to active workspace). |

Keep `desktop/src-tauri/capabilities/default.json` scoped to local bundled
assets only (no `"remote"` capability entries) so remote origins remain isolated
from desktop commands.

### Design v2 (pre-deployment polish)

The visual and component specification, and the check every UI change gets before
it ships, are in `docs/DESIGN.md`.

### Dependencies and why

Pinned in M0: Rails 8.1.4.1 (current on 2026-11-28) on Ruby 3.4.13 (`.ruby-version`).

| Gem | Why |
|---|---|
| Rails 8 defaults (`sqlite3`, `puma`, `propshaft`, `importmap-rails`, `turbo-rails`, `stimulus-rails`, `solid_queue`, `solid_cache`, `solid_cable`, `bcrypt`) | The framework as generated |
| Action Text and Active Storage | Formatted text and attachments; part of Rails |
| `rubocop-rails-omakase`, `brakeman` | Lint and security scan; both ship with a new Rails app |
| `mcp` | The official Ruby SDK for the Model Context Protocol (1.12.0, added in M8). It implements the streamable HTTP transport and both protocol lifecycles that clients speak today (Claude Code 2.1 opens with the 2026-07-28 `server/discover`), which Cairn would otherwise have to write and keep up with itself |
| `web-push` | Encrypting push messages for each browser (RFC 8291, aes128gcm) and signing them with the install's VAPID keys (RFC 8292), which Cairn would otherwise write and keep correct itself. Checked on RubyGems on 2026-11-28: `web-push` 3.1.0 (2025-12-18, MIT, the pushpad fork, repository active in October 2026, about 7.7 million downloads, depends only on `jwt` and `openssl`) against `webpush` 1.1.0, whose last release was 2020-11-16. Added in M10 |
| `lexxy` | The Action Text editor, replacing Trix in v0.2: code blocks with syntax highlighting, tables, Markdown shortcuts and paste, and @mention prompts, served through the import map and Propshaft with no Node and nothing fetched from elsewhere. Basecamp's MIT-licensed gem built on Meta's Lexical; it writes the same `<action-text-attachment>` markup Action Text stores, so files, mentions, cleaning, search (`to_plain_text`) and the API are unchanged. Checked on RubyGems on 2026-12-07: 1.0.4, depends only on `railties` |
| `json_schemer` | Checking Link v1 documents, received and sent, against the protocol's JSON Schemas (draft 2020-12), the contract shared with the apps Cairn pairs with (`docs/LINK.md`). Already installed as a dependency of `mcp`; named in the Gemfile in v0.6 so it stays. Pure Ruby, MIT |
| `kramdown`, `kramdown-parser-gfm` | Pure-Ruby GitHub-Flavored Markdown to HTML converter for text sent through the Agent HTTP API and MCP endpoint (`Cairn::AgentApi::Shapes.html`). Pure Ruby avoids native compilation issues in CI and bundled desktop Ruby 3.4 |
| SortableJS (one vendored JS file) | Drag and drop on boards and to-do lists. Vendored at 1.15.6 in `vendor/javascript/sortablejs.js` and pinned in the import map (no npm). It runs in pointer mode (`forceFallback`), which behaves the same for mouse and touch; the keyboard path is Cairn's own |

## 5. Data model

- **Member**: a person or an agent. An agent has an owner and an allow-list of
  members who may start it working (`agent_starters`, M9).
  Decided in M8: see "Agents, tokens and the agent endpoints" in section 4.
  Decided in M1: one `members` table with a `kind` column (`person` now, `agent`
  in M8) and a display name; email and password are nullable at the database
  level because an agent has neither. The first person is the owner
  (`owner` flag); only the owner invites and removes. Removing a member sets
  `removed_at` and ends their sessions instead of deleting the row, so their work
  stays attributed. Self-service password reset uses Rails 8 signed tokens (15-minute expiry, invalidated on password change) via `Cairn::Smtp` when SMTP is configured; `bin/cairn user passwd` also sets a password on the server.
- **Invitation**: a link the owner makes; single use, expires after 7 days, and
  revocable until used, with optional `project_id` and `role` (`member` or `client`)
  so invitees land directly on the target project with the right role. Joining through one is the only way in after setup.
- **Project** and **Membership**: who is on which project. The membership carries a
  role so client access can be added later without reshaping the data.
  Decided in M2: a project has a name, a plain-text description, its creator and
  `archived_at`; the creator is its first member; anyone on a project chooses who
  else is, and only active members can be added. A membership's `role` is a string
  enum, `member` for now. Archiving leaves the row in place and makes the project
  read-only until restored. **Pin**: a member's own shortlist of projects, shown
  first on the projects list.
  How a client role slots in (row 17), done in v0.4: `client` is in the role
  enum (the column is a string); in `Access`, `writer?` admits only `member`, so
  a client changes nothing but their own comments (`Access#comment_on?` lets
  them comment on what they see); `Access#see?` requires `visible_to_clients`
  on the card, to-do list, message or doc (or the card or list a step or to-do
  is on) when the role is `client`, and sees nothing else in the project.
  Project-scoped controllers are closed to clients except actions opened with
  `open_to_clients`; cross-project pages that gather by project start from
  `Access#team_projects`. Only a person can be a client, never the install's
  owner, and a client's agents have no way in.
- **Board**, **Column**, **Card**, **Step**: a card belongs to one column and has an
  order within it; a step is a checklist line on a card.
  Decided in M3: a board starts with To do, Doing and Done columns. A card has a
  title, an Action Text description, a due date and assignees (`card_assignments`,
  active members of the project); it also stores its `board_id`, so it is found
  through its project in one join. Archiving a card sets `archived_at` and takes
  it out of its column's order; restoring puts it at the bottom. A step has a
  title, an optional assignee (one member of the project), a due date and
  `completed_at`. Removing a column with cards needs another column on the board
  to take them, at its bottom in their order. Card assignees are their own table
  for now; M7 may fold them and to-do assignees into one **Assignment**.
- **Todo list** and **Todo**.
  Decided in M4: a list belongs to a project, has a name, a hand-set order and
  `archived_at`; an archived list leaves the project's lists and is read-only
  until restored, like an archived project. A to-do belongs to a list (its
  project is the list's, so `Access` needs nothing new) and has a title,
  formatted notes (Action Text), a due date, assignees, and `completed_at` with
  who completed it. Order uses `Positioned` (from M3): positions 0..n-1 among
  the open to-dos of a list and among a project's active lists, with a unique
  index on [parent, position]. A completed to-do or an archived list gives up
  its place (position nil, as an archived card does); a reopened to-do or a
  restored list goes to the bottom. A to-do moves only
  between lists in its own project. Assignees are active members on the
  project, kept in `todo_assignments`, separate from cards' assignees so M3 and
  M4 could be built side by side; M7 reads both.
  Live updates: every change calls `TodoList#announce_change`, which, like
  `Board#announce_change`, broadcasts a Turbo "refresh" once the transaction
  commits, on the project's to-do stream (one stream for all its lists, since a
  to-do can be dragged between lists on one page), and every open list page
  fetches itself again and morphs in place. The broadcast carries no content,
  so what each viewer sees is decided by `Access` on their own request, never
  by what was rendered for someone else.
- **Message** and **Doc** (`Note`): both use formatted text. A message invites discussion.
  Decided in M5: both have a title, an Action Text body, an author, `published_at`
  (empty for a draft) and who last edited them and when (`last_edited_by`,
  `edited_at`); there is no edit history. Their shared rules live in the
  `Writing` concern. A draft is seen and changed only by its author, the
  install's owner included, and publishing cannot be undone. A message lists
  newest first by `published_at`; `pinned_at` puts it above the rest, and any
  member who may change the project pins or unpins a published message. A doc
  has a whole-number `position` among the project's published docs, joins the
  end when published, and moves one place up or down at a time (the list is
  renumbered from 0 on each move). Bodies go through Action Text's sanitiser
  when rendered, so script, event handlers and `javascript:` links are dropped.
  Decided in v0.3: a published doc keeps its earlier versions
  (`note_revisions`: title, `body_html`, `body_plain`, who wrote that version
  and when). `Note::History` wraps `#revise`, so an edit from the web, the API
  or MCP that changes the title or body saves the version it replaces in the
  same transaction; a draft keeps none. Restoring a version is an edit like
  any other, so it keeps the version it replaces too. The history page compares
  versions line by line (`NoteRevision::Diff`, a longest common subsequence).
- **Folder**, **Project file** and **Project link** (Docs & Files, v0.3): a
  project stores docs as `Note` records. Its `folders` (self-nesting through `parent_id`,
  at most `Folder::MAX_DEPTH` deep, never inside itself or a folder inside it,
  always in the same project) hold docs (`notes.folder_id`), files and links.
  A folder is deleted only when empty. `project_files` are files uploaded
  straight to the project (`has_one_attached :file`, many in one form, all or
  nothing, each within `CAIRN_MAX_FILE_MB`); `project_links` hold an http:// or
  https:// address only (`ProjectLink.web_address?`), never `javascript:` or
  `data:`. Both take comments, reactions and bookmarks and are searched (title,
  file name or address, description; kinds `file` and `link`). The page
  (`Vault`) lists folders first, then docs, files and links mixed, by a manual
  order (`position` in each table, written whole for one folder by
  `Vault.reorder!`), newest or title. `update_note` with a `position` moves a
  published doc within its folder, in that same order, which `read_project`
  follows too; `list_items` with `notes` is always newest first, by id. The old
  Notes page sends you to Docs & Files.
- **Comment**: on a card, to-do, message or doc.
  Decided in M6: one `comments` table with a polymorphic `commentable`, an
  author, an Action Text body and `edited_at`. The `Commentable` concern gives the
  four items `#comment(by:, body:)`; comments list oldest first (newest last). A
  comment is seen by whoever sees its item (so one on a draft is as private as
  the draft) and edited or deleted by its author alone, while the item still
  takes comments (not in an archived project or list). Every change broadcasts a
  content-free refresh on the item's comment stream, as boards do. Deleting an
  item deletes its comments; deleting either deletes their files.
  `Attachables.preload` and a GlobalID locator for Cairn's ids let a page render
  any number of comments, with their files and mentions, in a fixed number of
  queries.
- **Mention**: a member @mentioned in formatted text (`mentions`: polymorphic
  `source` — a comment, card, to-do, message or doc — the `project`, the
  `member` mentioned and `mentioned_by`). The `FormattedText` concern keeps the
  rows in line with the text on every save, for members who can see the source
  at that moment; so nothing is recorded for a draft, or a comment on one, until
  it is published. M7 and M10 read this table and must still ask `Access`
  whether the member can see the source before showing or sending anything.
  Only members of the project can be mentioned: on save, a mention of anyone
  else becomes the plain text "@(not on this project)", and a stored mention of
  someone who has since left renders the same way, so a person's name never
  appears in a project they are not on.
- **Assignment**: a member on a card or to-do.
  Decided in M7: the two tables stay apart (`card_assignments`,
  `todo_assignments`) and a step keeps its one `assignee_id`; nothing is
  folded, since every reader goes through `Assignments` (`app/models/assignments.rb`),
  which reads all three and is what the web page and `/api/assignments` (M8)
  share. An item counts until it is done: a to-do until completed, a step until
  ticked, a card until archived or in its board's finishing column. Items on an
  archived card or list, or in an archived project, are left out. Each list is
  grouped by project, overdue first, then by due date, then undated.
  **Where a column sits in the flow** (`Board::Stage`), by position alone: the
  first column is waiting, the last is finished once a board has two or more
  columns, anything between is in progress. Columns have no "done" flag; the
  default To do, Doing and Done fit this, and a board laid out otherwise reads
  in order left to right. "What is next" (`Overview`) shows each board's columns
  with their counts and every in-progress card (five per board, then "and N
  more") with its next unticked step, one row per active project, pinned first,
  in a fixed number of queries however many projects there are.
- **Event**: one line of the activity feed, written whenever something changes.
  Decided in M7: `events` has the project, the `actor` (the member acting;
  null only if a change is made with no member), the item (`eventable`: a
  card, to-do, message or doc), an `action` and a short `detail`. The actions:
  `created` (card, to-do), `moved` (a card to another column; detail is the
  column), `archived` (card), `completed` (to-do), `completed_step` (on the
  card; detail is the step), `published` (message or doc, never a draft) and
  `commented` (on the item; detail is the start of the text; not on a draft).
  M9 adds `work_requested`, `work_started`, `work_finished`, `work_failed`
  and `work_cancelled`, each with `work_request_id` and the reason as detail;
  a cancel Cairn made because access was lost has no actor.
  M10 adds `assigned` (to a card or to-do, or a step on its card, with the
  `assignee`).
  Since 2026-12-22 also `blocked` and `unblocked` (on the card that waits),
  with the other card as `blocker_id`; its title is read from it, never kept
  in `detail`, and `Event#seen_by?` shows the event only to someone who may
  see both cards. Deleting either card deletes it.
  The models write them, inside the change's transaction, through one concern
  each (`Card::Activity`, `Step::Activity`, `Todo::Activity`,
  `Writing::Activity`, `Comment::Activity`): callbacks where the record names
  who acted (`created_by`, `completed_by`, `author`), and a prepended wrapper
  around the method that takes `by:` where it does not (moving and archiving a
  card, ticking a step). So the HTTP API and MCP endpoint (M8) produce events
  by calling the same methods. A refused change writes nothing; deleting an
  item deletes its events. Feeds are read through `Activity`, which looks only
  in projects from `access.projects` and asks `Access#see?` about each item.
  Mentions of a member are read through `Mention::Inbox`, which asks the same
  of each source.
- **Work request**: an item assigned to an agent, with a status (`queued`,
  `started`, `finished`, `failed`, `cancelled`) and how the session ended.
  Decided in M9: `work_requests` has the agent, `requested_by`, the project,
  the item (polymorphic: a card or to-do; nil once deleted), the status, the
  `title`, `description` (plain text) and `path` that are sent, `handouts`,
  `handed_out_at` and `claim`, `started_at`, `ended_at`, `exit_status`,
  `reason` (why it failed or was cancelled, in words) and `cancelled_by`.
  Deleting the item cancels its unfinished requests and keeps them. See "Work requests and the connector" in
  section 4.
- **Connector** and **push subscription**: a person's connector token; a person's
  browser endpoint and keys.
  Decided in M9: `connector_tokens` has the person, a name, the digest,
  `last_used_at` (when its connector last checked in) and `revoked_at`.
  Decided in M10 (see "Notifications" in section 4): `push_subscriptions`
  (member, session, endpoint, `p256dh`, `auth`, device name, last sent),
  `notification_preferences` (member, kind, push, email) and `notifications`
  (member, actor, subject, kind, title, body, path, `email_pending`,
  `emailed_at`).
  Events gain `assigned` with an `assignee`.

Ids are integers.

**Order (decided in M3): whole-number positions.** Columns on a board, cards in a
column and steps on a card each have a `position` from 0 with no gaps, and a
unique index on `[parent, position]`. A move reads the current order and
rewrites the positions of the column it leaves and the column it joins in one
transaction (`Positioned#write_order`: two `UPDATE`s per column, so 500 cards are
still cheap). Why not fractional keys: SQLite has one writer and Rails begins
its transactions `IMMEDIATE`, so concurrent moves already run one after another,
and the cost fractional keys avoid (rewriting a column) is small at the size of
these boards. In return, positions are plain numbers an agent or the API can
read and send ("place 2 in Doing"), there is no key growth or rebalancing to
handle, and the unique index makes two cards in one place impossible rather than
unlikely. `test/models/card_concurrency_test.rb` runs moves from four processes
at once and checks every card is present once in a gapless order.

## 6. HTTP API and MCP contract

Agents authenticate with `Authorization: Bearer <token>`.

```
GET   /api/projects                         projects the agent is on
GET   /api/projects/:id                     boards, to-do lists and recent messages
GET   /api/cards/:id   /api/todos/:id       one item with steps, comments and attachments
POST  /api/boards/:id/cards                 create a card
PATCH /api/cards/:id                        edit, move to a column, reorder
POST  /api/cards/:id/steps  PATCH /api/steps/:id    add a step, tick it
POST  /api/todo_lists/:id/todos  PATCH /api/todos/:id   add a to-do, complete it
POST  /api/{cards|todos|messages|notes}/:id/comments   comment
GET   /api/assignments                      what is assigned to this agent
GET   /api/search?q=
GET   /api/connector/work                   next work request for this person's agents; waits a bounded time
POST  /api/connector/work/:id/started
POST  /api/connector/work/:id/finished
GET   /api/connector/work/:id               lets the connector see a cancel
POST  /mcp                                  MCP over streamable HTTP
GET   /up
```

Since v0.5 these are some of the API's calls and tools; all of them are in
`Cairn::Operations` and served at `/api/openapi.json`.

The MCP tools are listed in `docs/AGENTS-API.md`.

Built in M8, with `docs/AGENTS-API.md` as the reference: everything above but
the connector routes, which M9 built with `docs/CONNECTOR-API.md` as the
reference. They take a connector token, never an agent token. `GET /api/search` (with M11's `project_id` and
`kind`) and the `search` tool call `Search` for the agent; `/api/assignments`
and `my_assignments` read M7's `Assignments`, so the web and the agent agree on
what is still to do. Also served, because an agent comments on them:
`GET /api/messages/:id`, `GET /api/notes/:id` and `GET /api/todo_lists/:id`
(every to-do, completed ones included; `read_item` with `type: "todo_list"`).
Steps and comments have no read by id yet; they are read on their item. `PATCH /api/todos/:id` with
`completed` completes or reopens a to-do, and also edits its title, notes and
due date. `/mcp` also routes GET and DELETE to the transport, which answers 405 (no
stream to open) and 200 (no session to end), so clients that probe them get
the answer the protocol defines rather than a 404.

`bin/cairn`: `user add|list|passwd`, `agent add|list|revoke`, `search rebuild`,
`calendar rezone --from ZONE`, `backup <file>`, `restore <file> [--replace]`, `version`. Configuration is by environment
variables only (there are no Rails credentials); `CAIRN_DATA` sets where the database and attachments live, and
`CAIRN_MAX_FILE_MB` the largest file anyone may upload (default 25),
`CAIRN_CONNECTOR_WAITS` how many connectors may wait at once per server process
(default 2, at most `RAILS_MAX_THREADS` less one), and `CAIRN_TIME_ZONE` the zone
"today", overdue and the calendar run on (else `TZ`, the machine's, or UTC). The
calendar puts a timed event, and marks today, by the viewer's own zone, which the
browser sends in the `cairn_time_zone` cookie (`ViewerTimeZone`); all-day events
and due dates are plain dates and never shift. Email
(M10) is `CAIRN_SMTP_HOST`, `CAIRN_SMTP_PORT`, `CAIRN_SMTP_USERNAME`,
`CAIRN_SMTP_PASSWORD`, `CAIRN_SMTP_FROM` and `CAIRN_SMTP_TLS`, off with no host;
`CAIRN_URL` is the install's own address, for links in email and push.
In production (M12) `SECRET_KEY_BASE` and `CAIRN_URL` are required, `CAIRN_HOSTS`
adds host names, `CAIRN_TRUSTED_PROXIES` names reverse proxies, and
`CAIRN_TUNNEL=cloudflare` believes `CF-Connecting-IP` from a local cloudflared;
`docs/DEPLOY.md` lists them all.

## 7. Milestones

Each milestone is one GitHub issue, one branch, one PR, one worker thread in its own
worktree. `Depends on` shows which milestones can run in parallel.

| M | Deliverable | Depends on | Done when |
|---|---|---|---|
| M0 | `rails new` on SQLite, CI on Linux (macOS by manual dispatch), `scripts/accept.sh` passing | – | `accept.sh` passes with `bin/cairn version` |
| M1 | Accounts: sign-in, first-run owner, invites | M0 | section 3 row 1 |
| M2 | Projects and project membership | M1 | section 3 row 2 |
| M3 | Boards, cards and steps | M2 | section 3 rows 3–4 |
| M4 | To-do lists | M2 | section 3 row 5 |
| M5 | Messages and docs | M2 | section 3 row 6 |
| M6 | Comments, mentions and attachments | M3, M4, M5 | section 3 rows 7–8 |
| M7 | Assignments, activity and the cross-project view | M6 | section 3 row 9 |
| M8 | Agents as members, HTTP API and MCP endpoint | M6 | section 3 rows 10–11 |
| M9 | Work requests and the connector API | M8 | section 3 row 12 |
| M10 | Installed web app, push and email notifications | M7, M9 | section 3 row 13 |
| M11 | Search | M6 | section 3 row 14 |
| M12 | Docker on the Mac Studio behind a tunnel, backup and restore | all of the above | section 3 row 15 |

M3, M4 and M5 can run side by side once M2 lands; M7, M8 and M11 once M6 lands.
Each milestone is a GitHub issue: M0 is #1 through M12 is #13.

## 8. Acceptance

`scripts/accept.sh` is the acceptance. It runs the gate (RuboCop, Brakeman, the
Minitest suite including system tests), then the live checks a unit test cannot
express: it starts the app on a scratch port with a scratch data folder, signs in,
creates a card through the HTTP API with an agent token and moves it, confirms a
request with no token or for a project the agent is not on is refused, takes a
work request from queued to finished with a stand-in for the connector, limits
sign-ins per visitor behind the tunnel, and restores a backup taken while the
app runs. `scripts/docker-check.sh` does the same round trip against the built
image; it takes a minute or more, so it runs by hand, not in CI.

For the Design v2 pre-deployment UI polish pass, acceptance also includes visual
verification at desktop (`1440x900`) and mobile (`390x844`) in both light and
dark modes, and regenerating `docs/images/cairn-light.png`,
`docs/images/cairn-dark.png`, and `docs/images/guide/*.png` after the pass lands.

## 9. Decisions

Decided on 2026-11-28:

1. **What it is:** a Basecamp replacement for a few people, so they can run as
   many projects as they want. It does not have to match Basecamp. v1 starts with
   projects holding boards, to-dos and messages and docs.
2. **Agent use is a must.**
3. **Stack: Rails 8.**
4. **Assigning a card to an agent starts work** in v1.
5. **Also in v1:** file attachments and notifications. Basecamp import and client
   access are left for later.
6. **Licence: MIT, copyright Lipford-Dutch.**
7. **Name: Cairn.**
8. **First host:** Docker on a Mac Studio behind a Cloudflare Tunnel at
   `cairn.example.com`.

Decided on 2026-11-30: the project is named Cairn; pmb was a working name.

Decided on 2026-12-03: Cairn v2 design system (Alpine Pine accent on cool
architectural stone/slate neutrals, Steel Cobalt reserved for Agents, self-hosted
Figtree, 2-column card/to-do detail with sticky metadata rail, and no decorative
pill soup) is finalized in `docs/DESIGN.md` for a pre-deployment UI polish pass
(see section 4).

Decided on 2026-12-19 (Decision 2A, issue #64): Cairn speaks Link v1 with
other Lipford-Dutch apps, Rapport first, as an opt-in the owner turns on by
pairing (`docs/LINK.md`). It conforms to the `link-protocol` repository's spec,
schemas and signing vectors, copied into Cairn and pinned to a commit, so CI
needs nothing outside this repository. A connection's token is its own kind and
never starts an agent; a restore pauses every connection and webhook; a
peer's records are shown to a project's team only, never its clients, and
never with money. Cairn as a Link client pulls previews for its header chip
only; pulling a peer's event feed is left for later. The `cairn <-> techat`
profile (Phase 2 of #64) adds `items:write` for Send to Cairn: a card or to-do
in a project linked to a chat room, never into a column with an automation,
and never able to start an agent.

Decided on 2026-12-21, after the whole-app review: the tool names stay as they
are (Boards, To-dos, Docs & Files, Message Board, Calendar, Check-ins, Hill
chart). They are plain names that other products use too; Cairn's look and
code are its own. Notes are called docs everywhere a person reads them.

Decided on 2026-12-22 (#120): clients see a card's "Blocked by" and "Blocking"
rows, but only for cards they may already see. About any other card they are
told nothing: no title, count or hint. So for a client `blocked` in the API and
the Blocked mark count only the cards they can see, and an activity event about
a blocker is left out unless they can see both cards. The same holds in View as
client.

Proposed in planning, open to challenge:

9. **One connector for both apps.** Cairn speaks techat's connector API and does not
   ship a second program. The cost: starting agent work in Cairn waits on techat's
   connector milestone. Everything else in Cairn is independent of techat.
10. **Cards have steps** in v1, because a list of milestones on one card is a
    common way to track a piece of work.
11. **A cross-project "what is next" view** is in v1 (row 9).
12. **Nothing is copied from Fizzy**, whose licence is not MIT.

Still open:

13. **Visibility.** The repo is private until the maintainers publish it.

## 10. Process

- One milestone per worker session in its own worktree, delivered as a draft PR. A
  maintainer reads the full diff and reruns `scripts/accept.sh` before the PR is
  marked ready and squash-merged.
- A diff that touches input handling, concurrency, permissions or stored data gets
  a short edge-case test pass from someone who did not write it.
- Before a release tag: a sceptical review of main from a fresh session on each
  shipping platform, one labelled issue per confirmed bug, each fixed with a test.
- GitHub issues are the record of what is planned and what is done.
