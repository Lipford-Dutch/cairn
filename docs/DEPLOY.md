# Deploying Cairn

This guide puts Cairn on a Mac with Docker (Colima), reached from anywhere
through a Cloudflare Tunnel, and operated over ssh with no one at its screen.
Every step is a command you paste into a terminal, in order. A few steps happen
in the Cloudflare dashboard in a browser on any computer; they are marked.

Written and tested for a Mac Studio (Apple silicon) running macOS, zsh and
Colima, with Homebrew at `/opt/homebrew`. The same files work on any machine
with Docker and the compose plugin, Linux included; only the Colima and
Homebrew notes are Mac-only.

Throughout, `cairn.example.org` stands for the address you are giving Cairn and
`you@example.org` for your email address. Replace them as you paste.

What you end up with, in one folder (`~/cairn`, a clone of this repository):

- `compose.yml`: two containers. `cairn` publishes only to `127.0.0.1` on this
  machine; `cloudflared` shares its network (`network_mode: service:cairn`), so
  the tunnel reaches Cairn on its own `127.0.0.1:3000`, and Cairn knows a request
  came through the tunnel.
- `.env`: the settings and secrets, readable by you alone (mode 600).
- One named volume, `cairn_cairn-data`, mounted at `/data`: the databases, the
  stored files and the push keys. Nothing else in the containers matters.

## 1. Check the machine

ssh in, then make sure Homebrew's programs are on the path for this shell:

```zsh
export PATH="/opt/homebrew/bin:$PATH"
colima status
docker version --format 'docker {{.Server.Version}} on {{.Server.Arch}}'
docker compose version
git --version
```

`colima status` must say it is running, and `docker version` must name a
server (`arm64` on a Mac Studio). If Colima is not running: `colima start`.
To have it start when the Mac does: `brew services start colima`.

Cairn needs about 300 MB of memory while it runs and is limited to 1 GB (the
`mem_limit` in `compose.yml`), and cloudflared to 128 MB. Building the image
once needs about 2 GB free in Colima's virtual machine.

Pick the port Cairn publishes on this machine. It is only for you on this
machine (the tunnel does not use it); 3000 is the default. Check nothing else
has it:

```zsh
lsof -nP -iTCP:3000 -sTCP:LISTEN || echo "3000 is free"
```

If 3000 is taken, choose another free one and use it below as `CAIRN_PORT`.

## 2. Get the code

Open a terminal in your home folder. The first command asks GitHub which release is the latest. Git fetches
that release. Its "detached HEAD" message is expected. On Windows, use
Git Bash. Without Git, download **Source code (zip)** from the
[latest release](https://github.com/Lipford-Dutch/cairn/releases/latest)
and unpack it. If you used the zip, put the folder at `~/cairn` and go
to step 3.

```zsh
release=$(curl -fsSL -o /dev/null -w '%{url_effective}' https://github.com/Lipford-Dutch/cairn/releases/latest | sed -n 's|^.*/releases/tag/\(v[0-9][0-9.]*\)$|\1|p') && printf '%s\n' "$release"
git clone --branch "${release:?No release found}" https://github.com/Lipford-Dutch/cairn.git
cd ~/cairn
git log -1 --format='%h %s'
```

## 3. Write the settings

This makes `.env` readable by you alone and fills in a new random secret.
Paste it whole; change only the address and the time zone (and the port, if
3000 was taken).

```zsh
cd ~/cairn
(umask 077 && cat > .env <<EOF
# Cairn's settings (docs/DEPLOY.md). Keep this file private: mode 600.
SECRET_KEY_BASE=$(openssl rand -hex 64)
CAIRN_URL=https://cairn.example.org
CAIRN_PORT=3000
CAIRN_TIME_ZONE=America/New_York
EOF
)
chmod 600 .env
ls -l .env
```

`ls -l` must show `-rw-------`. What each setting is:

| Setting | Meaning |
|---|---|
| `SECRET_KEY_BASE` | Signs sign-in cookies and the references to files placed in formatted text, and locks the keys of connected apps (`docs/LINK.md`). Required, at least 64 characters. Changing it signs everyone out, makes files placed in notes, comments and descriptions show as missing, and stops every connected app until it is paired again. Keep a copy somewhere safe, apart from the backups: a backup does not hold it. There is no `master.key` and no credentials file. |
| `CAIRN_URL` | The address people use, `https://` and the name. Required. (An `http://` address turns secure cookies and https redirects off; it is only for trying Cairn on `localhost`.) Cairn answers only to this name (and any in `CAIRN_HOSTS`), and uses it in email links and as the push contact. |
| `CAIRN_PORT` | The port on `127.0.0.1` of this machine. Default 3000. |
| `CAIRN_TIME_ZONE` | Where you are, as an IANA name such as `America/New_York` or `Europe/London`: when "today" ends, when a due date is overdue, and what the times in the calendar and its `.ics` feeds mean. One zone for the whole install. Unset, it is `TZ`, else the machine's zone, which in the container is UTC. A name that is not a zone stops Cairn from starting, with a line in the log saying so. Changing it on an install that has events: see "Setting the time zone later" below. |
| `TUNNEL_TOKEN` | The Cloudflare Tunnel's token, added in step 6. |
| `CAIRN_HOSTS` | Other names Cairn should answer to, comma-separated. Usually unset. |
| `CAIRN_TRUSTED_PROXIES` | Addresses of a reverse proxy in front of Cairn (see "Without a tunnel" below). Unset with the tunnel. |
| `CAIRN_MAX_FILE_MB` | The largest file anyone may attach, default 25. Cloudflare's free plan refuses uploads over 100 MB, so keep it below that. |
| `CAIRN_SMTP_HOST`, `CAIRN_SMTP_PORT`, `CAIRN_SMTP_USERNAME`, `CAIRN_SMTP_PASSWORD`, `CAIRN_SMTP_FROM`, `CAIRN_SMTP_TLS` | Email notifications, off until `CAIRN_SMTP_HOST` is set; see [notifications.md](notifications.md). Push needs no setting. |
| `RAILS_MAX_THREADS` | How many requests Cairn answers at once (Puma's threads). Default 5. |
| `CAIRN_CONNECTOR_WAITS` | How many of those threads waiting connectors may hold, each for up to 25 seconds at a time. Default 2, leaving 3 for people; never more than `RAILS_MAX_THREADS` less one, whatever it says. Connectors past the limit still get their work, about 5 seconds later. With more than two connectors, raise both by the same number. See PLAN section 4, "The bounded wait". |
| `CAIRN_PULL_WAITS` | How many more of those threads programs waiting on `/api/events` or `/api/work/next` may hold. Default 1; with the connectors' it never takes the last thread. One past the limit is answered at once and asks again. |
| `RAILS_LOG_LEVEL` | Default `info`. |

To add email later, append the lines, then run `docker compose up -d --wait`:

```zsh
cat >> ~/cairn/.env <<'EOF'
CAIRN_SMTP_HOST=smtp.example.org
CAIRN_SMTP_USERNAME=cairn@example.org
CAIRN_SMTP_PASSWORD=the-password
CAIRN_SMTP_FROM=cairn@example.org
EOF
```

### Setting the time zone later

Cairn before `CAIRN_TIME_ZONE` took every calendar time as UTC. Once the zone is
set, events saved before then show shifted (10:00 as 5:00 in New York) and
all-day ones across two days. Take a backup (section 8), set the zone in `.env`,
then move them straight away, before anyone adds an event:

```zsh
cd ~/cairn
docker compose up -d --wait
docker compose exec cairn bin/cairn calendar rezone --from UTC
docker compose exec cairn bin/cairn calendar rezone --from UTC --apply
```

The first `rezone` only lists what would move; the second moves it, once. Events
imported from Basecamp with a UTC offset were already right; look for those in
the list and put them back by hand. To change zones again later, name the zone
you are leaving: `--from America/New_York`.

## 4. Build and start Cairn, without the tunnel

The image is built here from the clone, for this machine's processor
(`linux/arm64` on Apple silicon). The first build takes 5 to 10 minutes.

```zsh
cd ~/cairn
docker compose build cairn
docker compose up -d --wait cairn
docker compose ps
curl -fsS "http://127.0.0.1:$(grep '^CAIRN_PORT=' .env | cut -d= -f2)/up" && echo " cairn is up"
```

`docker compose ps` shows `cairn` as `healthy`. On every start Cairn creates or
updates its databases in the volume, and runs its background jobs inside the
same container.

## 5. Make the owner account, before anyone else can reach Cairn

Until Cairn has an owner, the first visitor gets a page to become the owner. That
is fine on your own computer and wrong on the internet: whoever opens the
address first would own your install. So make the owner here, from the
terminal, before the tunnel is started. In an ssh session with a terminal it
asks for the password twice and does not show it:

```zsh
cd ~/cairn
docker compose exec cairn bin/cairn user add --name "Your Name" --email you@example.org
docker compose exec cairn bin/cairn user list
```

Without a terminal (`ssh host 'command'`, or a script) there is no prompt:
the password is read as one line from standard input instead, which needs
`exec -T`. The commands below save the password in a file only you can read.
They pass the file to Cairn and remove it afterwards. Keep the password
off the command line so it stays out of the shell history and process list.

```zsh
cd ~/cairn
(
  umask 077 && read -rs 'pw?Owner password: ' && print -r -- "$pw" > ~/.cairn-owner-password
)
echo
docker compose exec -T cairn bin/cairn user add --name "Your Name" --email you@example.org < ~/.cairn-owner-password
rm ~/.cairn-owner-password
```

(Write the file however suits you, so long as it is mode 600; the `read`
line above is one way that keeps the password off the screen.)

It prints `Added Your Name <you@example.org> as the owner`, and the list shows
you with `owner`. (Moving an install from another machine instead? Restore its
backup now, as in "Restore" below, and skip this step: the backup holds its
owner.)

## 6. The Cloudflare Tunnel

**In the Cloudflare dashboard** (a browser on any computer, signed in to the
account that holds the domain), at the time of writing:

1. Open **Zero Trust**, then **Networks**, then **Tunnels**, and choose
   **Create a tunnel**.
2. Choose **Cloudflared**, name it `cairn`, and save.
3. On the install page, choose **Docker**. The command shown ends with
   `--token` and a long value starting `eyJ`. Copy only that value. Do not run
   the command; `compose.yml` runs cloudflared.
4. Go on to **Public hostnames** (sometimes **Route traffic**) and add one:
   subdomain `cairn`, domain `example.org`, path empty, service type **HTTP**,
   URL `127.0.0.1:3000`. Leave every other setting as it is. It is always
   `127.0.0.1:3000`, whatever `CAIRN_PORT` is, because cloudflared runs inside
   Cairn's own network.
5. Save. Cloudflare makes the DNS record itself.

**Back in the terminal**, add the token to `.env` without it appearing on
screen or in your shell history. Paste the token at the prompt and press
return:

```zsh
cd ~/cairn
read -rs 'token?Tunnel token: '; echo
print -r -- "TUNNEL_TOKEN=$token" >> .env; unset token
grep -c '^TUNNEL_TOKEN=eyJ' .env
```

The last line prints `1`. Now start the tunnel:

```zsh
docker compose up -d --wait cloudflared
docker compose ps
docker compose logs cloudflared | grep -i 'registered tunnel connection' | head -n 2
```

`.env` changed, and Cairn reads it too, so this also recreates the `cairn`
container. That is harmless (its data is in the volume), but it restarts Cairn:
`--wait` waits until Cairn is healthy again, and `docker compose ps` must show
`cairn` as `healthy` before you test anything. At least one `Registered tunnel
connection` line means the tunnel is up (if there is none yet, wait ten
seconds and run the `logs` line again). Then,
from this machine or any other:

```zsh
curl -sS -o /dev/null -w '%{http_code}\n' https://cairn.example.org/up
curl -sS -o /dev/null -w '%{http_code} %{redirect_url}\n' https://cairn.example.org/
```

The first prints `200`, the second `302 https://cairn.example.org/session/new`.
A `403` there means `CAIRN_URL` in `.env` does not name `cairn.example.org`; fix
it and run `docker compose up -d --wait`. A `502` or `1033` page from Cloudflare means the
public hostname's URL is not `127.0.0.1:3000` or Cairn is not running.
A `403` whose body is `error code: 1010` is Cloudflare's Browser Integrity
Check, not Cairn; see the next part.

### Let agents and connectors through

Agents, connectors and scripts are not browsers, and Cloudflare's **Browser
Integrity Check**, on by default, stops many of them before they reach Cairn:
they get `403` with the body `error code: 1010`, and nothing appears in Cairn's
log. Browsers are not affected, so the web app looks fine while every agent
fails. Turn the check off for Cairn's address only.

**In the Cloudflare dashboard**, at the time of writing: open the domain
(`example.org`), then **Rules**, then **Configuration Rules**, and create a
rule:

1. Name it `cairn: no browser check`.
2. Under "If incoming requests match", choose **Custom filter expression**:
   field **Hostname**, operator **equals**, value `cairn.example.org`.
3. Under "Then the settings are", add **Browser Integrity Check** and set it
   to **Off**.
4. **Deploy**.

Cairn still refuses every API and MCP request without a working token; the
browser check adds nothing for those. Then check from any machine, with a
made-up token, the way an agent calls:

```zsh
curl -sS -A 'Python-urllib/3.12' -w '\n%{http_code}\n' -H 'Authorization: Bearer cairn_not-a-real-token' https://cairn.example.org/api/projects
```

It must print Cairn's own refusal and `401`:

```
{"error":"A working agent token is needed: Authorization: Bearer <token>."}
401
```

`error code: 1010` and `403` mean the rule is not in effect yet: check the
hostname in it, and wait a minute after deploying.

The tunnel, its public hostname, its DNS record and this rule can also be made
with Cloudflare's API instead of the dashboard, by someone holding an API token
with rights to the account's tunnels and the zone's DNS and configuration
rules; Cloudflare's API documentation for Cloudflare Tunnel and Configuration
Rules has the calls. This guide uses the dashboard.

Open `https://cairn.example.org` in a browser and sign in.

## 7. Day to day

All from `~/cairn`:

```zsh
cd ~/cairn
docker compose ps                     # both running, cairn healthy
docker compose logs --tail 100 cairn    # the app's log
docker compose up -d --wait           # start both, or apply a changed .env
docker compose down                   # stop both; the volume and its data stay
```

After changing `.env`, `docker compose up -d --wait` recreates the
containers with the new settings (`restart` alone would keep the old ones).

### Update to a newer Cairn

[Take a backup](#8-backups) first. In a terminal, run `cd ~/cairn`.
These steps are for a Git checkout. If you used a zip, unpack the latest
release separately. Keep your settings and make sure the new copy uses
the same data volume before starting it.

If you used to update with `git pull`, your copy may be newer than the latest
release. Check before switching so you never start an older version on
updated data.

```sh
git fetch --tags
release=$(curl -fsSL -o /dev/null -w '%{url_effective}' https://github.com/Lipford-Dutch/cairn/releases/latest | sed -n 's|^.*/releases/tag/\(v[0-9][0-9.]*\)$|\1|p') && printf '%s\n' "$release"
git rev-list --count "refs/tags/$release..HEAD"
```

The second line prints the release name. If it prints nothing, check your
connection and try again. Stop if any command reports an error.

- **0**: go ahead with the update.
- **Any higher number**: your copy has changes the release does not include,
  so wait for the next release.

Continue in the same terminal so Git uses the release you just checked.

```sh
git checkout "$release"
```

Once Git has switched to the release, rebuild and restart Cairn.

```zsh
docker compose build cairn
docker compose up -d --wait
docker compose up -d --force-recreate cloudflared
docker image prune -f
```

Cairn updates its databases as it starts. cloudflared is recreated so it joins
the new Cairn container's network. `docker image prune -f` removes the previous
image's layers.

Make sure the old version has stopped before you restore anything with the new
one. Cairn 0.6.2 and older do not take the lock that keeps a restore from
running under a live server, so a newer `bin/cairn restore` will not notice one
that is still up. The commands above replace it; a second container, or a
server started by hand, has to be stopped by you.

### Go back to an older Cairn

Before you put an older version back, stop Cairn and make sure no restore is
unfinished. Cairn 0.6.2 and older do not look for one, and would start on data
that is half restored:

```zsh
cd ~/cairn
docker compose stop cloudflared cairn
docker compose run --rm -T cairn find /data -maxdepth 2 -path '/data/.cairn-restore/pending-*'
```

The last command only looks. If it prints an error, put that right and look
again. If it prints nothing, no restore is unfinished: put the older version
back, with its tag in place of `v0.6.2`:

```zsh
git fetch --tags
git checkout v0.6.2
docker compose build cairn
docker compose up -d --wait
docker compose up -d --force-recreate cloudflared
```

To update again later, follow [Update to a newer Cairn](#update-to-a-newer-cairn).

If it prints a folder, stay on this version for now: start it with
`docker compose up -d --wait`, which finishes the restore, then run the commands
above again. If it cannot finish, restore a backup in its place, as in "Restore"
below, and look again after that.

An older version may also refuse a backup made by a newer one, so keep one from
before the update.

## 8. Backups

Cairn writes a nightly backup automatically into `backups/` inside its data
folder (`/data/backups/` in Docker, or `data/backups/` in the desktop app) and
keeps the last 14 archives. Open **Admin** (`/admin`) to see when the last
nightly backup ran, its size, and how many are saved on disk, or click
**Download backup** to stream a fresh `.tar.gz` archive right away.

The backup holds everything in Cairn (the main SQLite database via a consistent
`VACUUM INTO` snapshot, every stored file, and the push keys), so keep it as
private as `.env`. Because the nightly backups live inside the same data
volume as the database, copy the `backups/` folder off the machine regularly:

```zsh
mkdir -p ~/cairn-backups && chmod 700 ~/cairn-backups
cd ~/cairn
docker compose cp cairn:/data/backups/. ~/cairn-backups/
ls -lh ~/cairn-backups
```

You can also sync `~/cairn-backups` to another machine or cloud storage with
`rsync`, `rclone`, or your usual host backup tool, or take an on-demand backup
straight to a file on the host with `bin/cairn backup`:

```zsh
cd ~/cairn
docker compose exec -T cairn bin/cairn backup - > ~/cairn-backups/cairn-$(date +%Y%m%d-%H%M).tar.gz
```

If you prefer a host cron job to copy the latest nightly backups out of the
container every morning at 3:45 (after Cairn's 3:17 nightly backup job):

```zsh
(crontab -l 2>/dev/null; echo '45 3 * * * cd $HOME/cairn && PATH=/opt/homebrew/bin:$PATH docker compose cp cairn:/data/backups/. $HOME/cairn-backups/ && find $HOME/cairn-backups -name "cairn-backup-*.tar.gz" -mtime +30 -delete') | crontab -
crontab -l
```

### Restore

`bin/cairn restore` checks the backup whole before it changes anything. On an
install that already has people or files it refuses unless given `--replace`,
and then first writes a safety copy of what is there to `/data/safety/` in
the volume. It also refuses while anything has the data open (the server, its
jobs, a console, a backup), so stop both containers first:

```zsh
cd ~/cairn
docker compose stop cloudflared cairn
docker compose run --rm -T cairn bin/cairn restore - --replace < ~/cairn-backups/cairn-20260101-0317.tar.gz
docker compose up -d --wait
```

(Use the name of the backup you are restoring.) It prints where it kept the
safety copy and when the backup was made. It also pauses every connected app
and outbound webhook, so a restored copy cannot post as the live install:
resume them all from **Admin** ("Paused by a restore", **Resume all**) once
you know this is the live install, or add `--keep-connections` to keep
them as they were (`docs/LINK.md`). Cairn brings an older backup's
database up to date as it starts. Everyone stays signed in as they were when
the backup was made, except that one made before 0.6.0 signs everyone out.

**If a restore is interrupted** (the machine stops, the disk fills up), the
data is never left half old and half new. Until the backup is unpacked and
ready, nothing has changed. After that, the next start of Cairn finishes the
restore before it opens the database, and says so in its log.

If it cannot finish, or something in its folder is not as it left it, Cairn
does not start, and its log says why (`docker compose logs cairn`). Either put
that right, such as by making room on the disk, and start Cairn again; or
restore over it, from the same backup or from the safety copy, which holds the
data and push keys from before. With both containers stopped:

```zsh
docker compose run --rm -T cairn ls /data/safety
docker compose run --rm -T cairn bin/cairn restore /data/safety/before-restore-20260101-031700.tar.gz --replace --keep-connections
```

That makes no new safety copy, since there is only a mix to copy. Do not
delete `/data/.cairn-restore` yourself: while a restore is unfinished it holds
the only sign of it, and part of the data. Do not rename or add anything in it
either: a restore's folder there is named for the environment (`RAILS_ENV`)
whose data it is, and Cairn does not start when it finds one under another
name; the message says what to do, with the right name when the folder tells
it. And let it finish before you
[go back to an older version](#go-back-to-an-older-cairn), which may not look
for it.

**A start that finishes a restore can be slow.** It reads the whole restored
database and every file first, to be sure of them: about 1 second for every
2 GiB on a fast disk, but 8 in a virtual machine such as Docker Desktop's, so
some 7 minutes for 100 GiB. A restore reads it all twice. The log says every
10 seconds how far it is. Let it run: `docker compose up --wait` may give up
and call the container unhealthy, but Compose leaves it running, and it turns
healthy when it is done. If something else watches Cairn and restarts what is
slow to start (systemd's `TimeoutStartSec`, an auto-healer, an orchestrator's
liveness check), turn that off or give it more time first: each restart begins
the reading again, and it could go round for ever. Being stopped does no harm
otherwise.

**What the lock does not see.** A restore is kept from running under a live
Cairn by a file lock in the data folder, which works between processes and
containers on one machine that share a local disk or a Docker volume. It has not
been tried on a network share, or between a program on a Mac or Windows computer
and a container using the same folder, and little on Windows: there, stop
everything yourself before a restore. The first time you start several
containers during a restore, check that each logs "waiting for a restore to
finish" and comes up once it ends. On macOS, Cairn asks the drive to empty its
cache as well; elsewhere, how much survives a power cut is up to the drive and
its settings.

`files/` has to be on the same disk as the rest of the data folder; a restore
is refused, before anything changes, when it is not.

To get a safety copy back out of the volume:

```zsh
docker compose run --rm -T cairn ls /data/safety
docker compose cp cairn:/data/safety/before-restore-20260101-031700.tar.gz ~/cairn-backups/
```

Safety copies are not removed by themselves; delete old ones with
`docker compose exec cairn rm /data/safety/<name>`.

### Moving Cairn to another machine

On the new machine, follow steps 1 to 4, then restore the old machine's latest
backup *instead of* step 5 (no `--replace` is needed on an empty install),
then do step 6. Do the restore before the tunnel is up, for the reason given
in step 5.

In step 3, carry the old machine's `SECRET_KEY_BASE` over instead of making a
new one: copy its line from the old `.env` into the new one. A backup does not
hold it, and the restored data depends on it. With a new one everyone is
signed out, files placed in notes, comments and descriptions show as missing,
and every connected app stops: its keys can no longer be read, and
**Admin → Connected apps** says "Pair again" on each. If the old secret is
lost, forget each connected app there and pair it again.

The restore pauses connected apps and webhooks as on any restore. On the new
machine, once it is the live install, **Admin** lists them under "Paused by a
restore": **Resume all** switches them back on.

## 9. First use

Once the tunnel works, the owner (you) does this in the browser at
`https://cairn.example.org`:

1. **Sign in** with the email and password from step 5.
2. **Start a project.** Open **Projects**, choose **Start a project**, name it
   and choose **Create project**. Follow [Your first project](guide/getting-started.md#your-first-project)
   to add a board and a card.
3. **Invite the second person.** Open **Members** from the account menu
   (your picture, bottom left). Under **Invitations**, pick the project,
   choose **Team member** and **Make an invitation link**. Send them the
   link. It works once. They open it, choose a password and **Join**.
   If you create their account from the terminal instead, run
   `docker compose exec cairn bin/cairn user add --name "Their Name" --email them@example.org`.
   Give them their password and [add them to the project](guide/projects.md#to-add-people-and-agents).
4. **Each person adds their agent.** Open **Agents** in the dock. Under
   **Add an agent**, name the agent. Open **Choose projects**, tick the
   project and choose **Add agent**.
   Copy the token shown once. Follow [Connect an agent](CONNECT-AN-AGENT.md)
   for Claude Code or Codex, using `https://cairn.example.org` as the address.
5. **Point each person's connector at Cairn.** Each person, on the Agents page
   under **Your connectors**, makes a connector token named for their machine
   and adds Cairn to their connector's config with `https://cairn.example.org` and
   that token, as [STARTING-AGENT-WORK.md](STARTING-AGENT-WORK.md) says.
   Assigning a card to an agent then starts it on its owner's machine.
6. **Turn on notifications** on each phone and computer, as
   [notifications.md](notifications.md) says.

## Without a tunnel: a reverse proxy

Cairn works the same behind your own reverse proxy (Caddy, nginx) that holds the
https certificate. Run only the app: `docker compose up -d --wait cairn` (leave
`TUNNEL_TOKEN` out of `.env`, and use `docker compose up -d --wait cairn`
wherever this guide starts both), and point the proxy at
`http://127.0.0.1:CAIRN_PORT`. The proxy must:

- pass the `Host` header through unchanged (Cairn answers only to `CAIRN_URL`'s
  name);
- set `X-Forwarded-For` and `X-Forwarded-Proto: https`;
- pass WebSocket upgrades for `/cable` (live board updates);
- allow request bodies up to `CAIRN_MAX_FILE_MB`, and wait at least 30 seconds
  for an answer (connectors wait up to 25 seconds for work).

Cairn believes `X-Forwarded-For` only from a proxy it trusts: this machine's
loopback, plus `CAIRN_TRUSTED_PROXIES`. A proxy on the Mac itself reaches the
container through Docker's network, from an address such as `172.18.0.1`; the
app's log shows it on every request (`Started GET "/" for 172.18.0.1`). Put
that address in `.env` as `CAIRN_TRUSTED_PROXIES=172.18.0.1` and restart. Until
then every visitor counts as that one address, and the sign-in limit (10 tries
in 3 minutes) is shared by all of them. `CF-Connecting-IP` is believed only
from cloudflared inside Cairn's network, never from a proxy, so a client cannot
pick its own address through one.

Caddy, which gets its own certificate and does all of the above by default:

```
cairn.example.org {
	reverse_proxy 127.0.0.1:3000
}
```

nginx, inside a `server` block that already has `listen 443 ssl` and its
certificate:

```nginx
client_max_body_size 25m;
location / {
    proxy_pass http://127.0.0.1:3000;
    proxy_set_header Host $host;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto https;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection "upgrade";
    proxy_http_version 1.1;
    proxy_read_timeout 60s;
}
```

Cairn always behaves as if it is behind https: it sends secure cookies and
Strict-Transport-Security, so it must never be offered to people over plain
http. Kamal is not needed and not covered here.

## What is where

| Thing | Where |
|---|---|
| Databases (main, cache, queue, cable) | `/data/*.sqlite3` in the volume |
| Stored files | `/data/files/production/` in the volume |
| Push keys | `/data/vapid.json` in the volume, made on first use |
| Safety copies from restores | `/data/safety/` in the volume |
| Settings and secrets | `~/cairn/.env` |
| Backups | wherever you write them; `~/cairn-backups` above |

Removing everything, data included, is `docker compose down -v` in `~/cairn`.
It cannot be undone; take a backup first.

## Checking the image without the Mac

`scripts/docker-check.sh` builds the image from a checkout, runs it with this
compose file on a scratch volume and port, and goes through the owner, sign-in,
a card with a file, a backup, a change and a restore, then removes everything
it made. It takes about a minute and a half with Docker's cache warm and 4 to 6
minutes cold; `--arm64` also builds the image for Apple silicon under
emulation, about 9 minutes in all on an x86 machine.
