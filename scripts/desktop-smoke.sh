#!/usr/bin/env bash
# The desktop app's bundled server, started, used for one background job and
# stopped, the way the app does it (desktop/src-tauri/src/main.rs,
# configure_rails_cmd and activate_profile). The release workflow runs it on
# every system after the Ruby runtime and the app are staged and before the
# installer is built, so no installer ships a server that cannot start or run
# jobs.
#
#   bash scripts/desktop-smoke.sh [resources dir]
#
# The resources dir holds ruby/ and app/ (default desktop/src-tauri/resources).
# Every file it writes goes to a scratch folder it removes, except what Rails
# leaves under the app's own tmp/, log/ and storage/, which it removes too.
# Runs on Linux, macOS (bash 3.2) and Git Bash on Windows.
set -euo pipefail
# The step's own output, kept: bash 3.2 (macOS) runs the EXIT trap with the
# redirection of the command that failed still in place, and the trap that
# printed the server's log then appended it to itself until the disk filled.
exec 3>&1 4>&2

RES_DIR=$(cd "${1:-desktop/src-tauri/resources}" && pwd)
APP_DIR="$RES_DIR/app"
RUBY_DIR="$RES_DIR/ruby/bin"
WINDOWS=
case "$(uname -s)" in MINGW* | MSYS* | CYGWIN*) WINDOWS=1 ;; esac
if [ -n "$WINDOWS" ]; then RUBY="$RUBY_DIR/ruby.exe"; else RUBY="$RUBY_DIR/ruby"; fi
[ -x "$RUBY" ] || { echo "smoke: no bundled Ruby at $RUBY" >&2; exit 1; }
[ -f "$APP_DIR/bin/rails" ] || { echo "smoke: no bundled app at $APP_DIR" >&2; exit 1; }

# A path as the bundled Ruby reads it: Windows form under Git Bash.
native() { if [ -n "$WINDOWS" ]; then cygpath -w "$1"; else printf '%s\n' "$1"; fi; }

BASE="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
if [ -n "$WINDOWS" ]; then BASE=$(cygpath -u "$BASE"); fi
SCRATCH=$(mktemp -d "$BASE/cairn-smoke.XXXXXX")
DATA="$SCRATCH/data"
TMP_DIR="$SCRATCH/tmp"
LOG="$SCRATCH/server.log"
RUNNER_OUT="$SCRATCH/runner.log"
mkdir -p "$DATA" "$TMP_DIR/bootsnap"
BEFORE="$SCRATCH/before.txt"
(cd "$APP_DIR" && find tmp log storage -mindepth 1 2>/dev/null | sort) > "$BEFORE"

# The bundled Ruby runs with its own folder and the system's on PATH only, as
# on a computer that has never had Ruby, Homebrew or a compiler: a library it
# finds only on the build machine fails here (the app itself adds the user's
# PATH after its Ruby; this is stricter).
if [ -n "$WINDOWS" ]; then
  SYSROOT=$(cygpath -u "${SYSTEMROOT:-C:\\Windows}")
  RUN_PATH="$RUBY_DIR:$SYSROOT/System32:$SYSROOT:$SYSROOT/System32/Wbem"
else
  RUN_PATH="$RUBY_DIR:/usr/bin:/bin:/usr/sbin:/sbin"
fi
# Every command this script waits for has a deadline: it is stopped, and the
# smoke fails, when it overruns (no `timeout` on macOS). The command runs as
# its own process, so stopping it stops Ruby, not a subshell around it.
# The server's output is capped: past 50 MB something is looping, and a
# runner whose disk fills dies without a log (a macOS run did).
LOG_LIMIT=$((50 * 1024 * 1024))
log_overflow() {
  for out in "$LOG" "$RUNNER_OUT"; do
    if [ -f "$out" ] && [ "$(wc -c < "$out" | tr -d ' ')" -gt "$LOG_LIMIT" ]; then
      echo "smoke: $(basename "$out") passed 50 MB; stopped" >&2
      return 0
    fi
  done
  return 1
}

# A Ruby file run by rails runner, its output kept to a file: the smoke's own
# lines are shown, and the rest only if it fails.
run_script() {
  : > "$RUNNER_OUT"
  if ruby_within 300 bin/rails runner "$(native "$1")" > "$RUNNER_OUT" 2>&1; then
    grep -e '^smoke:' "$RUNNER_OUT" || true
  else
    echo "smoke: rails runner failed; its last 200 lines:"
    tail -n 200 "$RUNNER_OUT" | cut -c1-2000
    return 1
  fi
}

CHILD=
within() {
  limit=$1
  shift
  "$@" &
  CHILD=$!
  n=0
  while kill -0 "$CHILD" 2>/dev/null; do
    if log_overflow; then
      kill -9 "$CHILD" 2>/dev/null || true
      CHILD=
      return 1
    fi
    if [ "$n" -ge $((limit * 10)) ]; then
      echo "smoke: still running after $limit seconds, stopped: $*" >&2
      kill -9 "$CHILD" 2>/dev/null || true
      CHILD=
      return 1
    fi
    sleep 0.1
    n=$((n + 1))
  done
  code=0
  wait "$CHILD" || code=$?
  CHILD=
  return "$code"
}
ruby_within() {
  limit=$1
  shift
  within "$limit" env PATH="$RUN_PATH" "$RUBY" "$@"
}

free_port() { ruby_within 60 -rsocket -e 'puts TCPServer.open("127.0.0.1", 0) { |s| s.addr[1] }' | tr -d '\r'; }
PORT=$(free_port)
SECRET=$(ruby_within 60 -rsecurerandom -e 'puts SecureRandom.hex(64)' | tr -d '\r')

# configure_rails_cmd's environment, one for one (PATH as above).
export RAILS_ENV=production CAIRN_DESKTOP=1 RAILS_LOG_LEVEL=warn CAIRN_HOSTS=127.0.0.1,localhost
export CAIRN_DATA CAIRN_URL="http://127.0.0.1:$PORT"
CAIRN_DATA=$(native "$DATA")
export SECRET_KEY_BASE="$SECRET"
export SOLID_QUEUE_IN_PUMA=1 RAILS_SERVE_STATIC_FILES=true RAILS_LOG_TO_STDOUT=true
export PORT
export BUNDLE_GEMFILE BUNDLE_PATH BUNDLE_DEPLOYMENT=true BUNDLE_WITHOUT=development:test
BUNDLE_GEMFILE=$(native "$APP_DIR/Gemfile")
BUNDLE_PATH=$(native "$APP_DIR/vendor/bundle")
export TMPDIR TEMP TMP BOOTSNAP_CACHE_DIR PIDFILE
TMPDIR=$(native "$TMP_DIR"); TEMP="$TMPDIR"; TMP="$TMPDIR"
BOOTSNAP_CACHE_DIR=$(native "$TMP_DIR/bootsnap")
PIDFILE=$(native "$TMP_DIR/server.pid")
unset GEM_HOME GEM_PATH RUBYOPT XDG_DATA_HOME XDG_CONFIG_HOME XDG_CACHE_HOME
# Gems the person running this installed for themselves must not stand in for
# a missing one.
export HOME="$SCRATCH/home"
mkdir -p "$HOME"

# On any exit: whatever it started is stopped, the server with every process
# it forked (its own process group outside Windows; the process tree there).
SERVER=
WINPID=
# The bash of macOS ends with 0 when a variable is not set and there is a trap,
# so only a script that got to its last line has passed.
finished=
finish() {
  status=$?
  [ -n "$finished" ] || [ "$status" -ne 0 ] || status=1
  exec 1>&3 2>&4
  set +e
  trap - EXIT INT TERM
  if [ -n "$CHILD" ]; then kill -9 "$CHILD" 2>/dev/null || true; fi
  if [ -n "$SERVER" ]; then
    if [ -n "$WINDOWS" ]; then
      [ -z "$WINPID" ] || taskkill //PID "$WINPID" //T //F > /dev/null 2>&1 || true
      kill -9 "$SERVER" 2>/dev/null || true
    else
      kill -TERM -- "-$SERVER" 2>/dev/null || true
      sleep 2
      kill -KILL -- "-$SERVER" 2>/dev/null || true
    fi
  fi
  if [ "$status" -ne 0 ] && [ -f "$LOG" ]; then
    echo "smoke: the server's output ($(wc -c < "$LOG" | tr -d ' ') bytes), its last 200 lines:"
    tail -n 200 "$LOG" | cut -c1-2000
  fi
  (cd "$APP_DIR" && find tmp log storage -mindepth 1 2>/dev/null | sort) | comm -13 "$BEFORE" - |
    while IFS= read -r made; do rm -rf "${APP_DIR:?}/$made"; done
  rm -rf "$SCRATCH"
  exit "$status"
}
trap finish EXIT
trap 'exit 130' INT TERM

cd "$APP_DIR"
step() { echo "smoke: $*"; }
step "$(ruby_within 60 --version)"
step "Process.respond_to?(:fork): $(ruby_within 60 -e 'print Process.respond_to?(:fork)')"

step "db:prepare"
if ! ruby_within 300 bin/rails db:prepare >> "$LOG" 2>&1; then
  echo "smoke: db:prepare failed" >&2
  exit 1
fi

# activate_profile's command line.
set -- -rbundler/setup -rpuma/cli -e "Puma::CLI.new(ARGV).run" -- \
  -C config/puma.rb -b "tcp://127.0.0.1:$PORT" -e production --pidfile "$PIDFILE"
step "starting the server on port $PORT"
if [ -z "$WINDOWS" ]; then set -m; fi # its own process group, as the app gives it
PATH="$RUN_PATH" "$RUBY" "$@" >> "$LOG" 2>&1 &
SERVER=$!
set +m

# GET /up answers 200 within 120 seconds, while the server is still running.
up=
i=0
while [ "$i" -lt 240 ]; do
  kill -0 "$SERVER" 2>/dev/null || { echo "smoke: the server stopped during startup" >&2; exit 1; }
  if log_overflow; then exit 1; fi
  if [ "$(curl -s --max-time 5 -o /dev/null -w '%{http_code}' "http://127.0.0.1:$PORT/up" || true)" = "200" ]; then up=1; break; fi
  sleep 0.5
  i=$((i + 1))
done
[ -n "$up" ] || { echo "smoke: GET /up did not answer 200 within 120 seconds" >&2; exit 1; }
step "GET /up answered 200"
WINPID=$(tr -d '\r\n' < "$TMP_DIR/server.pid" 2>/dev/null || true)

# What a person's computer has to manage: a checked HTTPS connection out
# (webhooks, push, connected apps), push keys, and real jobs, enqueued from
# outside the server and finished by its workers. rails runner runs inside the
# executor, whose query cache would hide the worker's writes: every read here
# is uncached.
cat > "$SCRATCH/job.rb" <<'RUBY'
$stdout.sync = true
puts "smoke: #{OpenSSL::OPENSSL_LIBRARY_VERSION}, openssl gem #{OpenSSL::VERSION}"
WebPush.generate_key
answer = Net::HTTP.get_response(URI("https://github.com/"))
puts "smoke: HTTPS to github.com, certificate checked: #{answer.code}"
deadline = Time.now + 120
[ ExpireSessionsJob, NightlyBackupJob ].each do |kind|
  id = kind.perform_later.provider_job_id or abort("smoke: #{kind} was not enqueued")
  loop do
    record = SolidQueue::Job.uncached { SolidQueue::Job.includes(:failed_execution).find(id) }
    abort "smoke: #{kind} failed: #{record.failed_execution.exception_class}: #{record.failed_execution.message}" if record.failed?
    break puts("smoke: #{kind} finished") if record.finished?
    abort "smoke: #{kind} did not finish in time" if Time.now > deadline
    sleep 1
  end
end
backups = Dir[File.join(ENV.fetch("CAIRN_DATA").tr("\\", "/"), "backups", "*.tar.gz")]
abort "smoke: the nightly backup wrote no archive" if backups.empty?
puts "smoke: backup written: #{File.basename(backups.first)}, #{File.size(backups.first)} bytes"
kinds = SolidQueue::Process.uncached { SolidQueue::Process.pluck(:kind) }
abort "smoke: no Solid Queue processes registered" if kinds.empty?
puts "smoke: Solid Queue processes: #{kinds.tally.map { |k, n| "#{k} x#{n}" }.join(", ")}"
RUBY
run_script "$SCRATCH/job.rb"

# Stopped the way the app stops it, and gone within 10 seconds.
if [ -n "$WINDOWS" ]; then
  step "ending the process, as the app does on Windows"
  taskkill //PID "$WINPID" //F > /dev/null
else
  step "stopping with SIGTERM"
  kill -TERM "$SERVER"
fi
i=0
while kill -0 "$SERVER" 2>/dev/null; do
  [ "$i" -lt 100 ] || { echo "smoke: the server was still running 10 seconds after it was asked to stop" >&2; exit 1; }
  if log_overflow; then exit 1; fi
  sleep 0.1
  i=$((i + 1))
done
wait "$SERVER" || true
if [ -n "$WINDOWS" ] && [ -n "$WINPID" ] && within 30 tasklist //FI "PID eq $WINPID" //NH //FO CSV | grep -q -e "\"$WINPID\""; then
  echo "smoke: process $WINPID is still running" >&2; exit 1
fi
if [ -z "$WINDOWS" ] && kill -0 -- "-$SERVER" 2>/dev/null; then
  echo "smoke: processes the server started were still running after it stopped" >&2; exit 1
fi
SERVER=
step "the server stopped"

# Started once more, now by a program that holds the server's input open as the
# app does, and that is then killed: the server has to answer, and to stop.
cat > "$SCRATCH/app.rb" <<'RUBY'
input, KEEP = IO.pipe
log = ENV.fetch("SERVER_LOG")
group = Gem.win_platform? ? {} : { pgroup: true }
server = spawn({ "CAIRN_STOP_WITH_APP" => "1" }, *ARGV, in: input, %i[out err] => [ log, "a" ], **group)
File.write(ENV.fetch("PIDS"), "#{Process.pid} #{server}\n")
sleep
RUBY
step "starting the server again, as the app does"
SERVER_LOG=$(native "$LOG") PIDS=$(native "$SCRATCH/pids") PATH="$RUN_PATH" \
  "$RUBY" "$(native "$SCRATCH/app.rb")" "$(native "$RUBY")" "$@" &
HOLDER=$!
answers() { [ "$(curl -s --max-time 5 -o /dev/null -w '%{http_code}' "http://127.0.0.1:$PORT/up" || true)" = "200" ]; }
i=0
until answers; do
  [ "$i" -lt 240 ] || { echo "smoke: the server did not answer within 120 seconds" >&2; exit 1; }
  sleep 0.5
  i=$((i + 1))
done
read -r HOLDER_PID SERVER < <(tr -d '\r' < "$SCRATCH/pids")
WINPID=$SERVER
sleep 5
answers || { echo "smoke: the server did not go on while its app was there" >&2; exit 1; }
step "it answers; force quitting the program that started it"
if [ -n "$WINDOWS" ]; then taskkill //PID "$HOLDER_PID" //F > /dev/null; else kill -KILL "$HOLDER_PID"; fi
wait "$HOLDER" 2>/dev/null || true
# With what it started: its own process group, or on Windows the one process.
runs() {
  if [ -n "$WINDOWS" ]; then within 30 tasklist //FI "PID eq $WINPID" //NH //FO CSV | grep -q -e "\"$WINPID\""; else kill -0 -- "-$SERVER" 2>/dev/null; fi
}
i=0
while runs; do
  [ "$i" -lt 40 ] || { echo "smoke: the server was still running 20 seconds after its app was killed" >&2; exit 1; }
  sleep 0.5
  i=$((i + 1))
done
if answers; then echo "smoke: something still answers on port $PORT" >&2; exit 1; fi
SERVER=
step "the server stopped with it"

# And once with its input closed before it is up, as when the app is killed while
# it opens: the server still starts, and then has to stop, with its scheduled jobs.
step "starting the server with its app gone already"
listened() { grep -c "Listening on" "$LOG" || true; }
before=$(listened)
if [ -z "$WINDOWS" ]; then set -m; fi
CAIRN_STOP_WITH_APP=1 PATH="$RUN_PATH" "$RUBY" "$@" < /dev/null >> "$LOG" 2>&1 &
SERVER=$!
set +m
early() { if [ -n "$WINDOWS" ]; then kill -0 "$SERVER" 2>/dev/null; else kill -0 -- "-$SERVER" 2>/dev/null; fi; }
i=0
while early; do
  WINPID=$(tr -d '\r\n' < "$TMP_DIR/server.pid" 2>/dev/null || true)
  [ "$i" -lt 240 ] || { echo "smoke: the server was still running 120 seconds after it was started with its app gone" >&2; exit 1; }
  if log_overflow; then exit 1; fi
  sleep 0.5
  i=$((i + 1))
done
wait "$SERVER" 2>/dev/null || true
SERVER=
[ "$(listened)" -gt "$before" ] || { echo "smoke: the server stopped before it was up, which proves nothing" >&2; exit 1; }
step "the server stopped by itself"

# In the installed app these folders are inside it, and on macOS its signature
# covers them. The smoke has only used the server as the app does until here.
made=$(cd "$APP_DIR" && { find tmp log storage -mindepth 1 2>/dev/null || true; } | sort | comm -13 "$BEFORE" -)
[ -z "$made" ] || { echo "smoke: the server wrote in the app's own folder: $made" >&2; exit 1; }
step "nothing written in the app's own folder"

# A supervisor that stopped with it removes its processes' registrations. On
# Windows the process was ended, not asked, so they stay until they expire.
if [ -n "$WINDOWS" ]; then step "PASS"; finished=yes; exit 0; fi
cat > "$SCRATCH/after.rb" <<'RUBY'
left = SolidQueue::Process.uncached { SolidQueue::Process.pluck(:kind) }
abort "smoke: Solid Queue processes still registered after the stop: #{left.join(", ")}" if left.any?
puts "smoke: no Solid Queue processes left registered"
RUBY
run_script "$SCRATCH/after.rb"
step "PASS"
finished=yes
