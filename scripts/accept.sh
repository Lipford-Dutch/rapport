#!/usr/bin/env bash
# The acceptance for this repo. Worker, reviewer and CI run this exact script.
# Bash 3.2 compatible (macOS).
set -eu

cd "$(dirname "$0")/.."
scratch="$(mktemp -d)"
server_pid=""

cleanup() {
  if [ -n "$server_pid" ]; then
    kill "$server_pid" 2>/dev/null || true
    wait "$server_pid" 2>/dev/null || true
  fi
  rm -rf "$scratch"
}
trap cleanup EXIT

# Isolate everything that could touch real user data.
export RAILS_ENV=test RAPPORT_DATA="$scratch/data"
mkdir -p "$RAPPORT_DATA"

check_golden() {
  name="$1"; shift
  "$@" > "$scratch/$name.json"
  diff -u "test/golden/$name.json" "$scratch/$name.json"
}

echo "== gate"
bin/rubocop
bin/brakeman --quiet --no-pager
bin/rails db:test:prepare
bin/rails test
if [ -n "${TMPDIR:-}" ] && [ "${#TMPDIR}" -gt 60 ] && [ -d /tmp ]; then
  TMPDIR=/tmp bin/rails test:system
else
  bin/rails test:system
fi

echo "== core stays trade-free"
# M4 onward: fail if a trade word from packs/ appears under app/ or lib/.

echo "== goldens"
bin/rails db:fixtures:load
bin/rapport version
check_golden contacts_list bin/rapport contacts list --json
check_golden companies_list bin/rapport companies list --json
check_golden deals_list bin/rapport deals list --json
check_golden tasks_list bin/rapport tasks list --json

echo "== live checks"
port="$(ruby -rsocket -e 's = TCPServer.new("127.0.0.1", 0); puts s.addr[1]; s.close')"
bin/rails server -b 127.0.0.1 -p "$port" -P "$scratch/server.pid" > "$scratch/server.log" 2>&1 &
server_pid="$!"

ready=0
i=0
while [ "$i" -lt 60 ]; do
  if curl -sf "http://127.0.0.1:$port/up" > /dev/null 2>&1; then
    ready=1
    break
  fi
  sleep 0.5
  i=$((i + 1))
done

if [ "$ready" -ne 1 ]; then
  echo "server failed to start:" >&2
  cat "$scratch/server.log" >&2
  exit 1
fi

status="$(curl -s -o /dev/null -w '%{http_code}' -D "$scratch/headers" "http://127.0.0.1:$port/contacts")"
if [ "$status" != "302" ]; then
  echo "expected 302 redirect on unauthenticated /contacts, got $status" >&2
  cat "$scratch/headers" >&2
  exit 1
fi
if ! grep -qiE '^location: .*/session/new' "$scratch/headers"; then
  echo "expected redirect to /session/new, got:" >&2
  cat "$scratch/headers" >&2
  exit 1
fi

echo "accept: ok"
