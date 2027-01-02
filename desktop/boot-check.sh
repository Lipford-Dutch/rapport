#!/usr/bin/env bash
# Starts the local workspace from an installed copy of the desktop app and runs
# a background job in it. The release workflow runs it on every installer.
# Usage: boot-check.sh <folder that holds resources/>
set -euo pipefail
set -- "$1/resources"
if [ "$(uname -s)" = Darwin ]; then
  set -- "$@" --macos-sandbox
fi
python3 "$(dirname "$0")/../scripts/desktop-smoke.py" "$@"
echo "boot-check.sh: passed"
