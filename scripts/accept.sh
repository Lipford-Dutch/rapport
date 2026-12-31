#!/usr/bin/env bash
# The acceptance for this repo. Worker, reviewer and CI run this exact script.
# Bash 3.2 compatible (macOS).
set -eu

# Trade-specific terms that must never appear under app/ or lib/.
# M6 added the auto-dealer pack's own terms (demo drive, BDC, odometer, showroom).
TRADE_WORDS="vehicle|dealer|dealership|trade-in|VIN|test drive|demo drive|BDC|odometer|showroom"

# Packs checked for validate + empty-DB install -> export round-trip.
ROUNDTRIP_PACKS="packs/general packs/auto-dealer"

cd "$(dirname "$0")/.."
scratch="$(mktemp -d)"
server_pid=""
server_pidfile=""

stop_server() {
  file_pid=""
  if [ -n "$server_pidfile" ] && [ -f "$server_pidfile" ]; then
    file_pid="$(cat "$server_pidfile" 2>/dev/null || true)"
  fi
  pids=""
  if [ -n "$file_pid" ]; then
    pids="$file_pid"
  fi
  if [ -n "$server_pid" ] && [ "$server_pid" != "$file_pid" ]; then
    pids="$pids $server_pid"
  fi
  for p in $pids; do
    kill "$p" 2>/dev/null || true
  done
  if [ -n "$server_pid" ]; then
    wait "$server_pid" 2>/dev/null || true
  fi
  for p in $pids; do
    w=0
    while [ "$w" -lt 20 ] && kill -0 "$p" 2>/dev/null; do
      sleep 0.2
      w=$((w + 1))
    done
    if kill -0 "$p" 2>/dev/null; then
      kill -9 "$p" 2>/dev/null || true
    fi
  done
  server_pid=""
  server_pidfile=""
}

# The bash of macOS ends with 0 when a variable is not set and there is a trap,
# so only a script that got to its last line has passed.
finished=""
cleanup() {
  local status=$?
  stop_server
  rm -rf "$scratch"
  [ -n "$finished" ] || [ "$status" -ne 0 ] || status=1
  exit "$status"
}
trap cleanup EXIT

# Isolate everything that could touch real user data.
export RAILS_ENV=test RAPPORT_DATA="$scratch/data"
# Goldens and dates must not depend on the zone of the machine running this.
export RAPPORT_TIME_ZONE=UTC
mkdir -p "$RAPPORT_DATA"

check_golden() {
  name="$1"; shift
  "$@" > "$scratch/$name.json"
  diff -u "test/golden/$name.json" "$scratch/$name.json"
}

# Waits for /up: wait_for_up LOG ATTEMPTS, half a second apart. Sets port, which
# the server chose itself and says in its log: one picked here could be another
# program's by the time the server takes it.
# Prints the log and fails if it never answers.
wait_for_up() {
  i=0
  while [ "$i" -lt "$2" ]; do
    port="$(sed -n 's|.*Listening on http://127\.0\.0\.1:\([0-9]*\).*|\1|p' "$1" 2> /dev/null || true)"
    if [ -n "$port" ] && curl -sf "http://127.0.0.1:$port/up" > /dev/null 2>&1; then
      return 0
    fi
    sleep 0.5
    i=$((i + 1))
  done
  echo "the server failed to start:" >&2
  cat "$1" >&2
  exit 1
}

echo "== gate"
bin/rubocop
bin/brakeman --quiet --no-pager
bin/rails db:test:prepare
# Only Linux CI supplies the flag, after every browser job has passed.
(
  if [ -n "${TMPDIR:-}" ] && [ "${#TMPDIR}" -gt 60 ] && [ -d /tmp ]; then
    export TMPDIR=/tmp
  fi
  bin/rails test
  if [ "${1:-}" != --browsers-passed ]; then
    bin/rails test:system
  fi
)

echo "== db/schema.rb matches a fresh db:migrate"
# Migrate an empty scratch database from nothing and dump it beside, never over, db/schema.rb.
RAILS_ENV=development RAPPORT_DATA="$scratch/schema-data" SCHEMA="$scratch/schema.rb" \
  bin/rails db:create db:migrate > "$scratch/schema-migrate.log" 2>&1 || { cat "$scratch/schema-migrate.log" >&2; exit 1; }
if ! diff -u db/schema.rb "$scratch/schema.rb"; then
  echo "db/schema.rb differs from a fresh db:migrate; regenerate it (bin/rails db:drop db:create db:migrate)" >&2
  exit 1
fi

echo "== core stays trade-free"
if grep -rnwiE "$TRADE_WORDS" app lib; then
  echo "trade word found under app/ or lib/" >&2
  exit 1
fi

echo "== goldens"
bin/rails db:fixtures:load
bin/rapport version
check_golden contacts_list bin/rapport contacts list --json
check_golden companies_list bin/rapport companies list --json
check_golden deals_list bin/rapport deals list --json
check_golden tasks_list bin/rapport tasks list --json
check_golden activities_list bin/rapport activities list --json
check_golden contacts_show bin/rapport contacts show 201 --json
check_golden companies_show bin/rapport companies show 101 --json
check_golden deals_show bin/rapport deals show 301 --json
check_golden tasks_show bin/rapport tasks show 401 --json
check_golden activities_show bin/rapport activities show 502 --json
bin/rapport search --rebuild
check_golden search_renewal bin/rapport search renewal --json
check_golden search_cedar bin/rapport search cedar --json

echo "== live checks"
# Invalid pack must exit 4 and name the file and key.
set +e
invalid_out="$(bin/rapport pack validate test/fixtures/packs/invalid_field_type 2>&1)"
invalid_code="$?"
set -e
if [ "$invalid_code" -ne 4 ]; then
  echo "expected exit 4 for invalid_field_type, got $invalid_code" >&2
  echo "$invalid_out" >&2
  exit 1
fi
if ! printf '%s\n' "$invalid_out" | grep -q "fields.yml: contact\[0\]\.type:"; then
  echo "expected invalid pack output to name file and key, got:" >&2
  echo "$invalid_out" >&2
  exit 1
fi

# Install each shipped pack into an empty scratch database, export, and diff the YAML files.
for pack_dir in $ROUNDTRIP_PACKS; do
  pack_slug="$(basename "$pack_dir")"
  bin/rapport pack validate "$pack_dir"
  rt_data="$scratch/rt_data_$pack_slug"
  rt_export="$scratch/rt_export_$pack_slug"
  rt_src="$scratch/rt_src_$pack_slug"
  rt_dst="$scratch/rt_dst_$pack_slug"
  mkdir -p "$rt_data" "$rt_src" "$rt_dst"

  RAPPORT_DATA="$rt_data" bin/rails db:test:prepare
  RAPPORT_DATA="$rt_data" bin/rapport pack install "$pack_dir"
  RAPPORT_DATA="$rt_data" bin/rapport pack export "$rt_export"

  for yml in pack.yml pipelines.yml fields.yml views.yml schedules.yml; do
    if [ -f "$pack_dir/$yml" ]; then
      cp "$pack_dir/$yml" "$rt_src/$yml"
    fi
    if [ -f "$rt_export/$yml" ]; then
      cp "$rt_export/$yml" "$rt_dst/$yml"
    fi
  done
  diff -r "$rt_src" "$rt_dst"
done

# The auto-dealer pack over the general pack: its own pipeline, made the main
# one, with a sample that fills all ten stages and has won and lost deals, and
# a second load adds nothing.
ad_data="$scratch/ad_sample"
mkdir -p "$ad_data"
RAPPORT_DATA="$ad_data" bin/rails db:test:prepare
printf 'accept-password-1\n' | RAPPORT_DATA="$ad_data" bin/rapport user add --name Owner --email owner@example.com --role owner
RAPPORT_DATA="$ad_data" bin/rapport pack install packs/general
RAPPORT_DATA="$ad_data" bin/rapport pack install packs/auto-dealer --sample --primary
RAPPORT_DATA="$ad_data" bin/rapport pack install packs/auto-dealer --sample --primary
RAPPORT_DATA="$ad_data" bin/rapport deals list --pipeline road_to_the_sale --limit 200 --json > "$scratch/ad_deals.json"
ad_summary="$(ruby -rjson -e '
  deals = JSON.parse(File.read(ARGV[0]))
  stages = deals.select { |d| d["status"] == "open" }.map { |d| d["stage_key"] }.uniq.size
  puts [ deals.size, stages, deals.count { |d| d["status"] == "won" } > 0, deals.count { |d| d["status"] == "lost" } > 0 ].join(" ")
' "$scratch/ad_deals.json")"
if [ "$ad_summary" != "60 10 true true" ]; then
  echo "expected 60 auto-dealer deals in 10 open stages with won and lost ones, got: $ad_summary" >&2
  exit 1
fi

server_pidfile="$scratch/server.pid"
bin/rails server -b 127.0.0.1 -p 0 -P "$server_pidfile" > "$scratch/server.log" 2>&1 &
server_pid="$!"

wait_for_up "$scratch/server.log" 60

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

# Importing the same CSV twice creates no duplicates.
contact_count() {
  bin/rapport contacts list --json | ruby -rjson -e 'puts JSON.parse($stdin.read).size'
}
bin/rapport import contacts test/fixtures/files/contacts.csv
first="$(contact_count)"
bin/rapport import contacts test/fixtures/files/contacts.csv
second="$(contact_count)"
if [ "$first" != "$second" ]; then
  echo "importing contacts.csv twice changed the contact count: $first then $second" >&2
  exit 1
fi
echo "import twice: $first contacts both times"

echo "== backup and restore"
stop_server
first_name() {
  bin/rapport contacts show "$1" --json | ruby -rjson -e 'puts JSON.parse($stdin.read).fetch("first_name")'
}
contact_id="$(bin/rapport contacts list --json | ruby -rjson -e 'puts JSON.parse($stdin.read).first.fetch("id")')"
earlier="$(first_name "$contact_id")"
bin/rapport backup "$scratch/backup.tar.gz"
bin/rapport contacts update "$contact_id" --as owner@example.com --set first_name=Overwritten > /dev/null
set +e
bin/rapport restore "$scratch/backup.tar.gz" 2> "$scratch/restore.err"
refused_code="$?"
set -e
if [ "$refused_code" -ne 1 ] || [ "$(first_name "$contact_id")" != "Overwritten" ]; then
  echo "expected restore without --force to exit 1 and change nothing, got $refused_code" >&2
  cat "$scratch/restore.err" >&2
  exit 1
fi
bin/rapport restore "$scratch/backup.tar.gz" --force
if [ "$(first_name "$contact_id")" != "$earlier" ]; then
  echo "expected first name $earlier after restore, got $(first_name "$contact_id")" >&2
  exit 1
fi
if ! bin/rapport search "$earlier" --json | grep -q "\"record_id\": $contact_id"; then
  echo "search does not find $earlier after restore" >&2
  exit 1
fi
echo "restore: contact $contact_id is $earlier again and search finds it"

echo "== production settings"
prod_data="$scratch/prod_data"
set +e
secret_out="$(RAILS_ENV=production RAPPORT_DATA="$prod_data" SECRET_KEY_BASE="" bin/rails runner 'puts 1' 2>&1)"
secret_code="$?"
set -e
if [ "$secret_code" -eq 0 ] || ! printf '%s\n' "$secret_out" | grep -q "SECRET_KEY_BASE is not set. Make one with"; then
  echo "expected production to refuse to boot without SECRET_KEY_BASE, got exit $secret_code:" >&2
  echo "$secret_out" >&2
  exit 1
fi

prod_run() {
  RAILS_ENV=production RAPPORT_DATA="$prod_data" RAPPORT_HOSTS=crm.example.test \
    SECRET_KEY_BASE="$(printf 'accept%.0s' 1 2 3 4 5 6 7 8)" "$@"
}
prod_run bin/rails db:prepare > /dev/null
printf 'accept-owner-1\n' | prod_run bin/rapport user add --name Owner --email owner@example.test --role owner > /dev/null
server_pidfile="$scratch/prod.pid"
RAILS_ENV=production RAPPORT_DATA="$prod_data" RAPPORT_HOSTS=crm.example.test \
  SECRET_KEY_BASE="$(printf 'accept%.0s' 1 2 3 4 5 6 7 8)" \
  bin/rails server -b 127.0.0.1 -p 0 -P "$server_pidfile" > "$scratch/prod.log" 2>&1 &
server_pid="$!"
wait_for_up "$scratch/prod.log" 120
prod_url="http://127.0.0.1:$port"

host_status="$(curl -s -o /dev/null -w '%{http_code}' -H 'Host: evil.example.test' "$prod_url/session/new")"
if [ "$host_status" != "403" ]; then
  echo "expected 403 for a Host not in RAPPORT_HOSTS, got $host_status" >&2
  exit 1
fi

curl -s -D "$scratch/prod.headers" -H 'Host: crm.example.test' "$prod_url/session/new" > "$scratch/prod.html"
if ! grep -qi '^strict-transport-security: max-age=' "$scratch/prod.headers" ||
   ! grep -i '^set-cookie: _rapport_session' "$scratch/prod.headers" | grep -i 'secure' | grep -i 'httponly' | grep -qi 'samesite=lax'; then
  echo "expected HSTS and a secure, HttpOnly, SameSite=Lax session cookie, got:" >&2
  cat "$scratch/prod.headers" >&2
  exit 1
fi

# The cookie is Secure, so curl would not send it back over plain HTTP; pass it by hand.
session_cookie="$(grep -i '^set-cookie: _rapport_session=' "$scratch/prod.headers" | sed 's/^[^:]*: //; s/;.*//' | tr -d '\r')"
token="$(sed -n 's/.*name="authenticity_token" value="\([^"]*\)".*/\1/p' "$scratch/prod.html" | head -n 1)"
codes=""
n=0
while [ "$n" -lt 11 ]; do
  code="$(curl -s -o /dev/null -w '%{http_code}' -H "Cookie: $session_cookie" -H 'Host: crm.example.test' \
    --data-urlencode "authenticity_token=$token" -d email_address=nobody@example.test -d password=wrong-password \
    "$prod_url/session")"
  codes="$codes $code"
  n=$((n + 1))
done
if [ "$codes" != " 302 302 302 302 302 302 302 302 302 302 429" ]; then
  echo "expected ten 302s then 429 from sign-in on Solid Cache, got:$codes" >&2
  tail -n 40 "$scratch/prod.log" >&2
  exit 1
fi
stop_server
echo "production: SECRET_KEY_BASE required, Host allow-list, HSTS and cookie flags, sign-in limit 429"

ruby -ropen3 -rjson -e '
  stdin, stdout, stderr, wait_thr = Open3.popen3("bin/rapport", "mcp", "--read-only")
  begin
    stdin.sync = true
    read_line = lambda do |label|
      abort "mcp #{label} timed out" unless IO.select([ stdout ], nil, nil, 15)
      line = stdout.gets
      abort "mcp #{label} failed: #{stderr.read}" unless line
      line
    end
    stdin.puts(JSON.generate({ jsonrpc: "2.0", id: 1, method: "initialize", params: { protocolVersion: "2025-03-26", capabilities: {}, clientInfo: { name: "accept", version: "1" } } }))
    stdin.flush
    read_line.call("initialize")
    stdin.puts(JSON.generate({ jsonrpc: "2.0", method: "notifications/initialized", params: {} }))
    stdin.puts(JSON.generate({ jsonrpc: "2.0", id: 2, method: "tools/list", params: {} }))
    stdin.flush
    list_line = read_line.call("tools/list")
    names = JSON.parse(list_line).dig("result", "tools").map { |t| t["name"] }
    abort "expected list_records in read-only MCP tools, got: #{names.inspect}" unless names.include?("list_records")
    abort "unexpected create_record in read-only MCP tools, got: #{names.inspect}" if names.include?("create_record")
  ensure
    stdin.close unless stdin.closed?
    unless wait_thr.join(2)
      Process.kill("TERM", wait_thr.pid) rescue nil
      wait_thr.join(2)
    end
    stdout.close unless stdout.closed?
    stderr.close unless stderr.closed?
  end
'

echo "accept: ok"
finished=yes
