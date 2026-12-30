#!/usr/bin/env bash
# The acceptance for this repo. Worker, reviewer and CI run this exact script.
# Bash 3.2 compatible (macOS). Passes once M0 generates the Rails app; live checks
# are added by the milestone that makes them true.
set -eu

cd "$(dirname "$0")/.."
scratch="$(mktemp -d)"
server_pid=""
fakes_pid=""
# The bash of macOS ends with 0 when a variable is not set and there is a trap,
# so only a script that got to its last line has passed.
finished=""
cleanup() {
  local status=$?
  if [ -n "$server_pid" ]; then kill "$server_pid" 2>/dev/null || true; wait "$server_pid" 2>/dev/null || true; fi
  if [ -n "$fakes_pid" ]; then kill "$fakes_pid" 2>/dev/null || true; wait "$fakes_pid" 2>/dev/null || true; fi
  rm -r "$scratch"
  [ -n "$finished" ] || [ "$status" -ne 0 ] || status=1
  exit "$status"
}
trap cleanup EXIT

fail() {
  echo "accept: FAIL: $*" >&2
  [ -f "$scratch/server.log" ] && tail -n 40 "$scratch/server.log" >&2
  exit 1
}

# Isolate everything that could touch real user data.
export RAILS_ENV=test CAIRN_DATA="$scratch/data"
mkdir -p "$CAIRN_DATA"

# A clean clone has no gems yet.
bundle check >/dev/null 2>&1 || bundle install

# System tests run headless Chrome. Use a system Chromium and its driver when
# present, so Selenium does not download one; otherwise Selenium finds Chrome.
if [ -z "${CHROME_BIN:-}" ] && [ -x /usr/bin/chromium ] && [ -x /usr/bin/chromedriver ]; then
  export CHROME_BIN=/usr/bin/chromium CHROMEDRIVER_PATH=/usr/bin/chromedriver
fi

echo "== gate"
bin/rubocop
bin/brakeman --quiet --no-pager
bin/bundler-audit check --update --database "$scratch/advisories"
bin/rails db:test:prepare
bin/rails test
# Each worker runs its own Chrome and its own server; with one for every core
# they wait on each other until tests time out. So one fewer, and at most 4.
cores="$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)"
workers=$((cores > 5 ? 4 : cores > 2 ? cores - 1 : 1))
PARALLEL_WORKERS="${PARALLEL_WORKERS:-$workers}" bin/rails test:system
bin/cairn version

echo "== live checks"
# The app on a free port with its own data folder; the owner is made the
# headless way, with bin/cairn user add. It runs as behind the tunnel
# (CAIRN_TUNNEL=cloudflare), which only matters to requests that carry
# CF-Connecting-IP (M12).
live="$scratch/live"
mkdir -p "$live"
port="$(ruby -rsocket -e 'puts TCPServer.new("127.0.0.1", 0).addr[1]')"
base="http://127.0.0.1:$port"
CAIRN_DATA="$live" bin/rails db:prepare >/dev/null
printf 'live-check-pass\n' | CAIRN_DATA="$live" bin/cairn user add --name "Live Owner" --email live@example.com
# A fake push service and mail server (M10), so the live checks see what Cairn
# sends: the push service answers 410 for /push/gone, as for an expired
# subscription. The app's email goes to the fake mail server.
ruby scripts/fake_services.rb "$scratch/sent.log" "$scratch/fake-ports" gone=410 &
fakes_pid=$!
tries=0
until [ -s "$scratch/fake-ports" ]; do
  tries=$((tries + 1))
  [ "$tries" -lt 40 ] || fail "the fake push service and mail server did not start"
  sleep 0.25
done
read -r push_port smtp_port < "$scratch/fake-ports"
start_server() {
  CAIRN_DATA="$live" CAIRN_TUNNEL=cloudflare CAIRN_TEST_JOBS=async CAIRN_SMTP_HOST=127.0.0.1 CAIRN_SMTP_PORT="$smtp_port" CAIRN_SMTP_TLS=none CAIRN_SMTP_FROM=cairn@example.test CAIRN_URL="$base" \
    bin/rails server -b 127.0.0.1 -p "$port" -P "$scratch/server.pid" >>"$scratch/server.log" 2>&1 &
  server_pid=$!
  tries=0
  until curl -fsS -o /dev/null "$base/up" 2>/dev/null; do
    tries=$((tries + 1))
    [ "$tries" -lt 60 ] || fail "the app did not start on $base"
    kill -0 "$server_pid" 2>/dev/null || fail "the app exited"
    sleep 0.5
  done
}
start_server

# M1: an unauthenticated request to a signed-in page is redirected to sign-in;
#     after signing in the page loads.
got="$(curl -s -o /dev/null -w '%{http_code} %{redirect_url}' "$base/profile")"
[ "$got" = "302 $base/session/new" ] || fail "unauthenticated /profile gave '$got', not a redirect to sign-in"
jar="$scratch/cookies"
got="$(curl -s -c "$jar" -o /dev/null -w '%{http_code}' --data-urlencode email_address=live@example.com --data-urlencode password=live-check-pass "$base/session")"
[ "$got" = "302" ] || fail "sign-in gave $got"
got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' "$base/profile")"
[ "$got" = "200" ] || fail "signed-in /profile gave $got"
echo "M1: sign-in required and working"

# M2: a project is visible to its members only, and read-only once archived.
#     (The test environment skips CSRF tokens, so plain form posts work here.)
loc="$(curl -s -b "$jar" -o /dev/null -w '%{http_code} %{redirect_url}' --data-urlencode 'project[name]=Live Project' "$base/projects")"
case "$loc" in "302 $base/projects/"*) ;; *) fail "starting a project gave '$loc'" ;; esac
project_url="${loc#302 }"
printf 'live-other-pass\n' | CAIRN_DATA="$live" bin/cairn user add --name "Live Other" --email other@example.com >/dev/null
other_jar="$scratch/other-cookies"
curl -s -c "$other_jar" -o /dev/null --data-urlencode email_address=other@example.com --data-urlencode password=live-other-pass "$base/session"
got="$(curl -s -b "$other_jar" -o /dev/null -w '%{http_code}' "$project_url")"
[ "$got" = "404" ] || fail "a member not on the project got $got for it, not 404"
curl -s -b "$other_jar" "$base/projects" | grep -q "Live Project" && fail "the projects list shows a project to someone not on it"
other_id="$(CAIRN_DATA="$live" bin/rails runner 'print Member.find_by!(email_address: "other@example.com").id')"
got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' --data-urlencode "membership[member_id]=$other_id" "$project_url/memberships")"
[ "$got" = "303" ] || fail "adding a member gave $got"
got="$(curl -s -b "$other_jar" -o /dev/null -w '%{http_code}' "$project_url")"
[ "$got" = "200" ] || fail "a member added to the project got $got for it"
got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' -X POST "$project_url/archive")"
[ "$got" = "303" ] || fail "archiving gave $got"
got="$(curl -s -b "$other_jar" -o /dev/null -w '%{http_code}' -X PATCH --data-urlencode 'project[name]=Changed' "$project_url")"
[ "$got" = "403" ] || fail "renaming an archived project gave $got, not 403"
curl -s -b "$jar" "$base/projects" | grep -q "Live Project" && fail "an archived project is still in the main list"
echo "M2: projects are members-only and archived ones are read-only"

# M3: a board starts with three columns; a card is added and moved by the same
#     JSON call the board's drag and drop makes; a member not on the project
#     gets 404 for the board.
loc="$(curl -s -b "$jar" -o /dev/null -w '%{http_code} %{redirect_url}' --data-urlencode 'project[name]=Live Boards' "$base/projects")"
board_project="${loc#302 }"
loc="$(curl -s -b "$jar" -o /dev/null -w '%{http_code} %{redirect_url}' --data-urlencode 'board[name]=Live Board' "$board_project/boards")"
case "$loc" in "302 $board_project/boards/"*) ;; *) fail "starting a board gave '$loc'" ;; esac
board_url="${loc#302 }"
columns="$(curl -s -b "$jar" "$board_url" | grep -o 'data-column-id="[0-9]*"' | grep -o '[0-9][0-9]*' | tr '\n' ' ')"
set -- $columns
[ "$#" = "3" ] || fail "a new board has $# columns, not 3"
first_column="$1" second_column="$2"
got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' --data-urlencode 'card[title]=Live Card' "$board_project/columns/$first_column/cards")"
[ "$got" = "303" ] || fail "adding a card gave $got"
card_id="$(curl -s -b "$jar" "$board_url" | grep -o 'data-card-id="[0-9]*"' | grep -o '[0-9][0-9]*' | head -n 1)"
[ -n "$card_id" ] || fail "the new card is not on the board"
got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' -X PATCH -H 'Content-Type: application/json' \
  -d "{\"placement\":{\"column_id\":$second_column,\"position\":0}}" "$board_project/cards/$card_id/placement.json")"
[ "$got" = "204" ] || fail "moving a card gave $got"
curl -s -b "$jar" "$board_project/cards/$card_id" | grep -q 'id="card-column">Doing<' || fail "the moved card is not in Doing"
got="$(curl -s -b "$other_jar" -o /dev/null -w '%{http_code}' "$board_url")"
[ "$got" = "404" ] || fail "a member not on the project got $got for its board, not 404"
echo "M3: boards, cards and moves work, and boards are members-only"

# M4: a to-do list in a project: add a to-do, complete it and see the
#     progress; someone off the project cannot reach the list; the list is
#     read-only once its project is archived.
loc="$(curl -s -b "$jar" -o /dev/null -w '%{http_code} %{redirect_url}' --data-urlencode 'project[name]=Live Todos' "$base/projects")"
case "$loc" in "302 $base/projects/"*) ;; *) fail "starting the to-do project gave '$loc'" ;; esac
todo_project_url="${loc#302 }"
loc="$(curl -s -b "$jar" -o /dev/null -w '%{http_code} %{redirect_url}' --data-urlencode 'todo_list[name]=Live List' "$todo_project_url/todo_lists")"
case "$loc" in "303 $todo_project_url/todo_lists/"*) ;; *) fail "starting a to-do list gave '$loc'" ;; esac
list_url="${loc#303 }"
got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' --data-urlencode 'todo[title]=Live todo' "$list_url/todos")"
[ "$got" = "303" ] || fail "adding a to-do gave $got"
completion_path="$(curl -s -b "$jar" "$list_url" | grep -oE '/projects/[0-9]+/todos/[0-9]+/completion' | head -n 1)"
[ -n "$completion_path" ] || fail "the list page has no to-do to complete"
got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' -X POST "$base$completion_path")"
[ "$got" = "303" ] || fail "completing a to-do gave $got"
curl -s -b "$jar" "$list_url" | grep -q "1 of 1 done" || fail "the list does not show the completed to-do in its progress"
got="$(curl -s -b "$other_jar" -o /dev/null -w '%{http_code}' "$list_url")"
[ "$got" = "404" ] || fail "a member not on the project got $got for its to-do list, not 404"
got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' -X POST "$todo_project_url/archive")"
[ "$got" = "303" ] || fail "archiving the to-do project gave $got"
got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' -X DELETE "$base$completion_path")"
[ "$got" = "403" ] || fail "reopening a to-do in an archived project gave $got, not 403"
echo "M4: to-do lists add, complete and show progress, members-only and read-only once archived"

# M5: a message is posted and read by another member; a draft is not found by
#     them; script tags and a javascript: link in a body come back neutralised.
loc="$(curl -s -b "$jar" -o /dev/null -w '%{http_code} %{redirect_url}' --data-urlencode 'project[name]=Live Writing' "$base/projects")"
case "$loc" in "302 $base/projects/"*) ;; *) fail "starting a second project gave '$loc'" ;; esac
writing_url="${loc#302 }"
curl -s -b "$jar" -o /dev/null --data-urlencode "membership[member_id]=$other_id" "$writing_url/memberships"
loc="$(curl -s -b "$jar" -o /dev/null -w '%{http_code} %{redirect_url}' --data-urlencode 'message[title]=Live hello' \
  --data-urlencode 'message[body]=<p>Live body</p><script>alert("live-script")</script><a href="javascript:alert(1)">live link</a>' \
  "$writing_url/messages")"
case "$loc" in "302 $writing_url/messages/"*) ;; *) fail "posting a message gave '$loc'" ;; esac
message_url="${loc#302 }"
page="$(curl -s -b "$other_jar" "$message_url")"
echo "$page" | grep -q "Live body" || fail "another member cannot read a posted message"
echo "$page" | grep -q '<script>alert("live-script")' && fail "a script tag in a message body was rendered"
echo "$page" | grep -qi 'href="javascript:' && fail "a javascript: link in a message body was rendered"
loc="$(curl -s -b "$jar" -o /dev/null -w '%{http_code} %{redirect_url}' --data-urlencode 'note[title]=Live draft' \
  --data-urlencode 'note[body]=<p>Not yet</p>' --data-urlencode 'draft=Save as draft' "$writing_url/notes")"
case "$loc" in "302 $writing_url/notes/"*) ;; *) fail "saving a draft note gave '$loc'" ;; esac
draft_url="${loc#302 }"
got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' "$draft_url")"
[ "$got" = "200" ] || fail "the author got $got for their draft"
got="$(curl -s -b "$other_jar" -o /dev/null -w '%{http_code}' "$draft_url")"
[ "$got" = "404" ] || fail "another member got $got for a draft, not 404"
curl -s -b "$other_jar" "$writing_url/notes" | grep -q "Live draft" && fail "the notes list shows a draft to another member"
echo "M5: messages and notes are shared, drafts are private and bodies are safe"

# M6: a file is uploaded the way the editor does it (start, then the bytes)
#     and put in a comment on a card; a member not on the project and anyone
#     signed out cannot fetch it; Active Storage's own routes serve nothing;
#     an uploaded HTML file comes back as a download that cannot run; a file
#     over the limit or with no real size is refused; images from other sites
#     are dropped and refused by the page's policy; a comment on a draft is
#     not found by others.
upload() { # file, content type; prints the upload's JSON once its bytes are sent
  size="$(wc -c < "$1" | tr -d ' ')"
  sum="$(ruby -rdigest -e 'print Digest::MD5.base64digest(File.binread(ARGV[0]))' "$1")"
  json="$(curl -s -b "$jar" -H 'Content-Type: application/json' \
    -d "{\"blob\":{\"filename\":\"$(basename "$1")\",\"byte_size\":$size,\"checksum\":\"$sum\",\"content_type\":\"$2\"}}" "$base/uploads")"
  put_url="$(printf '%s' "$json" | ruby -rjson -e 'print JSON.parse(STDIN.read).dig("direct_upload", "url")')" || fail "starting an upload gave '$json'"
  got="$(curl -s -o /dev/null -w '%{http_code}' -X PUT -H "Content-Type: $2" -H "Content-MD5: $sum" --data-binary "@$1" "$put_url")"
  [ "$got" = "204" ] || fail "sending an upload's bytes gave $got"
  printf '%s' "$json"
}
json_field() { printf '%s' "$1" | ruby -rjson -e 'print JSON.parse(STDIN.read).fetch(ARGV[0])' "$2"; }
card_url="$board_project/cards/$card_id"
for f in photo.png:image/png page.html:text/html; do
  json="$(upload "test/fixtures/files/${f%%:*}" "${f#*:}")"
  got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' \
    --data-urlencode "comment[body]=<p>Live ${f%%:*}</p><action-text-attachment sgid=\"$(json_field "$json" attachable_sgid)\"></action-text-attachment>" \
    "$card_url/comments")"
  [ "$got" = "303" ] || fail "commenting with ${f%%:*} gave $got"
done
card_page="$(curl -s -b "$jar" "$card_url")"
photo_url="$base$(echo "$card_page" | grep -o '/files/[^"]*/photo.png' | head -n 1)"
page_url="$base$(echo "$card_page" | grep -o '/files/[^"]*/page.html' | head -n 1)"
[ "$photo_url" != "$base" ] && [ "$page_url" != "$base" ] || fail "the card's comments do not link their files"
got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code} %{content_type}' "$photo_url")"
[ "$got" = "200 image/png" ] || fail "a member fetching the photo got '$got'"
got="$(curl -s -b "$other_jar" -o /dev/null -w '%{http_code}' "$photo_url")"
[ "$got" = "404" ] || fail "a member not on the project got $got for a file, not 404"
got="$(curl -s -o /dev/null -w '%{http_code} %{redirect_url}' "$photo_url")"
[ "$got" = "302 $base/session/new" ] || fail "a signed-out request for a file gave '$got'"
signed_id="$(echo "$photo_url" | sed 's|.*/files/\([^/]*\)/.*|\1|')"
for path in blobs/redirect blobs/proxy blobs; do
  got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' "$base/rails/active_storage/$path/$signed_id/photo.png")"
  [ "$got" = "404" ] || fail "Active Storage's /$path route gave $got, not 404"
done
headers="$(curl -s -b "$jar" -D - -o /dev/null "$page_url" | tr -d '\r' | tr 'A-Z' 'a-z')"
echo "$headers" | grep -q '^content-type: application/octet-stream' || fail "an uploaded HTML file was not sent as application/octet-stream"
echo "$headers" | grep -q '^content-disposition: attachment' || fail "an uploaded HTML file was not sent as a download"
echo "$headers" | grep -q '^content-security-policy: .*sandbox' || fail "an uploaded HTML file was sent without a sandbox"
got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json' \
  -d '{"blob":{"filename":"huge.bin","byte_size":999999999999,"checksum":"x","content_type":"application/octet-stream"}}' "$base/uploads")"
[ "$got" = "422" ] || fail "an upload over the size limit gave $got, not 422"
got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json' \
  -d '{"blob":{"filename":"less.bin","byte_size":-5,"checksum":"x","content_type":"application/octet-stream"}}' "$base/uploads")"
[ "$got" = "422" ] || fail "an upload with a negative size gave $got, not 422"
got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' \
  --data-urlencode 'comment[body]=<p>Live tracker</p><img src="https://tracker.example/x.png"><action-text-attachment url="https://tracker.example/y.png" content-type="image/png"></action-text-attachment>' \
  "$card_url/comments")"
[ "$got" = "303" ] || fail "commenting with outside images gave $got"
card_page="$(curl -s -b "$jar" -D "$scratch/card-headers" "$card_url")"
echo "$card_page" | grep -q "Live tracker" || fail "the comment with outside images is missing"
echo "$card_page" | grep -q "tracker.example" && fail "a page shows an image from another site"
tr -d '\r' < "$scratch/card-headers" | grep -qi "^content-security-policy: .*img-src 'self' data: blob:" || fail "pages have no image-limiting Content-Security-Policy"
got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' --data-urlencode 'comment[body]=<p>Live draft talk</p>' "$draft_url/comments")"
[ "$got" = "303" ] || fail "commenting on your own draft gave $got"
edit_path="$(curl -s -b "$jar" "$draft_url" | grep -oE '/projects/[0-9]+/comments/[0-9]+/edit' | head -n 1)"
[ -n "$edit_path" ] || fail "the draft does not show its comment"
got="$(curl -s -b "$other_jar" -o /dev/null -w '%{http_code}' "$base$edit_path")"
[ "$got" = "404" ] || fail "another member got $got for a comment on a draft, not 404"
got="$(curl -s -b "$other_jar" -o /dev/null -w '%{http_code}' --data-urlencode 'comment[body]=<p>Hi</p>' "$draft_url/comments")"
[ "$got" = "404" ] || fail "another member commenting on a draft got $got, not 404"
echo "M6: files are members-only and cannot run, uploads are limited, pages load nothing from elsewhere, and comments on drafts are private"

# M7: the card moved above shows as in progress on what is next and in the
#     activity feed; assigned to its mover it is in their assignments; someone
#     not on the project sees none of it.
owner_id="$(CAIRN_DATA="$live" bin/rails runner 'print Member.find_by!(email_address: "live@example.com").id')"
got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' -X PATCH --data-urlencode 'card[title]=Live Card' \
  --data-urlencode "card[assignee_ids][]=$owner_id" "$card_url")"
[ "$got" = "303" ] || fail "assigning the card gave $got"
page="$(curl -s -b "$jar" "$base/next")"
echo "$page" | grep -q 'Doing <b>1</b>' || fail "what is next does not count the card in Doing"
echo "$page" | grep -q '>Live Card<' || fail "what is next does not list the card in progress"
curl -s -b "$jar" "$base/assignments" | grep -q '>Live Card<' || fail "the assigned card is not in my assignments"
curl -s -b "$jar" "$base/activity" | grep -q 'moved <a[^>]*>Live Card</a> to Doing' || fail "the activity feed does not show the move"
for path in next assignments activity mentions; do
  curl -s -b "$other_jar" "$base/$path" | grep -q 'Live Card' && fail "/$path shows a card to someone not on its project"
done
got="$(curl -s -b "$other_jar" -o /dev/null -w '%{http_code}' "$board_project/activity")"
[ "$got" = "404" ] || fail "a member not on the project got $got for its activity, not 404"
echo "M7: what is next, assignments and activity show your projects and no others"

# M11: search finds a card by the plain text of its description, with the
#      match marked, for someone who can see it and not for someone off its
#      project; an edit is found by its new text only; a deleted step is not
#      found; bin/cairn search rebuild drops and refills the index with the same
#      results.
search() { # cookie jar, query; prints the results list
  curl -s -b "$1" --get --data-urlencode "q=$2" "$base/search" | sed -n '/id="search-results"/,/<\/ol>/p'
}
got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' -X PATCH --data-urlencode 'card[title]=Live zircon' \
  --data-urlencode 'card[description]=<p>Live <strong>quartzite</strong> slab</p>' "$card_url")"
[ "$got" = "303" ] || fail "editing the card gave $got"
curl -s -b "$jar" -o /dev/null --data-urlencode 'step[title]=Live feldspar step' "$card_url/steps"
search "$jar" quartzite | grep -q "<mark>quartzite</mark>" || fail "search does not find the card by its description"
search "$jar" strong | grep -q 'class="search-result"' && fail "search found the HTML of formatted text"
search "$other_jar" quartzite | grep -q 'class="search-result"' && fail "search showed a card to a member not on its project"
search "$other_jar" "live hello" | grep -q 'id="search_message_' || fail "search does not find a message for a member of its project"
search "$jar" feldspar | grep -q 'class="search-result"' || fail "search does not find a step"
curl -s -b "$jar" -o /dev/null -X PATCH --data-urlencode 'card[title]=Live garnet' "$card_url"
search "$jar" zircon | grep -q 'class="search-result"' && fail "search still finds a card by its old title"
search "$jar" garnet | grep -q "<mark>garnet</mark>" || fail "search does not find a card by its new title"
before="$(search "$jar" live | grep -o 'id="[a-z_]*_[0-9]*"' | tr '\n' ' ')"
[ -n "$before" ] || fail "search for 'live' found nothing"
CAIRN_DATA="$live" bin/cairn search rebuild | grep -q "^Indexed [0-9]* items$" || fail "bin/cairn search rebuild did not report what it indexed"
after="$(search "$jar" live | grep -o 'id="[a-z_]*_[0-9]*"' | tr '\n' ' ')"
[ "$before" = "$after" ] || fail "results changed after rebuilding the index: '$before' then '$after'"
step_path="$(curl -s -b "$jar" "$card_url" | grep -oE '/projects/[0-9]+/steps/[0-9]+' | head -n 1)"
got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' -X DELETE "$base$step_path")"
[ "$got" = "303" ] || fail "removing the step gave $got"
search "$jar" feldspar | grep -q 'class="search-result"' && fail "search still finds a removed step"
echo "M11: search finds only what you can see, follows edits and deletes, and rebuilds the same"

# M8: an agent added the headless way creates and moves a card through the
#     API and reads it over MCP; a missing token, a revoked one, a read-only
#     one writing and a project the agent is not on are refused; the token is
#     in neither the database files nor the logs.
cairn_live() { CAIRN_DATA="$live" bin/cairn "$@"; }
agent_id() { cairn_live agent list | awk -F '\t' -v name="$1" '$2 == name { print $1 }'; }
token="$(cairn_live agent add --owner live@example.com --name "Live Agent" 2>/dev/null)"
case "$token" in cairn_*) ;; *) fail "bin/cairn agent add printed '$token', not a token" ;; esac
ro_token="$(cairn_live agent add --owner live@example.com --name "Live Reader" --read-only 2>/dev/null)"
old_token="$(cairn_live agent add --owner live@example.com --name "Live Gone" 2>/dev/null)"
cairn_live agent revoke "$(agent_id "Live Gone")" >/dev/null
for name in "Live Agent" "Live Reader"; do
  got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' --data-urlencode "membership[member_id]=$(agent_id "$name")" "$board_project/memberships")"
  [ "$got" = "303" ] || fail "adding $name to a project gave $got"
done
api() { # token, method, path, [json]; prints the status, then the body on the next lines
  curl -s -w '\n%{http_code}' -X "$2" -H "Authorization: Bearer $1" -H 'Content-Type: application/json' ${4:+-d "$4"} "$base$3" \
    | ruby -e 'lines = STDIN.read.split("\n"); puts lines.pop; puts lines'
}
status_of() { printf '%s\n' "$1" | head -n 1; }
body_of() { printf '%s\n' "$1" | tail -n +2; }
got="$(api "$token" GET /api/projects)"
[ "$(status_of "$got")" = "200" ] || fail "GET /api/projects with a token gave $(status_of "$got")"
body_of "$got" | grep -q '"Live Boards"' || fail "the agent's projects do not include the one it is on"
body_of "$got" | grep -q '"Live Project"' && fail "the agent's projects include one it is not on"
got="$(api "$token" POST "/api/boards/${board_url##*/}/cards" '{"title":"API Card","description":"Made by the agent"}')"
[ "$(status_of "$got")" = "201" ] || fail "creating a card through the API gave $(status_of "$got")"
api_card="$(body_of "$got" | ruby -rjson -e 'print JSON.parse(STDIN.read).fetch("id")')"
got="$(api "$token" PATCH "/api/cards/$api_card" "{\"column_id\":$second_column,\"position\":0}")"
[ "$(status_of "$got")" = "200" ] || fail "moving a card through the API gave $(status_of "$got")"
curl -s -b "$jar" "$board_project/cards/$api_card" | grep -q 'id="card-column">Doing<' || fail "the card moved through the API is not in Doing"
curl -s -b "$jar" "$board_project" | grep -q "Live Agent · Live Owner" || fail "the project does not show whose agent it is"
got="$(curl -s -o /dev/null -w '%{http_code}' "$base/api/projects")"
[ "$got" = "401" ] || fail "the API without a token gave $got, not 401"
got="$(api "$old_token" GET /api/projects)"
[ "$(status_of "$got")" = "401" ] || fail "a revoked agent's token gave $(status_of "$got"), not 401"
got="$(api "$token" GET "/api/projects/${project_url##*/}")"
[ "$(status_of "$got")" = "404" ] || fail "a project the agent is not on gave $(status_of "$got"), not 404"
got="$(api "$ro_token" GET "/api/cards/$api_card")"
[ "$(status_of "$got")" = "200" ] || fail "a read-only token reading a card gave $(status_of "$got")"
got="$(api "$ro_token" PATCH "/api/cards/$api_card" "{\"column_id\":$first_column}")"
[ "$(status_of "$got")" = "403" ] || fail "a read-only token moving a card gave $(status_of "$got"), not 403"
got="$(curl -s -H "Authorization: Bearer $token" -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' \
  -d "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\",\"params\":{\"name\":\"read_item\",\"arguments\":{\"type\":\"card\",\"id\":$api_card}}}" "$base/mcp")"
echo "$got" | grep -q 'Made by the agent' || fail "reading the card over MCP gave '$got'"
got="$(curl -s -G -H "Authorization: Bearer $token" --data-urlencode 'q=agent' "$base/api/search")"
echo "$got" | grep -q "\"id\":$api_card" || fail "an agent's search does not find the card it made"
curl -s -G -H "Authorization: Bearer $token" --data-urlencode 'q=live hello' "$base/api/search" | grep -q '"results":\[\]' \
  || fail "an agent's search finds a message in a project it is not on"
for secret in "$token" "$ro_token" "$old_token"; do
  grep -rqF "${secret#cairn_}" "$live" && fail "an agent token is stored in plain form under the data folder"
  grep -qF "${secret#cairn_}" "$scratch/server.log" log/*.log 2>/dev/null && fail "an agent token is in a log"
done
echo "M8: agents create, move, find and read cards through the API and MCP; bad, revoked, read-only and off-project tokens are refused; tokens are never stored"

# M9: the owner makes a connector token on their profile and assigns their
#     agent the card; a stand-in connector (curl) takes the request once,
#     with only the title, plain description and link in its text, reports
#     it started and finished with its claim (a wrong claim is refused), and
#     the card says so. Agent and connector tokens do not work on each
#     other's routes, and another person's connector cannot see the request.
connector_token() { # cookie jar; prints the token the profile shows once
  curl -s -b "$1" --data-urlencode 'connector_token[name]=Live connector' "$base/connector_tokens" | grep -o 'cairnc_[1-9A-HJ-NP-Za-km-z]*' | head -n 1
}
connector="$(connector_token "$jar")"
[ -n "$connector" ] || fail "making a connector token showed no token"
other_connector="$(connector_token "$other_jar")"
got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' -X PATCH --data-urlencode 'card[title]=Live work' \
  --data-urlencode "card[assignee_ids][]=$(agent_id "Live Agent")" "$card_url")"
[ "$got" = "303" ] || fail "assigning the agent the card gave $got"
curl -s -b "$jar" "$card_url" | grep -q 'Queued, waiting for a connector' || fail "the card does not say its request waits for a connector"
got="$(api "$connector" GET '/api/connector/work?wait=0')"
[ "$(status_of "$got")" = "200" ] || fail "taking work gave $(status_of "$got")"
work="$(body_of "$got")"
work_id="$(json_field "$work" id)"
claim="$(json_field "$work" claim)"
[ "$(json_field "$work" status)" = "queued" ] || fail "the work taken is not queued: $work"
expected="$(printf 'Live work\n\nLive quartzite slab\n\n%s' "$card_url")"
[ "$(json_field "$work" text)" = "$expected" ] || fail "the text sent was '$(json_field "$work" text)'"
got="$(api "$connector" GET '/api/connector/work?wait=0')"
[ "$(status_of "$got")" = "204" ] || fail "a second take gave $(status_of "$got"), not 204"
[ "$(status_of "$(api "$token" GET '/api/connector/work?wait=0')")" = "401" ] || fail "an agent token was taken by the connector API"
[ "$(status_of "$(api "$connector" GET /api/projects)")" = "401" ] || fail "a connector token was taken by the agent API"
[ "$(status_of "$(api "$other_connector" GET "/api/connector/work/$work_id")")" = "404" ] || fail "another person's connector can see the request"
got="$(api "$connector" POST "/api/connector/work/$work_id/started" '{"claim":"stale"}')"
[ "$(status_of "$got")" = "409" ] || fail "reporting started with a wrong claim gave $(status_of "$got"), not 409"
got="$(api "$connector" POST "/api/connector/work/$work_id/started" "{\"claim\":\"$claim\"}")"
[ "$(json_field "$(body_of "$got")" status)" = "started" ] || fail "reporting started gave '$got'"
curl -s -b "$jar" "$card_url" | grep -q 'class="work-status work-status--started">Started' || fail "the card does not say its request started"
got="$(api "$connector" POST "/api/connector/work/$work_id/finished" "{\"claim\":\"$claim\",\"exit_status\":0}")"
[ "$(json_field "$(body_of "$got")" status)" = "finished" ] || fail "reporting finished gave '$got'"
[ "$(json_field "$(body_of "$(api "$connector" GET "/api/connector/work/$work_id")")" status)" = "finished" ] || fail "the request does not read as finished"
curl -s -b "$jar" "$card_url" | grep -q 'class="work-status work-status--finished">Finished' || fail "the card does not say its request finished"
for secret in "$connector" "$other_connector"; do
  grep -rqF "${secret#cairnc_}" "$live" && fail "a connector token is stored in plain form under the data folder"
  grep -qF "${secret#cairnc_}" "$scratch/server.log" log/*.log 2>/dev/null && fail "a connector token is in a log"
done
echo "M9: a work request goes from queued to finished through the connector API, sending only the item's text"

# M10: the app installs (manifest, service worker under the page policy);
#      this install's VAPID key is made in the data folder, private; a device
#      turns push on; an assignment is pushed to the assignee and not to the
#      member who made it; a subscription the push service reports as gone is
#      removed; work the owner asked an agent for fails and their device is
#      told; "send a test" emails through the owner's mail server.
manifest="$(curl -s -w '\n%{http_code} %{content_type}' "$base/manifest.json")"
echo "$manifest" | tail -n 1 | grep -q '^200 application/json' || fail "the manifest gave '$(echo "$manifest" | tail -n 1)'"
echo "$manifest" | grep -q '"display": "standalone"' || fail "the manifest does not make an installable app"
headers="$(curl -s -D - -o "$scratch/sw.js" "$base/service-worker.js" | tr -d '\r' | tr 'A-Z' 'a-z')"
echo "$headers" | grep -q '^content-type: text/javascript' || fail "the service worker is not served as JavaScript"
echo "$headers" | grep -q "^content-security-policy: default-src 'self'" || fail "the service worker is served without the page policy"
grep -q 'notificationclick' "$scratch/sw.js" || fail "the service worker does not open items when a notification is tapped"
curl -s -b "$jar" -D "$scratch/settings-headers" "$base/settings/notifications" > "$scratch/settings.html"
tr -d '\r' < "$scratch/settings-headers" | grep -i '^content-security-policy:' | grep -qiE 'https?://' && fail "the page policy names another site"
key="$(grep -o 'data-push-key-value="[^"]*"' "$scratch/settings.html" | sed 's/.*="\(.*\)"/\1/')"
[ -n "$key" ] || fail "the notification settings page has no push key"
[ -f "$live/vapid.json" ] || fail "the VAPID keys are not in the data folder"
mode="$(ruby -e 'printf "%o", File.stat(ARGV[0]).mode & 0777' "$live/vapid.json")"
[ "$mode" = "600" ] || fail "the VAPID keys file is mode $mode, not 600"
[ "$key" = "$(ruby -rjson -e 'print JSON.parse(File.read(ARGV[0]))["public_key"]' "$live/vapid.json")" ] || fail "the page's push key is not the install's"
git ls-files | grep -q 'vapid\.json$' && fail "VAPID keys are in the repository"
push_on() { # cookie jar, endpoint name; turns push on for a new fake browser
  keys="$(ruby -ropenssl -rbase64 -e 'k = OpenSSL::PKey::EC.generate("prime256v1"); print Base64.urlsafe_encode64(k.public_key.to_octet_string(:uncompressed), padding: false), " ", Base64.urlsafe_encode64(Random.bytes(16), padding: false)')"
  got="$(curl -s -b "$1" -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json' \
    -d "{\"endpoint\":\"http://127.0.0.1:$push_port/push/$2\",\"keys\":{\"p256dh\":\"${keys% *}\",\"auth\":\"${keys#* }\"}}" "$base/settings/notifications/devices")"
  [ "$got" = "201" ] || fail "turning push on for $2 gave $got"
}
push_on "$other_jar" other-phone
push_on "$other_jar" gone
push_on "$jar" owner-laptop
sent() { grep -c "$1" "$scratch/sent.log" 2>/dev/null || true; }
wait_for_sent() { # pattern; waits until the fake services have seen it
  tries=0
  until [ "$(sent "$1")" -gt 0 ]; do
    tries=$((tries + 1))
    [ "$tries" -lt 40 ] || fail "nothing matching '$1' was sent"
    sleep 0.25
  done
}
loc="$(curl -s -b "$jar" -o /dev/null -w '%{http_code} %{redirect_url}' --data-urlencode 'todo_list[name]=Live Alerts' "$writing_url/todo_lists")"
alert_list="${loc#303 }"
curl -s -b "$jar" -o /dev/null --data-urlencode 'todo[title]=Live mine' --data-urlencode "todo[assignee_ids][]=$owner_id" "$alert_list/todos"
curl -s -b "$jar" -o /dev/null --data-urlencode 'todo[title]=Live yours' --data-urlencode "todo[assignee_ids][]=$other_id" "$alert_list/todos"
wait_for_sent "push /push/other-phone 201"
wait_for_sent "push /push/gone 410"
sleep 1
[ "$(sent 'push /push/owner-laptop')" = "0" ] || fail "the owner was pushed about their own assignment"
curl -s -b "$other_jar" "$base/settings/notifications" | grep -q '/push/gone' && fail "a subscription the push service reported gone is still listed"
curl -s -b "$other_jar" "$base/settings/notifications" | grep -q '/push/other-phone' || fail "the working device is no longer listed"
# Work the owner asked their agent for fails: the owner's device is told.
curl -s -b "$jar" -o /dev/null -X PATCH --data-urlencode 'card[title]=Live work' --data-urlencode 'card[assignee_ids][]=' "$card_url"
curl -s -b "$jar" -o /dev/null -X PATCH --data-urlencode 'card[title]=Live work' \
  --data-urlencode "card[assignee_ids][]=$(agent_id "Live Agent")" "$card_url"
work="$(body_of "$(api "$connector" GET '/api/connector/work?wait=0')")"
work_id="$(json_field "$work" id)" claim="$(json_field "$work" claim)"
api "$connector" POST "/api/connector/work/$work_id/started" "{\"claim\":\"$claim\"}" >/dev/null
api "$connector" POST "/api/connector/work/$work_id/finished" "{\"claim\":\"$claim\",\"exit_status\":1}" >/dev/null
wait_for_sent "push /push/owner-laptop 201"
got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' -X POST "$base/settings/notifications/test")"
[ "$got" = "303" ] || fail "sending a test gave $got"
wait_for_sent "mail live@example.com Test email from Cairn"
tries=0
until [ "$(sent 'push /push/owner-laptop 201')" -ge 2 ]; do
  tries=$((tries + 1))
  [ "$tries" -lt 40 ] || fail "the test push did not reach the owner's device"
  sleep 0.25
done
echo "M10: Cairn installs, pushes to the right device and not for your own actions, tells you when agent work ends, drops expired subscriptions, and emails through SMTP"
# M12: behind the tunnel each visitor has their own sign-in limit, by the
#      address Cloudflare saw; a backup taken while the app runs is restored
#      over changed data once it is stopped (refused while it runs and without
#      --replace, with a safety copy kept), and the earlier card and its file
#      are back.
tunnel_sign_in() { # visitor address, password; prints the page signed in to or the flash
  curl -s -L -b "$scratch/tunnel-$1" -c "$scratch/tunnel-$1" -H "CF-Connecting-IP: $1" --data-urlencode email_address=live@example.com --data-urlencode "password=$2" "$base/session"
}
i=0
while [ "$i" -lt 10 ]; do tunnel_sign_in 203.0.113.10 wrong >/dev/null; i=$((i + 1)); done
tunnel_sign_in 203.0.113.10 live-check-pass | grep -q "Too many attempts" || fail "eleven sign-ins from one visitor through the tunnel were not limited"
tunnel_sign_in 203.0.113.11 live-check-pass | grep -q "Too many attempts" && fail "another visitor through the tunnel shared the first one's sign-in limit"
cairn_live backup "$scratch/live-backup.tar.gz" 2>/dev/null || fail "bin/cairn backup failed while the app runs"
got="$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' -X PATCH --data-urlencode 'card[title]=Live after backup' "$card_url")"
[ "$got" = "303" ] || fail "renaming the card after the backup gave $got"
cairn_live restore "$scratch/live-backup.tar.gz" --replace 2>"$scratch/restore.err" && fail "a restore went ahead while the app runs"
grep -q "Cairn is running" "$scratch/restore.err" || fail "the restore refused while the app runs said: $(cat "$scratch/restore.err")"
kill "$server_pid"
wait "$server_pid" 2>/dev/null || true
server_pid=""
cairn_live restore "$scratch/live-backup.tar.gz" 2>"$scratch/restore.err" && fail "a restore over existing data went ahead without --replace"
grep -q "add --replace" "$scratch/restore.err" || fail "the refused restore said: $(cat "$scratch/restore.err")"
[ "$(CAIRN_DATA="$live" bin/rails runner 'print Card.exists?(title: "Live after backup")')" = "true" ] || fail "a refused restore changed the data"
cairn_live restore "$scratch/live-backup.tar.gz" --replace 2>/dev/null || fail "bin/cairn restore --replace failed"
ls "$live"/safety/before-restore-*.tar.gz >/dev/null 2>&1 || fail "the restore kept no safety copy"
start_server
card_page="$(curl -s -b "$jar" "$card_url")"
echo "$card_page" | grep -q "Live work" || fail "the card's title from before the backup is not back"
echo "$card_page" | grep -q "Live after backup" && fail "the card still has the title from after the backup"
got="$(curl -s -b "$jar" "$photo_url" | cmp -s - test/fixtures/files/photo.png && echo same)"
[ "$got" = "same" ] || fail "the card's photo is not back after the restore"
echo "M12: visitors through the tunnel are limited apart, and a backup made while running restores the earlier data and files"

echo "accept: ok"
finished=yes
