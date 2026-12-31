#!/usr/bin/env bash
# Ask the installed server, using only its own gems and Ruby.
set -euo pipefail
cd "$1/resources"
export PATH="$PWD/ruby/bin:$PATH"
export RAILS_ENV=production DISABLE_BOOTSNAP=1
cd app
version="$("../ruby/bin/ruby" bin/rapport version | tr -d '\r')"
pattern='^rapport ([0-9]+\.[0-9]+\.[0-9]+) \(commit ([a-f0-9]{7})\)$'
[[ "$version" =~ $pattern ]] || { echo "Unexpected Rapport version: $version" >&2; exit 1; }
echo "${BASH_REMATCH[1]} ${BASH_REMATCH[2]}"
