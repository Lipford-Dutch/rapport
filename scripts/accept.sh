#!/usr/bin/env bash
# The acceptance for this repo. Worker, reviewer and CI run this exact script.
# Bash 3.2 compatible (macOS). Passes once M0 lands; goldens and live checks are
# added by the milestone that makes them true.
set -eu

cd "$(dirname "$0")/.."
scratch="$(mktemp -d)"
trap 'rm -r "$scratch"' EXIT
bin="$scratch/rapport"

echo "== gate"
go test -race ./...
test -z "$(gofmt -l .)"
go vet ./...
staticcheck ./...

echo "== build"
go build -trimpath -o "$bin" ./cmd/rapport
"$bin" version

echo "== fixture"
# Isolate everything that could touch real user data.
export HOME="$scratch/home" XDG_CACHE_HOME="$scratch/cache" XDG_CONFIG_HOME="$scratch/config"
export RAPPORT_DATA="$scratch/data"
mkdir -p "$HOME" "$XDG_CACHE_HOME" "$XDG_CONFIG_HOME"

echo "== goldens"
# M1 onward: one line per read command, diffed against testdata/golden/<name>.json.

echo "== live checks"
# M4 onward: invalid pack exits 4, pack round-trips. M5: repeat import makes no duplicates.
# M1 onward: unauthenticated request refused. No trade words under internal/.

echo "accept: ok"
