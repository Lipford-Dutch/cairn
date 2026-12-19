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
M0 to M12 (`v0.1.0`) and `v0.2.0` through `v0.4.1` shipped: the Rails 8.1 app on SQLite with Hotwire/import maps and Lexxy rich text; sign-in, first-run owner, project/role-scoped invites, and SMTP password reset; projects, Project Folders, membership (`member` and `client` roles), and the single `Access` check; Project Hub Tool Card Gallery with Boards (`Board | Table | Calendar` views, Quick-Peek Drawer, step drag handles, filters, bulk ops), To-do lists (groups, recurring, on-hold), Docs & Files Vault (folders, files, links, note revisions, client visibility), Message Board & Notes (drafts, votes, reactions, `[[Backlinks]]`), Schedule/Calendar (`.ics` feeds), Automatic Check-ins, and Hill Charts; Agents as members with HTTP API, MCP endpoint, and Agent Command Center (connector live telemetry, automations); GitHub sync, outbound webhooks, and revocable public share links (`/s/:token`); Basecamp JSON importer, 30-day Trash bin, and Owner Ops dashboard (`/admin`); persistent bottom dock shell, `Cmd+K` / `Ctrl K` command palette, profile avatars, and local relative timestamps. Unreleased: opt-in Connected apps (Link v1, issue #64, `docs/LINK.md`). Last touched 2026-12-19. Issues #1 to #13 are M0 to M12.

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
bin/cairn import basecamp FILE      # import a Basecamp JSON export into a project
bin/cairn login --url URL  # use a Cairn somewhere else (docs/CLI.md); no Rails
bash scripts/docker-check.sh  # build and prove the Docker image (slow; not in CI)
bash scripts/accept.sh   # the acceptance: the whole gate, run by CI
```

## Pointers
- `docs/PLAN.md` — goal, feature matrix, architecture, contract, milestones, decisions.
- `docs/DESIGN.md` — how Cairn looks and talks: colors, type, layout, components and words.
- `docs/RESEARCH.md` — background, with a list of what was and was not checked.
- `docs/LINK.md` — Connected apps (Link v1); the contract is copied in `config/link_v1/` from the `link-protocol` repo.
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
- What a program can do is declared once, in `lib/cairn/operations/`. A new web
  route that writes needs an operation there or a reason in
  `Cairn::Operations::Exemptions`; a test checks.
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
