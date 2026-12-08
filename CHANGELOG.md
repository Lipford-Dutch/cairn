# Changelog

What changed in each version of Cairn. Versions follow
[Semantic Versioning](https://semver.org); until 1.0 a minor version may
change what an earlier one did.

## Unreleased

- **A new editor.** Formatted text uses Lexxy in place of Trix: code blocks
  with syntax highlighting, tables, highlights, and Markdown shortcuts and
  paste. Mentions, files and the size limit work as before, and rendered
  text is cleaned as strictly as before.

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
