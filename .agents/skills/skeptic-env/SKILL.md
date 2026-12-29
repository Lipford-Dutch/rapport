---
name: skeptic-env
description: "How a skeptical reviewer builds, runs, seeds and attacks rapport. Read by the skeptic-review skill; not a workflow on its own."
---

# skeptic-env — rapport

A self-hosted web CRM: a trade-free core (contacts, companies, deals,
activities, tasks) plus industry packs of plain files. One Rails app serves
the web UI, `bin/rapport` and a stdio MCP server over the same code. "Done"
for v1 is every row marked v1 in `docs/PLAN.md` §3 passing `scripts/accept.sh`
on Linux and macOS. The GitHub repo is `Lipford-Dutch/rapport`.

## Stack and commands

Ruby 3.4.13 (`.ruby-version`), Rails 8.1 on SQLite (database, queue, cache,
cable), Hotwire through import maps (no Node), Minitest, system tests in
headless Chromium.

```bash
bundle install                    # first, in a fresh worktree
bash scripts/accept.sh            # the acceptance: RuboCop, Brakeman, all tests, goldens, live checks; isolates itself in mktemp
bin/rubocop && bin/brakeman --quiet --no-pager      # lint, as CI runs it
RAPPORT_DATA="$SCRATCH/t" bin/rails db:test:prepare test          # unit, controller, CLI, helper tests
RAPPORT_DATA="$SCRATCH/t" bin/rails test:system                   # browser tests
export RAPPORT_DATA="$SCRATCH/data" RAPPORT_TIME_ZONE=UTC         # a scratch install, development env
bin/rails db:prepare
printf 'review-password-1\n' | bin/rapport user add --name Owner --email owner@example.com --role owner
bin/rapport pack install packs/general
bin/rapport pack install packs/auto-dealer --sample --primary     # 11 companies, 64 contacts, 60 deals
bin/rails server -b 127.0.0.1 -p <free port> -P "$SCRATCH/server.pid"
bin/rapport mcp --as owner@example.com [--read-only]              # stdio MCP server
docker build -t rapport-qa . && docker compose config             # the image and the compose file
```

Scratch data: `RAPPORT_DATA` (databases and uploads; default `storage/`).
Always a directory under `mktemp -d`. Never the default `storage/`, never
port 3000, never a container or server you did not start. Production mode
needs `RAILS_ENV=production SECRET_KEY_BASE=<any 64 chars>
RAPPORT_HOSTS=<host>`; `scripts/accept.sh` shows a working invocation. Docker
runs get their own project name (`docker compose -p rapport-qa`), a scratch
`.env` and a free `RAPPORT_PORT`; no `TUNNEL_TOKEN`, no tunnel.

## Platforms

| Platform | Ships | Review on | Notes |
|---|---|---|---|
| Linux | yes | Omarchy | Docker is usable here |
| macOS | yes | Mac Studio | CI runs `accept.sh` on macOS only when started by hand |
| Windows | desktop app only | not reviewed | `release-desktop.yml` builds the installer |

## What to attack

- **Sign-in and roles**: `/setup` once a user exists and from two requests at
  once on an empty install; every route without a session; every owner-only
  route (`/users`, `/custom_fields`, `/packs`, `/pipelines`) as a member; a
  deactivated member's live session; CSRF on every write; the sign-in limit
  and what resets it; password reset; the last owner.
- **Records and the service layer**: the same rule through web, CLI and MCP
  (`Rapport::Records`): a value a form refuses that `--set`, `--json-input`
  or `create_record` accepts; unknown attributes and custom-field keys; wrong
  types, huge, empty, unicode, HTML in every text field; archived records in
  lists, search and exports; negative and huge ids; `?page=`, `?sort=`,
  `?dir=`, `?cols[]=`, `?tag=` with values not on the list.
- **Deals**: move, win, lose, reopen in every order and twice; a stage key
  from another pipeline; two moves at once from the board; archive a pipeline
  with open deals, then restore; the main pipeline archived; deals in an
  archived pipeline.
- **Custom fields, views, packs**: a retired field in a view, an import map
  and a pack export; a select option removed while records hold it; `@me`
  and `@today` at the day boundary and with no acting member; a pack with
  bad YAML, YAML aliases or tags, a path that leaves the pack folder, a key
  another pack owns, a second install, an install over edited views; export
  then install into an empty install.
- **Import and export**: CSV with a BOM, CRLF, quotes, an empty header,
  duplicate headers, a huge file, a non-UTF-8 file; formula cells (`=`, `+`,
  `-`, `@`) on export; the import wizard with two tabs, a stale upload,
  cancel midway; the same file twice; `external_id` clashes.
- **Search**: FTS5 syntax in the query (`"`, `*`, `NEAR`, `:`, unbalanced
  quotes); the index after archive, restore and `--rebuild`.
- **CLI and MCP**: exit codes against `docs/PLAN.md` §6; a failure that is a
  backtrace instead of a sentence; `--as` an unknown or deactivated member;
  `--read-only` against every write tool; malformed JSON-RPC, a huge
  argument, an unknown tool, stdin closed mid-call; output size with no cap.
- **Backup and restore**: an archive with a path that leaves the staging
  folder, a symlink member, an altered checksum, a truncated file, an
  archive from a newer schema; restore while the server runs; `-` on stdin;
  a read-only data directory; backup onto its own source; the safety copy.
- **Production and Docker**: boot without `SECRET_KEY_BASE`; Host
  allow-list; cookie flags and HSTS with and without `RAPPORT_ASSUME_SSL`;
  the image built and run as the artifact, data surviving a container
  replace, `bin/rapport` inside the container; every command in `README.md`,
  `docs/getting-started/` and `docs/DEPLOY.md` as typed, from a fresh shell.
- **Docs site**: `mkdocs build --strict`; a page that names a command, flag
  or route the app does not have.

## Traps

- Members archive contacts, companies and deals; an owner can erase one for
  good at `/<type>/:id/erase`. Tasks are completed and reopened, never
  archived. None of the four has a `DELETE` route; `DELETE /activities/:id`
  removes a timeline entry.
  Won and lost are a status, not stages.
- The auto-dealer pack is built from public research and says so; that is
  not a finding. A trade word under `app/` or `lib/` is.
- The search index is a rebuildable cache; `search --rebuild` refills it.
- `bin/dev` is `bin/rails server`; there is no Procfile and no Node.
- v0.1.0 is a tag and a GitHub pre-release with no published image; a
  missing registry image is not a finding.
- A running server holds an exclusive `flock` on `server.lock` inside its
  `RAPPORT_DATA` folder, so `restore` refuses only when a server is running
  against that same data folder; `accept.sh` and tests isolate their own
  `RAPPORT_DATA` and pass even while another dev server runs from the same
  checkout.
- Parallel unit tests (`bin/rails test`, DRb over a Unix socket) and system
  tests (`bin/rails test:system`, Chromium) can hit the Unix-socket path limit
  with a long `TMPDIR`; run them with `TMPDIR=/tmp` (`accept.sh` does this for
  both).
- `site/` and `.venv-docs/` are ignored build output.

## Earlier rounds

- Round 1 (2026-12-05): main at `5f8652e` (v0.1.0), Linux, issues #27 to #42,
  fixed in PR #43 (released as v0.1.1).
- Round 2 (2026-12-05): main at `8a9c9ab` (v0.1.1), macOS, issues #45 to #58,
  fixed in PR #59 (released as v0.1.2).
