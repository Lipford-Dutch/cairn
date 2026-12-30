#!/usr/bin/env bash
# The desktop app's own window, opened and driven: a button that asks must show
# its question, do nothing on "no" and act on "yes"
# (desktop/src-tauri/src/window_check.rs). The release workflow runs it on every
# system before the installer is built.
#
#   bash scripts/desktop-window-check.sh run BINARY       # built with --features window-check
#   bash scripts/desktop-window-check.sh absent BINARY... # a build to ship: fails if it is in there
#
# "run" needs a screen (Xvfb will do on Linux) and the staged resources beside
# the binary, as `tauri build` leaves them. On Linux and macOS its data goes to a
# scratch folder it removes. On Windows the app always uses the person's own
# folder, so it refuses to start when there is one.
set -euo pipefail
MARKER="cairn-window-check"
fail() { echo "window: $*" >&2; exit 1; }
# Not grep -q: with pipefail it can end the pipe early.
has_marker() { [ "$(LC_ALL=C grep -a -c -e "$MARKER" "$1" || true)" != 0 ]; }

SCRATCH=
DATA=
APP=
WINDOWS=
# The bash of macOS ends with 0 when a variable is not set and there is a trap,
# so only a script that got to its last line has passed.
finished=
finish() {
  status=$?
  trap - EXIT INT TERM
  [ -n "$finished" ] || [ "$status" -ne 0 ] || status=1
  if [ -n "$APP" ] && kill -0 "$APP" 2>/dev/null; then
    # Asked first: the app stops its server on its way out.
    kill "$APP" 2>/dev/null || true
    sleep 5
    kill -9 "$APP" 2>/dev/null || true
    cat "$OUT"
  fi
  if [ "$status" -ne 0 ] && [ -n "$DATA" ] && [ -f "$DATA/logs/desktop.log" ]; then
    echo "window: the server's log, its last 100 lines:"
    tail -n 100 "$DATA/logs/desktop.log" | cut -c1-1000
  fi
  # Windows lets a file go a moment after the process that held it.
  if [ -n "$SCRATCH" ]; then rm -rf "$SCRATCH" 2>/dev/null || true; fi
  if [ -n "$WINDOWS" ] && [ -n "$DATA" ]; then rm -rf "$DATA" 2>/dev/null || true; fi
  exit "$status"
}
trap finish EXIT
trap 'exit 130' INT TERM

absent() {
  for binary in "$@"; do
    if has_marker "$binary"; then fail "$binary has the window check in it; it must not be shipped"; fi
    echo "window: PASS: no window check in $binary"
  done
}

run() {
  BINARY=$1
  # What "absent" looks for has to be in this one, or it would find nothing ever.
  has_marker "$BINARY" || fail "$BINARY was not built with --features window-check"

  BASE="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
  if command -v cygpath > /dev/null; then BASE=$(cygpath -u "$BASE"); fi
  SCRATCH=$(mktemp -d "$BASE/cairn-window.XXXXXX")
  OUT="$SCRATCH/window.log"
  : > "$OUT"
  case "$(uname -s)" in
    MINGW* | MSYS* | CYGWIN*)
      WINDOWS=1
      own="$(cygpath -u "$APPDATA")/com.lipforddutch.cairn"
      [ ! -e "$own" ] || fail "$own exists: this computer has a Cairn of its own"
      DATA="$own" ;; # and removed at the end
    Darwin)
      export HOME="$SCRATCH/home"
      DATA="$HOME/Library/Application Support/com.lipforddutch.cairn"
      mkdir -p "$HOME/Library/Application Support" ;;
    *)
      export HOME="$SCRATCH/home"
      export XDG_DATA_HOME="$HOME/data" XDG_CONFIG_HOME="$HOME/config" XDG_CACHE_HOME="$HOME/cache"
      DATA="$XDG_DATA_HOME/com.lipforddutch.cairn"
      mkdir -p "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" ;;
  esac

  echo "window: opening the app"
  "$BINARY" > "$OUT" 2>&1 &
  APP=$!
  n=0
  while kill -0 "$APP" 2>/dev/null; do
    if [ "$n" -ge 540 ]; then
      fail "still running after 9 minutes"
    fi
    sleep 1
    n=$((n + 1))
  done
  code=0
  wait "$APP" || code=$?
  APP=
  cat "$OUT"
  [ "$code" -eq 0 ] || fail "the app ended with $code"
  # Ending well is not enough: an app that closed early did not check anything.
  [ "$(tr -d '\r' < "$OUT" | grep -c -x -e "$MARKER: PASS")" = 1 ] || fail "the app did not say it passed"
  echo "window: PASS"
}

command=${1:-}
[ "$#" -ge 2 ] || fail "usage: desktop-window-check.sh run BINARY | absent BINARY..."
shift
for binary in "$@"; do [ -s "$binary" ] || fail "no binary at $binary"; done
case "$command" in
  run) run "$1" ;;
  absent) absent "$@" ;;
  *) fail "unknown command $command" ;;
esac
finished=yes
