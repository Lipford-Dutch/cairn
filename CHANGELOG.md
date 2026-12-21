# Changelog

What changed in each version of Cairn. Versions follow
[Semantic Versioning](https://semver.org); until 1.0 a minor version may
change what an earlier one did.

## Unreleased

- **Fixed: a Markdown table could hang the server.** A table written through
  the API or MCP with `<word>` in a cell (for example `| --out <path> |`) sent
  the converter round forever and held a server thread for good. Such cells
  now come through as plain text.
- **Connected apps (Link v1).** The owner can pair Cairn with another app they
  run, such as a CRM, on **Admin → Connected apps**: make a one-use pairing
  code, or connect to an app by its address and code. A paired app sees
  plain-text previews of the projects linked to it, hears when a to-do list is
  completed, a hill chart passes the top or reaches done, or a project is
  started, archived or restored (signed Standard Webhooks pushes, and a pull
  feed), and can start a project from a won deal, once per deal, from a
  template the owner allowed. The deal shows as a chip on the project's page
  to its team, never to clients, and never with its value. Nothing of this
  shows until an app is connected. See `docs/LINK.md`.
- **A team chat as a connected app (Link v1, `cairn <-> techat`).** Pair a
  chat and grant it the new `items:write`: a team member links a project to a
  chat room by its address (an **Open project chat** chip on the project's
  page), the room hears when a card moves, a to-do list is completed, the hill
  chart passes the top or reaches done, a check-in is answered (how many, never
  what) or the project is archived, and **Send to Cairn…** in the chat makes a
  card or to-do in the linked project, once per `Idempotency-Key`, with the
  message as a team-only **Sent from** link. Nothing from the chat ever starts
  an agent: a connection never passes `Access#start?`, and a card never goes
  into a column with an automation. Clients see none of it. The Link v1
  contract copy is now `link-protocol` commit `3425444`.
- **Restores pause connected apps and webhooks.** `bin/cairn restore` now
  pauses every connected app and outbound webhook before Cairn serves a
  request, so a restored copy cannot post as the live install. Resume them on
  the live install, or **Forget locally** on a copy;
  `--keep-connections` keeps them as they were.

- **The sign-in cookie is now `cairn_session_id`**, so another app on the same
  host that also calls its cookie `session_id` no longer signs you out of
  Cairn (or Cairn out of it). A browser signed in before keeps working: the old
  `session_id` cookie is still read, for this release only, and swapped for the
  new one on its next page. Signing out clears both. Live updates follow the
  same rule.
- **Absolute links in the API.** With `CAIRN_URL` set, every `path` in what the
  HTTP API and MCP answer comes with a `url` beside it (and `download_path`
  with `download_url`). A project link's and a calendar event's `url` is still
  where it points; their own page in Cairn is `web_url`. With `CAIRN_URL`
  unset, answers are as before.

## 0.5.0 (2026-12-15)

Signed desktop apps, full AI-forward HTTP/MCP/CLI connectivity, card priority, and Mine workload views.

- **Desktop apps (Tauri v2).** Native installers bundling portable Ruby 3.4 and
  Cairn for macOS (Developer ID signed, Apple-notarized and stapled `.dmg`),
  Windows (Azure Artifact Signing `.exe` NSIS installer), and Linux (`.deb` and
  `.AppImage`), launching Puma directly against a local user data directory.
- **Personal access tokens.** Make as many as you like on the new **Connect**
  page, with scopes, rotation and snippets to paste. What one does is shown as
  yours, "via" its name. Starting agents is off unless you tick it.
- **The whole API.** Projects, boards, columns, cards, to-do lists, messages,
  notes, folders, files, links, calendar events, check-ins, labels, reactions, the
  trash and bulk changes, over HTTP and MCP. Everything that worked before works
  the same. New: pages, `Idempotency-Key`, `If-Match` and `lock_version`,
  GitHub-Flavored Markdown rendering, problem documents, and an OpenAPI document
  at `/api/openapi.json`.
- **MCP: 30 tools**, resources, prompts and a skill.
- **`GET /api/events`**, a feed of what happened to follow from a cursor, and
  **`next_work` and `report_work`**, for an agent to take its work without a
  connector. `CAIRN_PULL_WAITS` says how many may wait at once.
- **`bin/cairn` from anywhere:** `login`, `projects`, `board`, `card`, `todo`,
  `note`, `file`, `events`, `work`, `api` and `mcp` work on a Cairn somewhere else.
- **Agents may start projects** when their owner lets them (off by default).
- **`/llms.txt`, `/.well-known/cairn.json` and `/api/SKILL.md`** tell a program how
  to connect and work here.
- **Optional card priority & Mine workload filter.** Added optional priority
  levels across Board, Table, Mine, HTTP API, and MCP, plus Mine due-date
  grouping and teammate workload filtering.
- **Client invites, Vault visibility, inline assignees & hardening.** Improved
  client role invites, Vault client visibility, inline assignee pickers, share
  links, accessibility, time zone and email retry handling, and security/OOM
  fixes.

Upgrading: the database change renames `agent_tokens` to `access_tokens`; tokens
keep working.

## 0.4.1 (2026-12-08)

Basecamp-style shell & project hub refresh, profile avatars, project folders, inline backlinks, and UI/UX polish.

- **Top/bottom dock shell, 1-click theme switcher & local timestamps.** Removed
  the duplicate search box so the top bar holds one centered
  `Go, jump, or search… ⌘K` trigger, moved cross-project navigation (`Projects`,
  `Next`, `Mine`, `Calendar`, `Mentions`, `Activity`, `My notes`), the upward
  account menu, and `?` shortcuts into a persistent bottom dock (desktop +
  mobile), added a visible 1-click theme cycle button in the top bar, fixed
  `data-theme` parity across all dark-mode CSS blocks (`collaboration.css`,
  `actiontext.css`, `navigation_tools.css`), and localized timestamps with
  human-friendly relative dates (`5m ago`, `Today 1:12am`, `Dec 8`).
- **Basecamp-style Project Hub gallery & clean excerpts.** Replaced the 10-link
  project tab strip with a visual Tool Card Gallery (`Boards` with 1-click
  shortcut when a project has a single board, `To-dos`, unified `Docs & Files`
  combining notes/folders/files/links, `Message Board`, `Calendar`, `Check-ins`,
  and `Hill chart` with a mini SVG preview), replaced inner-page tabs with a
  calm breadcrumb + `Tools ▾` menu, and fixed missing whitespace between block
  HTML elements in plain-text excerpts.
- **Profile avatars, profile details & Project Folders.** Added safe local
  avatar uploads (`PNG`, `JPEG`, `WebP`, `GIF` up to 5 MB, SVG rejected) served
  through `/members/:id/avatar` with 1-click removal back to initials, optional
  `title`, `location`, and `status` fields plus the theme switcher on Profile,
  and Project Folders (`+ New folder`, folder cards, move projects in/out) on
  the Projects home page.
- **Inline `[[Backlinks]]`, quiet cards & Kanban polish.** Rendered `[[Title]]`
  references inline as clickable access-checked links everywhere, tucked the
  empty "Start vote" form into the `...` menu until a vote is active, styled
  the `+` reaction trigger as a crisp pill, surfaced GitHub PR badges on board
  card tiles and drawer headers, and added colored top accent stripes, sleek
  collapsed column rails, and `TODAY` / `YESTERDAY` / `EARLIER` date dividers
  in terminal (`Done`) columns.

## 0.4.0 (2026-12-08)

Beyond Basecamp: Agent Command Center, multiple board views, Hill Charts, backlinks, GitHub & webhook integrations, client access, Basecamp importer, 30-day Trash bin, and Owner Ops dashboard.

- **Agent Command Center.** Live streaming agent progress logs via
  `POST /api/connector/work/:id/progress` broadcast over Turbo Streams,
  connector online/offline presence (`Online · <machine>`), column-driven
  automations (auto-assign agent & auto-open vote on column entry),
  multi-agent step handoffs, 1-click "Re-run with note", copy-ready MCP setup
  snippets on agent profiles, and an enhanced `Next` mission control with a
  live active-agent-runs banner and filter bar.
- **Board views, Hill Charts, backlinks & templates.** `Board | Table | Calendar`
  view switcher on every board, interactive SVG Hill Charts with drag/keyboard
  controls and snapshot ghost trails, automatic bi-directional `[[Backlinks]]`
  with access-checked "Referenced by" lists, clean Markdown export (`.md`) on
  cards/notes/messages/to-dos, per-project tool toggles, and Save/Start from
  Project Templates.
- **GitHub sync, outbound webhooks, client access & share links.** Link GitHub
  PRs/issues to cards with HMAC-verified `POST /webhooks/github/:project_id`
  sync (live PR/CI badges + automatic move to Done on merge), per-project
  HMAC-signed outbound webhooks with SSRF protection for composable apps,
  first-class `client` membership role with strict `visible_to_clients`
  isolation in `Access`, and revocable/expiring SHA-256 public share links
  (`/s/:token`).
- **Basecamp importer, 30-day Trash bin, Owner Ops & keyboard chords.** Soft-delete
  30-day Trash bin (`/projects/:id/trash`) with restore, permanent delete, and
  nightly `PurgeTrashJob`, Basecamp JSON importer via CLI
  (`bin/cairn import basecamp`) and `/admin/import`, owner-only Ops & Backup
  dashboard (`/admin`) with live DB/storage/queue/connector health, FTS5
  rebuild, and 1-click `.tar.gz` backup download, plus `?` shortcuts modal and
  `g <key>` global navigation chords.

## 0.3.0 (2026-12-08)

Full Basecamp tool parity: Docs & Files Vault, Schedule/Calendar, Automatic Check-ins, and task/board workflow upgrades.

- **Docs & Files Vault.** Nested project folders (up to 8 levels with circular
  parent protection), direct multi-file uploads served through Cairn's
  access-checked `/files` pipeline, external links (`http`/`https` only),
  Grid preview and List views with manual drag ordering, filtering and sorting,
  comments/reactions/bookmarks/search on files and links, and automatic
  revision history with line diffs and 1-click restore on published notes.
- **Schedule / Calendar.** Project and cross-project 6-week rolling calendar
  grid and Agenda views, recurring and multi-day events with attendees,
  automatic projection of Card, To-do, and Step due dates onto the calendar,
  and revocable SHA-256 tokenized RFC 5545 `.ics` calendar subscription feeds.
- **Automatic Check-ins.** Scheduled recurring async questions per project
  (daily, weekdays, weekly, biweekly, monthly) powered by Solid Queue with
  idempotent notification delivery, chronological answer digests with Lexxy
  rich text, reactions and comments, plus HTTP API and MCP tools
  (`list_check_ins`, `answer_check_in`) so coding agents can answer check-ins
  alongside human members.
- **Task & board workflow upgrades.** Named to-do list groups with drag-and-drop,
  recurring to-dos and cards that automatically spawn the next occurrence on
  completion, on-hold/blocked status with reasons across cards, to-dos and
  `Next`, cross-project Move & Duplicate with dual-project access checks, and
  transactional multi-select Bulk Actions on boards and to-do lists.

## 0.2.0 (2026-12-08)

UI/UX redesign, Lexxy rich-text editor, global navigation tools, and team collaboration upgrades.

- **UI/UX polish & themes.** Refined dark-mode surface hierarchy with a
  `System | Light | Dark` theme switcher, scroll-separated header, enriched
  Projects index (`Grid | List` toggle, live filter, counts and avatars),
  folded completed to-dos and calm inline `+ Add a to-do` rows, equal-height
  scrolling board columns with collapsible lanes, richer card tiles with mini
  progress bars and quick-peek slide-over drawer, inline due-date editing,
  drag handles replacing arrow buttons on card steps and notes, and a fix for
  open menus closing during live Turbo morph refreshes (#33).
- **Lexxy rich-text editor.** Replaced Trix with Lexxy across cards, to-dos,
  messages, notes and comments: syntax-highlighted code blocks, tables,
  highlights, and Markdown shortcuts/paste while preserving `@mentions`,
  direct file uploads, size limits, and strict HTML sanitization.
- **Command palette, bookmarks, inbox & scratchpad.** Global `Cmd+K` / `/`
  command palette (`GET /jump`), universal Bookmarks (`My Bookmarks`), unified
  in-app Notifications inbox with live unread counts and `Mark all read`,
  private Personal Notes (`My notes`) with 1-click promotion to a project
  card or note, and a mobile PWA bottom navigation bar.
- **Collaboration & card-table tools.** Partnership voting/approvals on cards
  and messages with quorum tracking, lightweight emoji reactions (boosts) on
  messages, notes, cards and comments, project-scoped card labels (also
  exposed in the Agent API), message categories with a "Notify specific
  people" picker, and per-item subscribe/mute controls wired into `Notifier`.

## 0.1.0 (2026-12-05)

The first version: every feature marked v1 in `docs/PLAN.md` section 3.

- **Accounts.** The first visit creates the owner; people join by invite
  link.
- **Projects.** Create, rename and archive a project and choose who is on
  it. Its home shows its boards, to-do lists and messages.
- **Boards and cards.** Columns of cards you drag between columns and
  reorder, live for everyone looking. A card has a formatted description,
  assignees, a due date and steps.
- **To-do lists.** To-dos with assignees, due dates, notes and completion.
- **Messages and notes.** A message board and longer notes, with drafts.
- **Comments, mentions and attachments** on cards, to-dos, messages and
  notes. Files are stored on local disk.
- **Your work.** Your assignments across every project, an activity feed
  per project, and a "what is next" view across projects.
- **Agents as members.** Each person adds and revokes their own agents. An
  agent reads, comments, creates and moves cards and ticks to-dos through
  the HTTP API and the MCP endpoint, on a project only while its owner is.
- **Starting agent work.** Assigning a card or to-do to an agent queues
  work for a connector on its owner's machine (the connector is in the
  techat repository).
- **Notifications.** Phone push through the installed web app, and email
  through your own SMTP server.
- **Search** across everything you can see.
- **Running it.** A Docker image and compose file, a Cloudflare Tunnel
  guide, and `bin/cairn backup` and `restore`.
