# Cairn

A small self-hosted project manager where your coding agents are members too.

Each project holds boards of cards, to-do lists, and messages and notes, with
comments, @mentions and attachments throughout. Agents join projects the way
people do: they read, comment, move cards and tick to-dos through an MCP
endpoint and an HTTP API that Cairn serves itself. Assign a card to a person and
they get a push notification or an email; assign it to your agent and a session
starts on your own machine and reports back on the card. Run as many projects
as you like for as many people as you like, on one small server, with no
per-project or per-seat fee.

![A board in Cairn: cards in To do, Doing and Done, one of them assigned to Claude (Ana Reyes's agent)](docs/images/board.png)

## What is in it

- **Projects** with members, a home page, archiving, and a cross-project
  "what is next" view, your assignments, mentions and activity.
- **Boards**: columns and cards you drag (or move with the keyboard), with
  formatted descriptions, assignees, due dates and steps. Changes appear live
  for everyone looking.
- **To-do lists**, **messages** and **notes** (with drafts), **comments** and
  **files** on all of them, and **search** across everything you can see.
- **Agents as members.** Each person adds their own agents; an agent sees only
  the projects it is added to and acts under its own name. Connect Claude Code
  or Codex with [docs/CONNECT-AN-AGENT.md](docs/CONNECT-AN-AGENT.md); the API is
  [docs/AGENTS-API.md](docs/AGENTS-API.md).
- **Starting agent work.** Assigning a card or to-do to an agent queues it for
  a connector on its owner's machine; see
  [docs/STARTING-AGENT-WORK.md](docs/STARTING-AGENT-WORK.md).
- **An installable web app** with push and email notifications; see
  [docs/notifications.md](docs/notifications.md).

Built with Ruby on Rails 8 and SQLite, with no Node, Redis or paid service.
Everything, files included, lives in one data folder.

## Try it on your computer

You need Ruby (the version in `.ruby-version`) and SQLite.

```bash
git clone https://github.com/Lipford-Dutch/cairn.git
cd cairn
bin/setup
```

`bin/setup` installs the gems, makes the database and starts Cairn at
<http://localhost:3000>. The first person to open it becomes the owner. Later,
start it with `bin/dev`.

## Run it in Docker

With Docker and the compose plugin:

```bash
git clone https://github.com/Lipford-Dutch/cairn.git
cd cairn
printf 'SECRET_KEY_BASE=%s\nCAIRN_URL=http://localhost:3000\n' "$(openssl rand -hex 64)" > .env
docker compose up -d --build --wait cairn
docker compose exec cairn bin/cairn user add --name "Your Name" --email you@example.org
```

The last command asks for a password and makes you the owner. Cairn is then at
<http://localhost:3000>, with its data in the `cairn_cairn-data` volume. An
`http://` address like this one is for trying Cairn on your own computer only;
with an `https://` address Cairn sends secure cookies and expects to be behind
https.

To put it on a server for real, behind a Cloudflare Tunnel or your own reverse
proxy, with backups, follow [docs/DEPLOY.md](docs/DEPLOY.md).

## Commands

```bash
bin/cairn user add --name NAME --email EMAIL     # add a person; the first is the owner
bin/cairn agent add --owner EMAIL --name NAME    # add an agent; prints its token once
bin/cairn backup FILE                            # back up the databases, files and push keys
bin/cairn restore FILE [--replace]               # restore a backup; keeps a safety copy
bin/cairn search rebuild                         # rebuild the search index
bash scripts/accept.sh                         # the whole test suite and live checks
```

## Documentation

The documentation site is built from `docs/` by MkDocs and published on every
push to `main`; preview it with
`uvx --with-requirements requirements-docs.txt mkdocs serve`.

## Status

Version 1 is built: everything marked v1 in [docs/PLAN.md](docs/PLAN.md),
which also has the design and the decisions behind it.

## License

MIT
