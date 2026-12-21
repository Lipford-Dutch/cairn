# The cairn command

`bin/cairn` does two jobs. On the server it looks after that Cairn: `user`,
`agent`, `search`, `backup`, `restore`, `import` and `calendar`
([Deploying](DEPLOY.md)). From anywhere else it works in a Cairn over its
[API](AGENTS-API.md), as a person or an agent. This page is about the second.

It needs Ruby and nothing else: no gems, no database. Clone the source and run
`bin/cairn`, or put a link to it on your path.

## Sign in

Make a token at `https://cairn.example.com/connect`, then:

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
