---
name: skeptic-env
description: "How a skeptical reviewer builds, runs, seeds and attacks Cairn. Read by the skeptic-review skill; not a workflow on its own."
---

# skeptic-env — cairn

A small self-hosted project manager on Rails 8.1 and SQLite: projects hold
boards of cards, to-do lists, messages and docs, with comments and
attachments; agents are members through an HTTP API and an MCP endpoint, and
assigning work to an agent queues a request for a connector. "Done" is every
row marked v1 in `docs/PLAN.md` section 3 working, with `scripts/accept.sh`
passing.

## Stack and commands

```bash
bin/setup --skip-server        # gems and the database (Ruby from .ruby-version; a 3.4.x is fine for tests)
bash scripts/accept.sh         # the gate (rubocop, brakeman, tests, system tests) and the live checks
bin/rails test path/to/file_test.rb
bin/rails test:system          # headless Chromium
bin/rubocop && bin/brakeman --no-pager
bash scripts/docker-check.sh   # builds and proves the Docker image, backup and restore; needs Docker
uvx --with-requirements requirements-docs.txt mkdocs build --strict -d "$(mktemp -d)"   # the docs site
```

Run it by hand on a scratch install, never on real data:

```bash
export CAIRN_DATA="$(mktemp -d "${TMPDIR:-/tmp}/cairn-review.XXXXXX")"
bin/rails db:prepare
printf '%s\n' 'a-long-scratch-password' | bin/cairn user add --name "Olive" --email olive@example.com   # the first is the owner
bin/cairn agent add --owner olive@example.com --name "Claude"     # prints its token once
bin/dev -p <a free port>
```

Scratch data: `CAIRN_DATA` moves the databases, stored files and push keys.
`scripts/fake_services.rb` is a stand-in push service and mail server, as
`accept.sh` uses it. Name scratch folders and remove only what you made.

## Platforms

| Platform | Ships | Review on | Notes |
|---|---|---|---|
| Linux | Docker image, from source, desktop app (`.deb`, `.AppImage`) | a Linux machine | Docker needed for `docker-check.sh` |
| macOS | desktop app (Apple silicon), Docker, from source | a Mac | CI there runs only by hand |
| Windows | desktop app | read for it | the release job starts the bundled server there (`scripts/desktop-smoke.sh`) and presses buttons that ask in the app's window (`scripts/desktop-window-check.sh`, a build of its own); nothing opens the installed app |

The desktop app (`docs/DESKTOP.md`): build it as the jobs in
`.github/workflows/release-desktop.yml` do and run the built app with `HOME`
(and `XDG_*`) in a scratch folder; a real workspace may be on the machine.
`cargo test` in `desktop/src-tauri`. Only one copy runs per signed-in person,
so it hands over to a real Cairn that is already open.

## What to attack

- **Who can see what.** Access is by project membership, checked in the models
  for the member acting, person or agent. A project's boards, cards, steps,
  to-dos, messages, docs, drafts, comments, attachments, activity, search
  hits, mentions, notifications, push and email reach only its members. Try
  every read and write by URL, by form post, by Turbo stream, by `/api`, by
  MCP tool, and by what a broadcast, a push or an email carries; as owner,
  member, non-member, a removed member, an agent, a read-only agent, a revoked
  agent and signed out. Drafts are their author's alone.
- **Tokens.** Agent tokens, connector tokens, invite and reset links, session
  cookies: hashed, shown once, never in a log or a URL path, dead at once on
  revoke, never accepted on the other kind's routes. A read-only agent against
  every write.
- **Starting work.** Only an agent's owner, or a person the owner allowed by
  name, starts it, by assigning a card or to-do. Cairn sends text and nothing
  else: no command, path or flag. The connector routes against
  `docs/CONNECTOR-API.md` (the same contract techat serves): take, started,
  finished, declined, a revoked connector mid-wait, a request cancelled when
  the assignment changes.
- **Stored text and files.** Action Text bodies and comments rendered safely
  (script, event handlers, `javascript:` links, hostile attachments, SVG);
  uploads served safely with `CAIRN_MAX_FILE_MB` enforced; file names never
  reach a path or header.
- **Data.** Moving a card between columns and boards and reordering at once
  from two sessions; the same action twice; deleting a project, board, list or
  member with things assigned to them; mentions of someone who then leaves;
  search (`bin/cairn search rebuild`) agreeing with the records after edits
  and deletes.
- **A real browser.** The restyled v2 UI: every page at phone, tablet and wide
  widths, both colour schemes, keyboard only, drag and drop on a board, the
  installed web app and service worker, long names and long words.
- **Operations.** Every command in `README.md` and `docs/DEPLOY.md` as typed,
  in order, from a fresh shell. Backup while writing; restore of a crafted
  archive (`..` paths, symlinks, another app's database); `--replace` keeps a
  safety copy; a backup made under the old name (pmb) still restores; a
  setting that cannot work stops the start; `CAIRN_HOSTS`, `CAIRN_URL` and
  `CAIRN_TRUSTED_PROXIES` behind a proxy.
- **Connected apps** (`docs/LINK.md`): pairing codes used twice or at once,
  replayed and badly signed pushes, a connection token on other routes, and
  the error a peer gets in production mode, not only in tests.
- **Desktop app.** A clean machine with no Homebrew or system Ruby; killed and
  started again; opened twice; switched between local and remote quickly.
- **Abuse.** Sign-in limits, API limits, a slow push service or mail server.
- Standing list for anything that writes files: two processes writing the same
  file at once; a symlink swapped in; names with `..`, a leading dot, a
  trailing space, NFC against NFD, case-only differences; a kill in the middle.

## Traps

- The connector program lives in the techat repository; Cairn ships none.
  Test the connector routes with `curl`.
- SMTP unset means email notifications are off, not broken.
- Old `PMB_*` settings are not read, on purpose; tokens made before the rename
  still work (looked up by digest).
- Open issues #26 and #28 are known; do not report them again.
- `docs/DESIGN.md` is the Cairn v2 design; the restyle (the nine commits
  before `ee6af43`) had no edge-case pass, so judge the UI against that file.

## Earlier rounds

M6, M8 and M9 each had an edge-case thread before merging.

- 2026-12-22, main at ef3365c (before v0.6.0), Linux and macOS,
  worklog/reports/cairn-review-2026-12-22.md, issues #125 to #137
- 2026-12-05, main at ee6af43, worklog/reports/cairn-review-2026-12-05.md, issues #38 to #51
