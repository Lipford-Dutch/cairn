#!/usr/bin/env bash
# Opens the finished desktop app as a person would, and waits until its window
# has been given a page by its own server, without an error. The styles and
# scripts that page names must be there too. Then quits the app: nothing that
# runs from its folder may be left.
#
#   desktop-start.sh <the app's data folder> <the folder it is installed in> <program>
#
# Needs only what a minimal system has.
set -euo pipefail
log="$1/logs/desktop.log"
folder="$2"
shift 2
# The app's server logs only warnings unless told; here the requests are wanted.
export RAILS_LOG_LEVEL=info

# The answer to a GET: its first line, or all of it.
get() {
  (
    exec 3<> "/dev/tcp/127.0.0.1/$port"
    printf 'GET %s HTTP/1.0\r\nHost: 127.0.0.1\r\n\r\n' "$1" >&3
    "$2" <&3
  ) 2> /dev/null
}

first_line() {
  local line
  read -r line && echo "$line"
}

answers() {
  [[ "$(get "$1" first_line)" == *" 200 "* ]]
}

# The address of a page the window was given without an error. That a page was
# asked for says nothing yet, and a redirect is no page. /up is not in the log.
page() {
  local id
  for id in $(grep -o '\[[0-9a-f-]*\] Completed 200 ' "$log" | grep -o '[0-9a-f-]\{36\}'); do
    grep -q "\[$id\] Processing by .* as HTML" "$log" || continue
    grep "\[$id\] Started GET " "$log" | grep -o '"/[^"]*"' | tr -d '"'
    return
  done
  return 1
}

# Every program that runs, with its path, one to a line.
programs() {
  local exe path
  case "$(uname -s)" in
    Linux)
      for exe in /proc/[0-9]*/exe; do
        path="$(readlink "$exe")" && echo "$exe $path"
      done
      ;;
    Darwin) lsof -w -d txt -Fn | grep '^n' ;;
    *) powershell -NoProfile -Command 'Get-Process | Where-Object Path | ForEach-Object { "$($_.Id) $($_.Path)" }' ;;
  esac 2> /dev/null || true
}

# Those from the app's folder. None at all is no answer: this script runs too.
from_folder() {
  local all
  all="$(programs)"
  [ -n "$all" ] || { echo "what runs here cannot be read"; return; }
  grep -iF -- "$folder" <<< "$all" || true
}

fail() {
  echo "FAIL $1"
  cat "$log" 2> /dev/null || echo "There is no $log"
  kill "$app" 2> /dev/null || true
  exit 1
}

[ ! -e "$log" ] || { echo "Cairn was already used here: $log"; exit 1; }
"$@" &
app=$!
port=""
path=""
until [ -n "$port" ] && answers /up && path="$(page)"; do
  kill -0 "$app" 2> /dev/null || fail "the app closed"
  ! grep -q '\] Completed [45]' "$log" 2> /dev/null || fail "the server answered the window with an error"
  [ "$SECONDS" -lt 180 ] || fail "no page in the window after $SECONDS s"
  sleep 1
  port="$(grep -o 'Listening on http://127\.0\.0\.1:[0-9]*' "$log" 2> /dev/null | tail -n 1 | grep -o '[0-9]*$' || true)"
done
echo "PASS the server gave the window $path without an error, after $SECONDS s"

# Files are not in the log, so they are asked for here.
files="$(get "$path" cat | grep -oE '"/assets/[^"]+"' | tr -d '"' | sort -u || true)"
styles="$(grep -c '\.css$' <<< "$files" || true)"
scripts="$(grep -c '\.js$' <<< "$files" || true)"
[ "$styles" -gt 0 ] && [ "$scripts" -gt 0 ] || fail "$path names $styles styles and $scripts scripts"
for file in $files; do
  answers "$file" || fail "$path needs $file, which the server does not have"
done
echo "PASS the server has all $(wc -w <<< "$files" | tr -d ' ') files of $path, $styles styles and $scripts scripts among them"

# Or finding nothing below would prove nothing.
grep -qi ruby <<< "$(from_folder)" || fail "the server is not among the programs seen to run from $folder"

# Windows has no signal to ask with: there its window is closed.
case "$(uname -s)" in
  MINGW* | MSYS* | CYGWIN*) taskkill //IM cairn-desktop.exe ;;
  *) kill "$app" ;;
esac
limit=$((SECONDS + 40))
left=""
until ! kill -0 "$app" 2> /dev/null && ! answers /up && left="$(from_folder)" && [ -z "$left" ]; do
  [ "$SECONDS" -lt "$limit" ] || fail "still there after the app was asked to quit: ${left:-the app or its server}"
  sleep 1
done
echo "PASS the app quit, its server stopped, and nothing runs from $folder"
