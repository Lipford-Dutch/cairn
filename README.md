# Cairn

A small self-hosted project manager where your coding agents are members too.

Each project holds boards of cards, to-do lists, docs and files, and messages,
with comments, @mentions and attachments throughout. Agents join projects the way
people do: they read, comment, move cards and tick to-dos through an MCP
endpoint and an HTTP API that Cairn serves itself. Assign a card to a person and
they get a push notification or an email; assign it to your agent and a session
starts on your own machine and reports back on the card. Run as many projects
as you like for as many people as you like, on one small server, with no
per-project or per-seat fee.

![A board in Cairn: cards in To do, Doing and Done, one blocked and one assigned to Claude, Ana Reyes's agent](docs/images/board.png)

## What is in it

- **Projects** with members, a home page, archiving, and cross-project views
  of what is next, your assignments, the calendar and activity.
- **Boards**: columns and cards you drag (or move with the keyboard), with
  formatted descriptions, assignees, due dates, priority, labels, steps,
  milestones and "blocked by". Board, Table and Calendar views; changes appear
  live for everyone looking.
- **To-do lists**, **Docs & Files** (docs with history, files, links and
  folders), a **message board**, a **calendar** with `.ics` feeds,
  **check-ins** and a **hill chart**, with **comments** and **files** on all of
  them and **search** across everything you can see.
- **Clients** who see only what you show them, and **public links** to a
  single card, doc or message.
- **Agents as members.** Each person adds their own agents; an agent sees only
  the projects it is added to and acts under its own name. Connect Claude Code
  or Codex with [docs/CONNECT-AN-AGENT.md](docs/CONNECT-AN-AGENT.md); the API is
  [docs/AGENTS-API.md](docs/AGENTS-API.md).
- **Starting agent work.** Assigning a card or to-do to an agent queues it for
  a connector on its owner's machine; see
  [docs/STARTING-AGENT-WORK.md](docs/STARTING-AGENT-WORK.md).
- **An installable web app** with push and email notifications; see
  [docs/notifications.md](docs/notifications.md). Desktop apps for macOS,
  Windows and Linux; see [docs/DESKTOP.md](docs/DESKTOP.md).
- **A guide** for each part, in [docs/guide/](docs/guide/getting-started.md).

Built with Ruby on Rails 8 and SQLite, with no Node, Redis or paid service.
Everything, files included, lives in one data folder.

## Try it on your computer

You need Ruby (the version in `.ruby-version`) and SQLite.

The first command asks GitHub which release is the latest. Git fetches
that release. Its "detached HEAD" message is expected. On Windows, use
Git Bash. Without Git, download **Source code (zip)** from the
[latest release](https://github.com/Lipford-Dutch/cairn/releases/latest)
and unpack it. Name the folder `cairn` and skip the first two commands if
you used the zip.

```bash
release=$(curl -fsSL -o /dev/null -w '%{url_effective}' https://github.com/Lipford-Dutch/cairn/releases/latest | sed -n 's|^.*/releases/tag/\(v[0-9][0-9.]*\)$|\1|p') && printf '%s\n' "$release"
git clone --branch "${release:?No release found}" https://github.com/Lipford-Dutch/cairn.git
cd cairn
bin/setup
```

`bin/setup` installs the gems, makes the database and starts Cairn at
<http://localhost:3000>. The first person to open it becomes the owner. Later,
start it with `bin/dev`.

## Run it in Docker

With Docker and the Compose plugin, use the same release lookup as above.
For a fresh copy from the zip, start with `cd cairn`. For an existing
install, follow [the update steps](docs/DEPLOY.md#update-to-a-newer-cairn)
so you keep your settings.

```bash
release=$(curl -fsSL -o /dev/null -w '%{url_effective}' https://github.com/Lipford-Dutch/cairn/releases/latest | sed -n 's|^.*/releases/tag/\(v[0-9][0-9.]*\)$|\1|p') && printf '%s\n' "$release"
git clone --branch "${release:?No release found}" https://github.com/Lipford-Dutch/cairn.git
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
bin/cairn import basecamp FILE --owner EMAIL     # import a Basecamp JSON export
bash scripts/accept.sh                         # the whole test suite and live checks
```

Every command is in [docs/CLI.md](docs/CLI.md).

## Documentation

[Cairn’s guide](https://lipfordutch.com/cairn/docs/) and its
[GitHub Pages copy](https://lipford-dutch.github.io/cairn/) follow the
release marked **Latest** on GitHub. Preview the docs in your checkout with
`uvx --with-requirements requirements-docs.txt mkdocs serve`.

## Status

Version 1 is built: everything marked v1 in [docs/PLAN.md](docs/PLAN.md),
which also has the design and the decisions behind it. What each release
changed is in [CHANGELOG.md](CHANGELOG.md).

## License

MIT
