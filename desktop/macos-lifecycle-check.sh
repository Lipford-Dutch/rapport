#!/usr/bin/env bash
# The kit calls this outside the sandbox after boot-check.sh passes, on the
# same mounted app. The smoke test makes a fresh workspace on each invocation.
set -euo pipefail
python3 "$(dirname "$0")/../scripts/desktop-smoke.py" "$1/resources"
echo "macos-lifecycle-check.sh: passed"
