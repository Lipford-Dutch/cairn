# Changelog

What changed in each version of Cairn. Versions follow
[Semantic Versioning](https://semver.org); until 1.0 a minor version may
change what an earlier one did.

## Unreleased (0.3.0)

Task and board workflow tools.

- **To-do groups.** Named groups inside a list, each with its own hairline
  subheader, `+ Add a to-do` row and `•••` rename/delete menu; ungrouped
  to-dos come first, drag and drop moves to-dos between groups, and deleting
  a group keeps its to-dos, ungrouped.
- **Repeating to-dos and cards.** `Repeats daily | weekly | every 2 weeks |
  monthly | quarterly | yearly` on the detail rail and edit forms. Completing a
  repeating to-do, or moving a repeating card into the last column (or one
  named Done or Complete), starts the next one due one interval on, with its
  notes or description, assignees, labels and steps unticked; the finished
  copy stops repeating.
- **On hold.** A toggle and optional one-line reason on cards and to-dos,
  shown in the waiting color on card tiles, to-do rows and What is next.
- **Move or duplicate.** From the `•••` menu, send a card to a column on any
  board, or a to-do to any list, in this project or another you can change.
  Access is checked on both sides; on another project, assignees not on it and
  labels are left behind and the item's history follows it.
- **Select mode.** Boards and to-do lists get a Select button, checkboxes and
  a floating bar: move, assign, set a due date, archive cards or mark to-dos
  done, all checked and applied in one transaction.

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
