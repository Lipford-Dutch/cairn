# Deploying pmb

This guide puts pmb on a Mac with Docker (Colima), reached from anywhere
through a Cloudflare Tunnel, and operated over ssh with no one at its screen.
Every step is a command you paste into a terminal, in order. A few steps happen
in the Cloudflare dashboard in a browser on any computer; they are marked.

Written and tested for a Mac Studio (Apple silicon) running macOS, zsh and
Colima, with Homebrew at `/opt/homebrew`. The same files work on any machine
with Docker and the compose plugin, Linux included; only the Colima and
Homebrew notes are Mac-only.

Throughout, `pmb.example.org` stands for the address you are giving pmb and
`you@example.org` for your email address. Replace them as you paste.

What you end up with, in one folder (`~/pmb`, a clone of this repository):

- `compose.yml`: two containers. `pmb` publishes only to `127.0.0.1` on this
  machine; `cloudflared` shares its network (`network_mode: service:pmb`), so
  the tunnel reaches pmb on its own `127.0.0.1:3000`, and pmb knows a request
  came through the tunnel.
- `.env`: the settings and secrets, readable by you alone (mode 600).
- One named volume, `pmb_pmb-data`, mounted at `/data`: the databases, the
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

pmb needs about 300 MB of memory while it runs and is limited to 1 GB (the
`mem_limit` in `compose.yml`), and cloudflared to 128 MB. Building the image
once needs about 2 GB free in Colima's virtual machine.

Pick the port pmb publishes on this machine. It is only for you on this
machine (the tunnel does not use it); 3000 is the default. Check nothing else
has it:

```zsh
lsof -nP -iTCP:3000 -sTCP:LISTEN || echo "3000 is free"
```

If 3000 is taken, choose another free one and use it below as `PMB_PORT`.

## 2. Get the code

```zsh
cd ~
git clone https://github.com/Lipford-Dutch/pmb.git pmb
cd ~/pmb
git log -1 --format='%h %s'
```

While the repository is private, the clone needs a GitHub login on this
machine: `gh auth login` first if `gh` is installed, or clone over ssh with
`git clone git@github.com:Lipford-Dutch/pmb.git pmb` using a key GitHub knows.

## 3. Write the settings

This makes `.env` readable by you alone and fills in a new random secret.
Paste it whole; change only the address (and the port, if 3000 was taken).

```zsh
cd ~/pmb
umask 077
cat > .env <<EOF
# pmb's settings (docs/DEPLOY.md). Keep this file private: mode 600.
SECRET_KEY_BASE=$(openssl rand -hex 64)
PMB_URL=https://pmb.example.org
PMB_PORT=3000
EOF
chmod 600 .env
ls -l .env
```

`ls -l` must show `-rw-------`. What each setting is:

| Setting | Meaning |
|---|---|
| `SECRET_KEY_BASE` | Signs sign-in cookies. Required, at least 64 characters. Changing it signs everyone out. There is no `master.key` and no credentials file. |
| `PMB_URL` | The address people use, `https://` and the name. Required. (An `http://` address turns secure cookies and https redirects off; it is only for trying pmb on `localhost`.) pmb answers only to this name (and any in `PMB_HOSTS`), and uses it in email links and as the push contact. |
| `PMB_PORT` | The port on `127.0.0.1` of this machine. Default 3000. |
| `TUNNEL_TOKEN` | The Cloudflare Tunnel's token, added in step 6. |
| `PMB_HOSTS` | Other names pmb should answer to, comma-separated. Usually unset. |
| `PMB_TRUSTED_PROXIES` | Addresses of a reverse proxy in front of pmb (see "Without a tunnel" below). Unset with the tunnel. |
| `PMB_MAX_FILE_MB` | The largest file anyone may attach, default 25. Cloudflare's free plan refuses uploads over 100 MB, so keep it below that. |
| `PMB_SMTP_HOST`, `PMB_SMTP_PORT`, `PMB_SMTP_USERNAME`, `PMB_SMTP_PASSWORD`, `PMB_SMTP_FROM`, `PMB_SMTP_TLS` | Email notifications, off until `PMB_SMTP_HOST` is set; see [notifications.md](notifications.md). Push needs no setting. |
| `PMB_CONNECTOR_WAITS`, `RAILS_MAX_THREADS` | How many connectors may wait for work at once, and Puma's threads; the defaults carry two. See PLAN section 4, "The bounded wait". |
| `RAILS_LOG_LEVEL` | Default `info`. |

To add email later, append the lines, then run `docker compose up -d --wait`:

```zsh
cat >> ~/pmb/.env <<'EOF'
PMB_SMTP_HOST=smtp.example.org
PMB_SMTP_USERNAME=pmb@example.org
PMB_SMTP_PASSWORD=the-password
PMB_SMTP_FROM=pmb@example.org
EOF
```

## 4. Build and start pmb, without the tunnel

The image is built here from the clone, for this machine's processor
(`linux/arm64` on Apple silicon). The first build takes 5 to 10 minutes.

```zsh
cd ~/pmb
docker compose build pmb
docker compose up -d --wait pmb
docker compose ps
curl -fsS "http://127.0.0.1:$(grep '^PMB_PORT=' .env | cut -d= -f2)/up" && echo " pmb is up"
```

`docker compose ps` shows `pmb` as `healthy`. On every start pmb creates or
updates its databases in the volume, and runs its background jobs inside the
same container.

## 5. Make the owner account, before anyone else can reach pmb

Until pmb has an owner, the first visitor gets a page to become the owner. That
is fine on your own computer and wrong on the internet: whoever opens the
address first would own your install. So make the owner here, from the
terminal, before the tunnel is started. In an ssh session with a terminal it
asks for the password twice and does not show it:

```zsh
cd ~/pmb
docker compose exec pmb bin/pmb user add --name "Your Name" --email you@example.org
docker compose exec pmb bin/pmb user list
```

Without a terminal (`ssh host 'command'`, or a script) there is no prompt:
the password is read as one line from standard input instead, which needs
`exec -T`. Put it in a file only you can read, never on the command line
(where it would land in the shell history and the process list), pipe the
file in, and remove it:

```zsh
cd ~/pmb
umask 077
read -rs 'pw?Owner password: '; echo; print -r -- "$pw" > ~/.pmb-owner-password; unset pw
docker compose exec -T pmb bin/pmb user add --name "Your Name" --email you@example.org < ~/.pmb-owner-password
rm ~/.pmb-owner-password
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
2. Choose **Cloudflared**, name it `pmb`, and save.
3. On the install page, choose **Docker**. The command shown ends with
   `--token` and a long value starting `eyJ`. Copy only that value. Do not run
   the command; `compose.yml` runs cloudflared.
4. Go on to **Public hostnames** (sometimes **Route traffic**) and add one:
   subdomain `pmb`, domain `example.org`, path empty, service type **HTTP**,
   URL `127.0.0.1:3000`. Leave every other setting as it is. It is always
   `127.0.0.1:3000`, whatever `PMB_PORT` is, because cloudflared runs inside
   pmb's own network.
5. Save. Cloudflare makes the DNS record itself.

**Back in the terminal**, add the token to `.env` without it appearing on
screen or in your shell history. Paste the token at the prompt and press
return:

```zsh
cd ~/pmb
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

`.env` changed, and pmb reads it too, so this also recreates the `pmb`
container. That is harmless (its data is in the volume), but it restarts pmb:
`--wait` waits until pmb is healthy again, and `docker compose ps` must show
`pmb` as `healthy` before you test anything. At least one `Registered tunnel
connection` line means the tunnel is up (if there is none yet, wait ten
seconds and run the `logs` line again). Then,
from this machine or any other:

```zsh
curl -sS -o /dev/null -w '%{http_code}\n' https://pmb.example.org/up
curl -sS -o /dev/null -w '%{http_code} %{redirect_url}\n' https://pmb.example.org/
```

The first prints `200`, the second `302 https://pmb.example.org/session/new`.
A `403` there means `PMB_URL` in `.env` does not name `pmb.example.org`; fix
it and run `docker compose up -d --wait`. A `502` or `1033` page from Cloudflare means the
public hostname's URL is not `127.0.0.1:3000` or pmb is not running.
A `403` whose body is `error code: 1010` is Cloudflare's Browser Integrity
Check, not pmb; see the next part.

### Let agents and connectors through

Agents, connectors and scripts are not browsers, and Cloudflare's **Browser
Integrity Check**, on by default, stops many of them before they reach pmb:
they get `403` with the body `error code: 1010`, and nothing appears in pmb's
log. Browsers are not affected, so the web app looks fine while every agent
fails. Turn the check off for pmb's address only.

**In the Cloudflare dashboard**, at the time of writing: open the domain
(`example.org`), then **Rules**, then **Configuration Rules**, and create a
rule:

1. Name it `pmb: no browser check`.
2. Under "If incoming requests match", choose **Custom filter expression**:
   field **Hostname**, operator **equals**, value `pmb.example.org`.
3. Under "Then the settings are", add **Browser Integrity Check** and set it
   to **Off**.
4. **Deploy**.

pmb still refuses every API and MCP request without a working token; the
browser check adds nothing for those. Then check from any machine, with a
made-up token, the way an agent calls:

```zsh
curl -sS -A 'Python-urllib/3.12' -w '\n%{http_code}\n' -H 'Authorization: Bearer pmb_not-a-real-token' https://pmb.example.org/api/projects
```

It must print pmb's own refusal and `401`:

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

Open `https://pmb.example.org` in a browser and sign in.

## 7. Day to day

All from `~/pmb`:

```zsh
cd ~/pmb
docker compose ps                     # both running, pmb healthy
docker compose logs --tail 100 pmb    # the app's log
docker compose up -d --wait           # start both, or apply a changed .env
docker compose down                   # stop both; the volume and its data stay
```

After changing `.env`, `docker compose up -d --wait` recreates the
containers with the new settings (`restart` alone would keep the old ones).

### Update to a newer pmb

Take a backup first (next section), then:

```zsh
cd ~/pmb
git pull --ff-only
docker compose build pmb
docker compose up -d --wait
docker compose up -d --force-recreate cloudflared
docker image prune -f
```

pmb updates its databases as it starts. cloudflared is recreated so it joins
the new pmb container's network. `docker image prune -f` removes the previous
image's layers.

## 8. Backups

`bin/pmb backup` writes one `.tar.gz` holding the main database (a consistent
copy, taken while pmb runs), every stored file, and the push keys. Taken
through `docker compose exec`, it streams out of the container straight into a
file on the Mac:

```zsh
mkdir -p ~/pmb-backups && chmod 700 ~/pmb-backups
cd ~/pmb
docker compose exec -T pmb bin/pmb backup - > ~/pmb-backups/pmb-$(date +%Y%m%d-%H%M).tar.gz
ls -lh ~/pmb-backups
```

The backup holds everything in pmb, so keep it as private as `.env`. Copy the
folder off the machine as you do with other backups.

To take one every night at 3:17 and keep 30 days of them, add a cron job (this
adds to whatever cron jobs you already have):

```zsh
(crontab -l 2>/dev/null; echo '17 3 * * * cd $HOME/pmb && PATH=/opt/homebrew/bin:$PATH docker compose exec -T pmb bin/pmb backup - > $HOME/pmb-backups/pmb-$(date +\%Y\%m\%d).tar.gz 2>> $HOME/pmb-backups/backup.log && find $HOME/pmb-backups -name "pmb-*.tar.gz" -mtime +30 -delete') | crontab -
crontab -l
```

Check the next morning that a new file is in `~/pmb-backups` and
`backup.log` says `Backed up the database and N files`.

### Restore

`bin/pmb restore` checks the backup whole before it changes anything. On an
install that already has people or files it refuses unless given `--replace`,
and then first writes a safety copy of what is there to `/data/safety/` in
the volume. Stop both containers first, so nobody is working while the data
changes under them:

```zsh
cd ~/pmb
docker compose stop cloudflared pmb
docker compose run --rm -T pmb bin/pmb restore - --replace < ~/pmb-backups/pmb-20260101-0317.tar.gz
docker compose up -d --wait
```

(Use the name of the backup you are restoring.) It prints where it kept the
safety copy and when the backup was made. pmb brings an older backup's
database up to date as it starts. Everyone stays signed in as they were when
the backup was made.

To get a safety copy back out of the volume:

```zsh
docker compose exec pmb ls /data/safety
docker compose cp pmb:/data/safety/before-restore-20260101-031700.tar.gz ~/pmb-backups/
```

Safety copies are not removed by themselves; delete old ones with
`docker compose exec pmb rm /data/safety/<name>`.

### Moving pmb to another machine

On the new machine, follow steps 1 to 4, then restore the old machine's latest
backup *instead of* step 5 (no `--replace` is needed on an empty install),
then do step 6. Do the restore before the tunnel is up, for the reason given
in step 5.

## 9. First use

Once the tunnel works, the owner (you) does this in the browser at
`https://pmb.example.org`:

1. **Sign in** with the email and password from step 5.
2. **Invite the second person.** Open **Members** in the top bar and choose
   **Make an invitation link**. Send them the link; it works once. They open
   it, choose a password and **Join**. (Or make them from the terminal:
   `docker compose exec pmb bin/pmb user add --name "Their Name" --email them@example.org`,
   and tell them the password.)
3. **Each person adds their agent.** Each person opens their profile (their
   name in the top bar) and under **Your agents** chooses **Add agent**, then
   copies the token it shows once. [CONNECT-AN-AGENT.md](CONNECT-AN-AGENT.md)
   connects Claude Code or Codex with it, using `https://pmb.example.org` as
   the address.
4. **Start the first real project.** **Projects**, **Start a project**, name
   it, **Start the project**. Under **Members** on the project page, add the
   second person and both agents (**Add to project**). Then **New board**,
   name it, **Start the board**: it begins with three columns.
5. **Point each person's connector at pmb.** Each person, on their profile
   under **Your connectors**, makes a connector token named for their machine
   and adds pmb to their connector's config with `https://pmb.example.org` and
   that token, as [STARTING-AGENT-WORK.md](STARTING-AGENT-WORK.md) says.
   Assigning a card to an agent then starts it on its owner's machine.
6. **Turn on notifications** on each phone and computer, as
   [notifications.md](notifications.md) says.

## Without a tunnel: a reverse proxy

pmb works the same behind your own reverse proxy (Caddy, nginx) that holds the
https certificate. Run only the app: `docker compose up -d --wait pmb` (leave
`TUNNEL_TOKEN` out of `.env`, and use `docker compose up -d --wait pmb`
wherever this guide starts both), and point the proxy at
`http://127.0.0.1:PMB_PORT`. The proxy must:

- pass the `Host` header through unchanged (pmb answers only to `PMB_URL`'s
  name);
- set `X-Forwarded-For` and `X-Forwarded-Proto: https`;
- pass WebSocket upgrades for `/cable` (live board updates);
- allow request bodies up to `PMB_MAX_FILE_MB`, and wait at least 30 seconds
  for an answer (connectors wait up to 25 seconds for work).

pmb believes `X-Forwarded-For` only from a proxy it trusts: this machine's
loopback, plus `PMB_TRUSTED_PROXIES`. A proxy on the Mac itself reaches the
container through Docker's network, from an address such as `172.18.0.1`; the
app's log shows it on every request (`Started GET "/" for 172.18.0.1`). Put
that address in `.env` as `PMB_TRUSTED_PROXIES=172.18.0.1` and restart. Until
then every visitor counts as that one address, and the sign-in limit (10 tries
in 3 minutes) is shared by all of them. `CF-Connecting-IP` is believed only
from cloudflared inside pmb's network, never from a proxy, so a client cannot
pick its own address through one.

Caddy, which gets its own certificate and does all of the above by default:

```
pmb.example.org {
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

pmb always behaves as if it is behind https: it sends secure cookies and
Strict-Transport-Security, so it must never be offered to people over plain
http. Kamal is not needed and not covered here.

## What is where

| Thing | Where |
|---|---|
| Databases (main, cache, queue, cable) | `/data/*.sqlite3` in the volume |
| Stored files | `/data/files/production/` in the volume |
| Push keys | `/data/vapid.json` in the volume, made on first use |
| Safety copies from restores | `/data/safety/` in the volume |
| Settings and secrets | `~/pmb/.env` |
| Backups | wherever you write them; `~/pmb-backups` above |

Removing everything, data included, is `docker compose down -v` in `~/pmb`.
It cannot be undone; take a backup first.

## Checking the image without the Mac

`scripts/docker-check.sh` builds the image from a checkout, runs it with this
compose file on a scratch volume and port, and goes through the owner, sign-in,
a card with a file, a backup, a change and a restore, then removes everything
it made. It takes about a minute and a half with Docker's cache warm and 4 to 6
minutes cold; `--arm64` also builds the image for Apple silicon under
emulation, about 9 minutes in all on an x86 machine.
