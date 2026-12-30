#!/usr/bin/env bash
# Opens the finished desktop app as a person would, and waits until its window
# has loaded a page from its own server. Then quits it: the server must stop.
#
#   desktop-start.sh <the app's data folder> <program>
#
# Needs only bash and grep, so that it can run on a minimal system.
set -euo pipefail
log="$1/logs/desktop.log"
shift

answers() {
  (
    exec 3<> "/dev/tcp/127.0.0.1/$1"
    printf 'GET /up HTTP/1.0\r\nHost: 127.0.0.1\r\n\r\n' >&3
    read -r status <&3
    [[ "$status" == *" 200 "* ]]
  ) 2> /dev/null
}

fail() {
  echo "FAIL $1"
  cat "$log" 2> /dev/null || echo "There is no $log"
  kill "$app" 2> /dev/null || true
  exit 1
}

[ ! -e "$log" ] || { echo "Rapport was already used here: $log"; exit 1; }
"$@" &
app=$!
port=""
until [ -n "$port" ] && answers "$port" && grep -q 'Started GET "/[^u]' "$log"; do # Not /up.
  kill -0 "$app" 2> /dev/null || fail "the app closed"
  [ "$SECONDS" -lt 180 ] || fail "no page in the window after $SECONDS s"
  sleep 1
  port="$(grep -o 'Listening on http://127\.0\.0\.1:[0-9]*' "$log" 2> /dev/null | tail -n 1 | grep -o '[0-9]*$' || true)"
done
echo "PASS the server answers and the window has loaded a page, after $SECONDS s"

kill "$app"
limit=$((SECONDS + 40))
until ! answers "$port" && ! kill -0 "$app" 2> /dev/null; do
  [ "$SECONDS" -lt "$limit" ] || fail "the app or its server still runs after it was quit"
  sleep 1
done
echo "PASS the app and its server have stopped"
