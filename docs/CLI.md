# The cairn command

`bin/cairn` does two jobs. On the server it looks after that Cairn: people,
agents, the search index, backups, imports and the calendar. From anywhere
else it works in a Cairn over its [API](AGENTS-API.md), as a person or an
agent, and needs Ruby and nothing else: no gems, no database. Clone the source
and run `bin/cairn`, or put a link to it on your path.

`bin/cairn help` lists everything; `bin/cairn version` prints the version.

## On the server

These load Cairn itself, so run them where Cairn runs. In Docker, prefix them
with `docker compose exec cairn` while it runs, and with
`docker compose run --rm -T cairn` while it is stopped, as it has to be for
`restore`; see [Deploying](DEPLOY.md).

```bash
bin/cairn user add --name NAME --email EMAIL      # add a person (the first is the owner); asks for a password
bin/cairn user list                               # list members
bin/cairn user passwd --email EMAIL               # set a person's password
bin/cairn user restore --email EMAIL              # let a removed person sign in again
bin/cairn user owner --email EMAIL                # make this person the owner; the owner becomes a member
bin/cairn agent add --owner EMAIL --name NAME [--read-only]   # add an agent; prints its token once
bin/cairn agent list                              # list agents and whose they are
bin/cairn agent rotate ID                         # a new token for an agent, printed once
bin/cairn agent revoke ID                         # revoke an agent; its token stops working
bin/cairn search rebuild                          # drop and refill the search index
bin/cairn backup FILE                             # databases, files and push keys in one .tar.gz (- for stdout)
bin/cairn restore FILE [--replace] [--keep-connections]   # restore one (- for stdin); a safety copy is kept
bin/cairn import basecamp FILE --owner EMAIL      # import a Basecamp JSON export as a new project
bin/cairn calendar rezone --from ZONE [--apply]   # after changing CAIRN_TIME_ZONE, keep events at their clock time
```

A restore pauses connected apps and webhooks unless `--keep-connections` is
given, in case the install is a copy. `calendar rezone` only shows what it
would move until `--apply`; ZONE is the old zone (UTC if it was never set).

A restore is refused while Cairn runs on the same data folder: stop the server
first. One that is interrupted is finished the next time Cairn, or any of the
commands above, starts. If that cannot be done they all stop with the reason;
put it right, or restore over it with `bin/cairn restore FILE --replace`, from
the same backup or the safety copy in `safety/` in the data folder. The push
keys come from the backup too, so a device that turned notifications on after
it was made has to do so again. Let an interrupted restore finish before going
back to an older version. [Deploying](DEPLOY.md#restore) has the steps.

## Sign in

Make a token on the **Agents** page (under **Your personal access tokens**, or
use an agent's token), then:

```bash
bin/cairn login --url https://cairn.example.com    # asks for the token
```

It checks the token and saves it in `~/.config/cairn/profiles.json`, which only
you can read. `--profile NAME` keeps more than one. Instead of signing in, a
script can set `CAIRN_URL` and `CAIRN_TOKEN`, or pass `--url` and `--token`
(others on the machine can see a token passed that way while it runs).

A saved token is sent only to the address it was saved with, and a redirect is
never followed.

## Use it

From any machine, once signed in:

```bash
bin/cairn projects
bin/cairn board list 1
bin/cairn card list 1                    # the first 200; --cursor C goes on from next_cursor
bin/cairn card list 1 --all              # every card, all pages as one list
bin/cairn card create 2 "Fix the login page" --description "It 500s on a blank email." --due 2026-12-20
bin/cairn card update 7 --priority urgent  # urgent, high, normal or low; --priority "" clears it
bin/cairn card show 7 --markdown
bin/cairn card move 7 4                  # to column 4
bin/cairn card comment 7 "On it."
bin/cairn todo done 12
git log -5 --oneline | bin/cairn note create 1 "What changed" --body -
bin/cairn file upload 1 plan.pdf
bin/cairn events --follow                # a line of JSON for each thing that happens
bin/cairn work next --wait 25            # take the next work an agent was asked to do
bin/cairn work report 31 CLAIM finished --message "Done in the sign-in controller."
bin/cairn work report 31 CLAIM failed --exit-status 2 --message "Tests fail on main."
bin/cairn work show 31                   # see whether it was cancelled, by whom and why
bin/cairn api GET /api/assignments       # any call the API has
bin/cairn projects --help                # all of it
```

Answers are JSON. `board`, `card`, `todo`, `note` and `file list` give a page of
up to 200 with its `next_cursor`; `--cursor` goes on from there, and `--all`
fetches every page and prints them as one `{"data": [...]}`.

It exits 0 when done, 1 when Cairn refused or could not be reached, and 2 when
the command was not one it knows. A `work report` Cairn refuses, such as one on
work that was cancelled, exits 1 with Cairn's reason.

## MCP over stdin and stdout

`bin/cairn mcp` is for a program that can start an MCP server but not call one
over HTTP. It passes each message to the Cairn you signed in to:

```json
{ "mcpServers": { "cairn": { "command": "/path/to/cairn/bin/cairn", "args": [ "mcp" ] } } }
```
