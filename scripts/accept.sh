#!/usr/bin/env bash
# The acceptance for this repo. Worker, reviewer and CI run this exact script.
# Bash 3.2 compatible (macOS). Passes once M0 generates the Rails app; goldens and
# live checks are added by the milestone that makes them true.
set -eu

cd "$(dirname "$0")/.."
scratch="$(mktemp -d)"
trap 'rm -r "$scratch"' EXIT

# Isolate everything that could touch real user data.
export RAILS_ENV=test RAPPORT_DATA="$scratch/data"
mkdir -p "$RAPPORT_DATA"

echo "== gate"
bin/rubocop
bin/brakeman --quiet --no-pager
bin/rails db:test:prepare
bin/rails test
bin/rails test:system

echo "== core stays trade-free"
# M4 onward: fail if a trade word from packs/ appears under app/ or lib/.

echo "== goldens"
# M1 onward: one line per read command, diffed against test/golden/<name>.json.
bin/rapport version

echo "== live checks"
# M1: unauthenticated request refused. M4: invalid pack exits 4, pack round-trips.
# M5: importing the same CSV twice makes no duplicates.

echo "accept: ok"
