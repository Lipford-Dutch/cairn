#!/usr/bin/env bash
# The acceptance for this repo. Worker, reviewer and CI run this exact script.
# Bash 3.2 compatible (macOS). Passes once M0 generates the Rails app; live checks
# are added by the milestone that makes them true.
set -eu

cd "$(dirname "$0")/.."
scratch="$(mktemp -d)"
trap 'rm -r "$scratch"' EXIT

# Isolate everything that could touch real user data.
export RAILS_ENV=test PMB_DATA="$scratch/data"
mkdir -p "$PMB_DATA"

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
bin/rails db:test:prepare
bin/rails test
bin/rails test:system
bin/pmb version

echo "== live checks"
# M1: an unauthenticated request to a project is redirected to sign-in.
# M8: create and move a card through the API with an agent token; a missing
#     token or a project the agent is not on is refused.
# M9: a work request goes from queued to finished through the connector API.

echo "accept: ok"
