#!/usr/bin/env bash
# The Docker check (M12): builds the image from this checkout, runs it with
# compose.yml on a free port with a scratch volume, the way docs/DEPLOY.md
# runs it, and goes through what a deployment needs: the owner made with
# bin/cairn inside the container, sign-in over HTTP with secure cookies, a
# project, a board, a card with a file, the live-update socket, then a backup,
# a change, a refused restore, a restore with --replace, and the earlier data
# and file back. Removes its containers, volume and image when done.
#
# Too slow for scripts/accept.sh: about 1.5 minutes with Docker's build cache
# warm, 4 to 6 minutes from cold. With --arm64 it also builds the image for
# linux/arm64 (the Mac Studio) under emulation: about 9 minutes in all here.
#
# Needs a user who can run docker. On a machine where that needs the docker
# group in a new shell:  newgrp docker <<'EOF'
#                        bash scripts/docker-check.sh
#                        EOF
# Bash 3.2 compatible.
set -eu

cd "$(dirname "$0")/.."
arm64=""
[ "${1:-}" = "--arm64" ] && arm64=1

scratch="$(mktemp -d)"
project="cairn-check-$$"
export CAIRN_IMAGE="cairn-check:$$" CAIRN_ENV_FILE="$scratch/env"
export CAIRN_PORT="$(ruby -rsocket -e 'puts TCPServer.new("127.0.0.1", 0).addr[1]')"
base="http://localhost:$CAIRN_PORT"
compose() { docker compose -p "$project" "$@"; }

# The bash of macOS ends with 0 when a variable is not set and there is a trap,
# so only a script that got to its last line has passed.
finished=""
cleanup() {
  local status=$?
  [ -n "$finished" ] || [ "$status" -ne 0 ] || status=1
  [ "$status" = "0" ] || compose logs --no-color --tail 60 cairn >&2 2>/dev/null || true
  compose down -v --remove-orphans >/dev/null 2>&1 || true
  docker image rm -f "$CAIRN_IMAGE" >/dev/null 2>&1 || true
  rm -r "$scratch"
  exit "$status"
}
trap cleanup EXIT

fail() { echo "docker-check: FAIL: $*" >&2; exit 1; }
step() { echo "== $*"; }

cat > "$CAIRN_ENV_FILE" <<EOF
SECRET_KEY_BASE=$(ruby -rsecurerandom -e 'print SecureRandom.hex(64)')
CAIRN_URL=https://localhost:$CAIRN_PORT
EOF

if [ -n "$arm64" ]; then
  step "build for linux/arm64"
  docker buildx build --platform linux/arm64 -t "$CAIRN_IMAGE-arm64" . >/dev/null
  docker image rm -f "$CAIRN_IMAGE-arm64" >/dev/null 2>&1 || true
fi

step "build for this machine and start on $base"
compose build --quiet cairn
compose up -d --wait cairn >/dev/null 2>&1 || fail "the container did not become healthy"
compose exec -T cairn sh -c 'test "$(id -u)" != 0 && test -w /data && test "$CAIRN_DATA" = /data' || fail "the app does not run as a user who owns /data"

step "the owner, made inside the container"
printf 'docker-check-pass\n' | compose exec -T cairn bin/cairn user add --name "Check Owner" --email owner@example.org

step "sign in over HTTP"
jar="$scratch/cookies"
token() { curl -s -b "$jar" -c "$jar" "$base$1" | sed -n 's/.*<meta name="csrf-token" content="\([^"]*\)".*/\1/p' | head -n 1; }
csrf="$(token /session/new)"
[ -n "$csrf" ] || fail "the sign-in page has no CSRF token"
headers="$(curl -s -b "$jar" -c "$jar" -D - -o /dev/null --data-urlencode "authenticity_token=$csrf" \
  --data-urlencode email_address=owner@example.org --data-urlencode password=docker-check-pass "$base/session" | tr -d '\r')"
echo "$headers" | head -n 1 | grep -q ' 302' || fail "signing in gave: $(echo "$headers" | head -n 1)"
echo "$headers" | grep -i '^set-cookie: cairn_session_id=' | grep -qi '; secure' || fail "the session cookie is not secure"
echo "$headers" | grep -i '^set-cookie: cairn_session_id=' | grep -qi '; expires=' || fail "the session cookie has no expiry"
echo "$headers" | grep -qi '^strict-transport-security:' || fail "no Strict-Transport-Security header"
got="$(curl -s -o /dev/null -w '%{http_code}' -H 'Host: evil.example' "$base/session/new")"
[ "$got" = "403" ] || fail "a request for another host gave $got, not 403"

step "a project, a board and a card with a file"
csrf="$(token /projects/new)"
# The app assumes https, as it is behind the tunnel, so its redirects say
# https; this check talks to it over plain HTTP on localhost.
post() { # path, then curl data arguments; prints status and redirect
  path="$1"; shift
  curl -s -b "$jar" -c "$jar" -o /dev/null -w '%{http_code} %{redirect_url}' -H "X-CSRF-Token: $csrf" "$@" "$base$path" \
    | sed 's| https://| http://|'
}
loc="$(post /projects --data-urlencode 'project[name]=Docker Project')"
case "$loc" in "302 $base/projects/"*) ;; *) fail "starting a project gave '$loc'" ;; esac
project_url="${loc#302 }"
loc="$(post "${project_url#$base}/boards" --data-urlencode 'board[name]=Docker Board')"
board_url="${loc#302 }"
column="$(curl -s -b "$jar" "$board_url" | grep -o 'data-column-id="[0-9]*"' | grep -o '[0-9][0-9]*' | head -n 1)"
[ -n "$column" ] || fail "the board has no columns"
got="$(post "${project_url#$base}/columns/$column/cards" --data-urlencode 'card[title]=Before the backup')"
[ "${got%% *}" = "303" ] || fail "adding a card gave $got"
card_id="$(curl -s -b "$jar" "$board_url" | grep -o 'data-card-id="[0-9]*"' | grep -o '[0-9][0-9]*' | head -n 1)"
card_url="$project_url/cards/$card_id"

file="$scratch/plan.txt"
ruby -e '300.times { |i| puts "line #{i} of the plan" }' > "$file"
size="$(wc -c < "$file" | tr -d ' ')"
sum="$(ruby -rdigest -e 'print Digest::MD5.base64digest(File.binread(ARGV[0]))' "$file")"
json="$(curl -s -b "$jar" -H "X-CSRF-Token: $csrf" -H 'Content-Type: application/json' \
  -d "{\"blob\":{\"filename\":\"plan.txt\",\"byte_size\":$size,\"checksum\":\"$sum\",\"content_type\":\"text/plain\"}}" "$base/uploads")"
field() { printf '%s' "$json" | ruby -rjson -e 'print JSON.parse(STDIN.read).dig(*ARGV)' "$@"; }
put_url="$(field direct_upload url | sed 's|^https://|http://|')" || fail "starting an upload gave '$json'"
got="$(curl -s -o /dev/null -w '%{http_code}' -X PUT -H 'Content-Type: text/plain' -H "Content-MD5: $sum" --data-binary "@$file" "$put_url")"
[ "$got" = "204" ] || fail "sending the file's bytes gave $got"
got="$(post "${card_url#$base}/comments" \
  --data-urlencode "comment[body]=<p>The plan</p><action-text-attachment sgid=\"$(field attachable_sgid)\"></action-text-attachment>")"
[ "${got%% *}" = "303" ] || fail "commenting with the file gave $got"
file_url="$base$(curl -s -b "$jar" "$card_url" | grep -o '/files/[^"]*/plan.txt' | head -n 1)"
[ "$file_url" != "$base" ] || fail "the card does not link its file"
curl -s -b "$jar" "$file_url" | cmp -s - "$file" || fail "the file fetched is not the file sent"

step "the installed web app: manifest, service worker and icon"
got="$(curl -s -o /dev/null -w '%{http_code} %{content_type}' "$base/manifest.json")"
case "$got" in "200 application/json"*) ;; *) fail "the manifest gave '$got'" ;; esac
got="$(curl -s -o /dev/null -w '%{http_code} %{content_type}' "$base/service-worker.js")"
case "$got" in "200 text/javascript"*) ;; *) fail "the service worker gave '$got'" ;; esac
got="$(curl -s -o /dev/null -w '%{http_code} %{content_type}' "$base/icon.png")"
[ "$got" = "200 image/png" ] || fail "the icon gave '$got'"

step "the live-update socket opens for a signed-in browser"
got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' --max-time 3 --http1.1 -H 'Connection: Upgrade' -H 'Upgrade: websocket' \
  -H 'Sec-WebSocket-Version: 13' -H 'Sec-WebSocket-Key: ZG9ja2VyLWNoZWNrLWtleQ==' -H "Origin: https://localhost:$CAIRN_PORT" "$base/cable" || true)"
[ "$got" = "101" ] || fail "opening /cable gave $got, not 101"

step "back up while running, then change things"
push_key() { compose exec -T cairn bin/rails runner 'print Cairn::Vapid.public_key' 2>/dev/null; }
key="$(push_key)"
[ -n "$key" ] || fail "no push key was made in the data folder"
compose exec -T cairn bin/cairn backup - > "$scratch/backup.tar.gz"
tar -tzf "$scratch/backup.tar.gz" | grep -q '^files/' || fail "the backup holds no files"
tar -tzf "$scratch/backup.tar.gz" | grep -q '^vapid.json$' || fail "the backup does not hold the push keys"
compose exec -T cairn bin/cairn backup /data/kept.tar.gz
compose exec -T cairn test -s /data/kept.tar.gz || fail "a backup written in the volume is missing"
compose exec -T cairn rm /data/vapid.json
got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' -X PATCH -H "X-CSRF-Token: $csrf" \
  --data-urlencode 'card[title]=Changed after the backup' "$card_url")"
[ "$got" = "303" ] || fail "renaming the card gave $got"
post "${project_url#$base}/columns/$column/cards" --data-urlencode 'card[title]=Added after the backup' >/dev/null
curl -s -b "$jar" "$board_url" | grep -q 'Added after the backup' || fail "the card added after the backup is missing"

step "restore with the app stopped: refused without --replace, done with it"
compose stop cairn >/dev/null 2>&1
if compose run --rm -T cairn bin/cairn restore - < "$scratch/backup.tar.gz" 2>"$scratch/refused"; then
  fail "a restore over existing data went ahead without --replace"
fi
grep -q 'add --replace' "$scratch/refused" || fail "the refusal does not say how to replace: $(cat "$scratch/refused")"
compose run --rm -T cairn bin/cairn restore - --replace < "$scratch/backup.tar.gz"
compose run --rm -T cairn sh -c 'ls /data/safety/before-restore-*.tar.gz' >/dev/null || fail "no safety copy was kept"
compose up -d --wait cairn >/dev/null 2>&1 || fail "the container did not come back after the restore"

step "the earlier data and the file are back"
page="$(curl -s -b "$jar" "$board_url")"
echo "$page" | grep -q 'Before the backup' || fail "the card's earlier title is not back"
echo "$page" | grep -q 'Changed after the backup' && fail "the card still has the title from after the backup"
echo "$page" | grep -q 'Added after the backup' && fail "a card added after the backup is still there"
curl -s -b "$jar" "$file_url" | cmp -s - "$file" || fail "the file is not back"
[ "$(push_key)" = "$key" ] || fail "the push keys changed across the restore"

docker stats --no-stream --format 'memory in use: {{.MemUsage}}' "$(compose ps -q cairn)"
echo "docker-check: ok"
finished=yes
