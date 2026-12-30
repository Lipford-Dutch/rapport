#!/usr/bin/env bash
# Opens the finished desktop app as a person would, and waits until its window
# has been given a working page by its own server, with its styles and scripts.
# Then quits it: nothing of the app may keep running.
#
#   desktop-start.sh <the app's data folder> <program>
#
# Needs only bash, grep and coreutils, so that it can run on a minimal system.
set -euo pipefail
log="$1/logs/desktop.log"
shift

# The answer to GET <path>, headers first.
get() {
  (
    exec 3<> "/dev/tcp/127.0.0.1/$port"
    printf 'GET %s HTTP/1.0\r\nHost: 127.0.0.1:%s\r\n\r\n' "$1" "$port" >&3
    cat <&3
  ) 2> /dev/null | tr -d '\0\r' || true
}

status() { get "$1" | head -n 1 | cut -d ' ' -f 2; }

# Every running program of the app: its window, its server and what they started.
# All its folders have "Rapport" in them, except /usr/bin and an unpacked AppImage.
running() {
  case "$(uname -s)" in
    Linux) for program in /proc/[0-9]*/exe; do readlink "$program"; done ;;
    Darwin) lsof -nP -d txt -Fn | sort -u ;; # In ps, Puma has a title instead of its path.
    *) ps -W ;; # Git's bash on Windows.
  esac 2> /dev/null | grep -a -E 'Rappor|rapport-desktop|squashfs-root' || true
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
# Rails logs "Started" before it knows whether the page works, and nothing for /up.
until [ -n "$port" ] && grep -a -q 'Completed 200 ' "$log" && [ "$(status /up)" = 200 ]; do
  kill -0 "$app" 2> /dev/null || fail "the app closed"
  if grep -a -q 'Completed [45]' "$log" 2> /dev/null; then fail "the page in the window is an error"; fi
  [ "$SECONDS" -lt 180 ] || fail "no working page in the window after $SECONDS s"
  sleep 1
  port="$(grep -a -o 'Listening on http://127\.0\.0\.1:[0-9]*' "$log" 2> /dev/null | tail -n 1 | grep -o '[0-9]*$' || true)"
done
echo "PASS the window has loaded a page that works, after $SECONDS s"

# The same page again: files such as styles are not in the log.
path=/
for _ in 1 2 3 4 5; do
  page="$(get "$path")"
  to="$(grep -i -m 1 '^location: ' <<< "$page" | cut -d ' ' -f 2 || true)"
  [ -n "$to" ] || break
  path="/${to#*://*/}"
done
[[ "$page" == HTTP/*" 200 "* ]] || fail "$path answers ${page%%$'\n'*}"
files="$(grep -o '"/assets/[^"]*"' <<< "$page" | tr -d '"' | sort -u || true)"
[[ "$files" == *.css* && "$files" == *.js* ]] || fail "$path names no style or no script"
for file in $files; do
  answer="$(status "$file")"
  [ "$answer" = 200 ] || fail "$file answers ${answer:-nothing}"
done
echo "PASS $path and the $(wc -l <<< "$files" | tr -d ' ') files it names are there"

[[ "$(running)" == *ruby* ]] || fail "the app's server is not in the list of programs, so nothing left behind would be either"
kill "$app"
limit=$((SECONDS + ${QUIT_SECONDS:-40}))
until ! kill -0 "$app" 2> /dev/null && [ -z "$(status /up)" ] && [ -z "$(running)" ]; do
  [ "$SECONDS" -lt "$limit" ] || fail "still running after the app was quit: $(running)"
  sleep 1
done
echo "PASS nothing of the app is running any more"
