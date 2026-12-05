# Cairn

A small self-hosted project manager
for a few people who run many projects and work with coding agents. A project
holds boards of cards, to-do lists, and messages and notes, with comments and
attachments. Agents are members: they read, comment, move cards and tick
to-dos through an MCP endpoint and an HTTP API the app serves itself, and
assigning a card or to-do to an agent starts a session on its owner's machine
through a connector. Built with Ruby on Rails 8 on SQLite. "Done" for v1 is
every row marked v1 in `docs/PLAN.md` section 3 passing `scripts/accept.sh` on
Linux and macOS.

## Status
M0 to M12 done: the Rails 8.1 app, CI and `scripts/accept.sh`; sign-in, first-run owner, invites; projects, membership and the access check; boards, cards and steps; to-do lists; messages and notes with drafts; comments, mentions and attachments; assignments, activity and the cross-project view; agents as members with the HTTP API and the MCP endpoint; work requests and the connector API; the installed web app with push and email notifications; search; the Docker image, compose file and tunnel guide, with backup and restore. Issue #29 restyled the UI to the Cairn design and named it Cairn in the UI; issue #30 renamed the command, the module and the settings to Cairn. The Cairn v2 design system spec (`docs/DESIGN.md`, aligned with `docs/PLAN.md`) is finalized and ready for the pre-deployment v2 UI polish pass. Skeptical review round 1 (2026-12-05, main at `ee6af43`) fixed issues #38 to #51 (the connector long poll, duplicate work requests, a removed person's agent keeping access, restore and backup checks, phone-width overflow, concurrent completes and publishes, boot settings, the boards guide, the "0" id, `bin/dev`) and its weaknesses; open: the step drag handle that `docs/DESIGN.md` names in place of the ↑/↓ arrows, and the CI trigger gap for root Markdown, left for the maintainers. Last touched 2026-12-05. Issues #1 to #13 are M0 to M12.

## Commands
```bash
bin/setup                # install gems, prepare the database, then start bin/dev
bin/setup --skip-server  # the same without starting the server
bin/dev                  # serve on localhost:3000 (bin/dev -p PORT for another port)
bin/rails test           # unit, controller and integration tests
bin/rails test:system    # system tests in headless Chrome
bin/rubocop              # lint
bin/brakeman             # security scan
bin/cairn version          # the command-line entry point
bin/cairn user add --name NAME --email EMAIL  # add a person (the first is the owner); password on stdin
bin/cairn search rebuild   # drop and refill the search index from the records
bin/cairn agent add --owner EMAIL --name NAME [--read-only]  # add an agent; prints its token once
bin/cairn backup FILE      # databases, files and push keys in one .tar.gz (- for stdout)
bin/cairn restore FILE [--replace]  # restore one (- for stdin); a safety copy is kept
bash scripts/docker-check.sh  # build and prove the Docker image (slow; not in CI)
bash scripts/accept.sh   # the acceptance: the whole gate, run by CI
```

## Pointers
- `docs/PLAN.md` — goal, feature matrix, architecture, contract, milestones, decisions.
- `docs/DESIGN.md` — how Cairn looks and talks: colors, type, layout, components and words.
- `docs/RESEARCH.md` — background, with a list of what was and was not checked.
- The docs site is built from `docs/` by MkDocs (`mkdocs.yml`) and published on every push to `main`; preview with `uvx --with-requirements requirements-docs.txt mkdocs serve`.
- Sister project: `techat` (same organisation), a chat with the same idea of
  agents as members. Cairn speaks the same connector API so one connector serves both.

## Conventions & Gotchas
- Rails 8.1 the way it ships: Hotwire with import maps (no Node), SQLite for the
  database, queue, cache and cable (no Redis, no Postgres), Minitest, the
  built-in authentication generator, Action Text and Active Storage on local
  disk. Prefer the Rails convention over a cleverer structure, and give a reason
  in `docs/PLAN.md` section 4 before adding a gem.
- `.ruby-version` is the Ruby for CI and production. A local Ruby 3.4.x older
  than it is acceptable for running tests only.
- Business rules live in models and plain Ruby objects. The web UI, the HTTP API
  and the MCP endpoint call the same code, and access is checked there for the
  member acting, person or agent.
- Agents are members, not a bolt-on. Each agent belongs to the person who added
  it; its owner revokes it, and only its owner can start it working unless they
  allow others by name.
- Starting work runs a program on someone's machine, so Cairn supplies text and
  nothing else. Folder and command come from the connector's local config. Never
  put a command, path or flag in what is sent to a connector.
- Do not copy code from Fizzy or any other 37signals product. Fizzy's source is
  public under the O'Saasy licence, which is not MIT; read it for ideas only.
  Cairn is its own design and does not imitate Basecamp's name, look or wording.
- Nothing in the build or at runtime may need a paid service.
- Stands alone: it installs and runs without techat or any other project. Starting agent work needs a
  connector, which lives in the techat repository; everything else works without it.
- One milestone = one issue = one branch = one PR = one worker thread in its own worktree.
- Commits: `<type>: <description>`. The author is the person who ran the
  session; no tool credits and no co-author trailers.

## Not in v1
None of these is ruled out for good; each is simply not part of the first version.
- A hosted or managed service.
- A native mobile or desktop app. In v1 the installed web app is the client.
- Gantt charts, portfolios, time tracking, single sign-on.

## Never
- Chat. That is techat.
- Per-seat or per-project limits.
