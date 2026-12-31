#!/usr/bin/env bash
# Exercise the production image without publishing a port or mounting any existing data.
set -euo pipefail
cd "$(dirname "$0")/.."
scratch="$(mktemp -d)"
image=""
finished=""

cleanup() {
  local status=$?
  for file in "$scratch/server" "$scratch/restore"; do
    if [ -s "$file" ]; then
      docker rm -fv "$(cat "$file")" >/dev/null || status=1
    fi
  done
  if [ -n "$image" ]; then
    docker image rm "$image" >/dev/null || status=1
  fi
  rm -rf "$scratch"
  # Bash 3.2 can report success after an unset variable stopped the script.
  [ -n "$finished" ] || [ "$status" -ne 0 ] || status=1
  exit "$status"
}
trap cleanup EXIT

tag="rapport-check:$(openssl rand -hex 12)"
docker build -t "$tag" .
image="$tag"
SECRET_KEY_BASE="$(openssl rand -hex 64)"
export SECRET_KEY_BASE
docker run -d --network none --cidfile "$scratch/server" -e SECRET_KEY_BASE "$image"
server="$(cat "$scratch/server")"

# Allow time for the entrypoint to prepare a fresh database and start Rails.
deadline=$((SECONDS + 60))
code=000
while true; do
  remaining=$((deadline - SECONDS))
  if [ "$remaining" -le 0 ]; then
    echo "Timed out waiting for /up (last status $code)" >&2
    docker logs --tail 30 "$server" >&2
    exit 1
  fi
  # Thruster can listen before Rails is ready to answer it.
  if code="$(docker exec "$server" curl -s --max-time "$((remaining < 5 ? remaining : 5))" -o /dev/null -w '%{http_code}' http://localhost/up)"; then
    [ "$code" = 502 ] || break
  else
    case $? in
      7|28) ;; # Connection refused or request timed out during startup.
      *) echo "Could not query /up" >&2; exit 1 ;;
    esac
  fi
  if [ "$SECONDS" -lt "$deadline" ]; then sleep 1; fi
done
echo "GET /up returned $code"
[ "$code" = 200 ] || exit 1

openssl rand -hex 20 | docker exec -i "$server" bin/rapport user add --name Owner --email owner@example.test --role owner
docker exec "$server" bin/rapport backup /tmp/check.tar.gz
docker cp "$server:/tmp/check.tar.gz" "$scratch/backup"
[ -s "$scratch/backup" ] || { echo "Empty backup" >&2; exit 1; }

# The second container starts with an empty /data and never runs the server.
docker run -i --network none --cidfile "$scratch/restore" -e SECRET_KEY_BASE "$image" \
  sh -ec 'bin/rapport restore -; bin/rapport user list' < "$scratch/backup" > "$scratch/restored"
grep -Fq $'\towner@example.test\tOwner\towner\tactive' "$scratch/restored" || {
  echo "The restored workspace has no active test owner" >&2
  exit 1
}
echo "Restored the owner in a fresh container"
finished=yes
