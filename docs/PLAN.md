# rapport — Build Plan

Status: **draft**, no code yet (2026-11-28). Written from the idea brief in
`project-ideas/ideas/crm/`, a read of `contractorcrm`'s `AGENTS.md` and source
tree, and the research in `docs/RESEARCH.md`, which says what was checked and what
was not. Everything in it about dealerships comes from vendor and training-company
sources and is unreviewed by anyone in the trade. Keith decided the shape and the stack (§9).

## 1. Goal

A self-hosted web CRM for any small business. The core carries contacts, companies,
deals, activities and tasks and knows nothing about any trade; an **industry pack**
supplies what is specific to a line of work. A pack is a folder of plain files
(pipeline stages, custom fields, default views, message templates, sample data)
that anyone can write and share without touching code. The first pack is for auto
dealers.

It runs with one command on localhost to start, and in Docker behind a subdomain
(Keith's own route is a Cloudflare Tunnel) for a team. v1 is done when every row
marked **v1** in §3 works on Linux and macOS and `scripts/accept.sh` passes from a
clean clone.

## 2. Inspirations and what to skip

From `docs/RESEARCH.md`. Licences in that file are unchecked; read each project's
licence file before copying anything.

| Source | Copy | Skip |
|---|---|---|
| `contractorcrm` (Keith's) | Record types, typed custom fields, saved views, CSV import with stable external ids, FTS5 search | Desktop shell, contractor hand-off to jobs and quotes, single-user assumption |
| Fat Free CRM | A maintained Rails CRM (v0.28.0, April 2026): read how it lays out models, custom fields and plugins in Rails before M1 | It has no pack idea; do not fork it |
| Twenty | Installable apps that define objects, fields and views: the closest thing to a pack | Packs as code; NestJS, React, Postgres and Redis |
| EspoCRM | A free Real Estate extension shows an industry add-on people actually install | Extensions as PHP code |
| SuiteCRM, Krayin | Typed custom attributes on every record type | Module installers |
| HubSpot, Salesforce | The plain sales pipeline most people expect, for the general pack | Per-seat pricing, everything else |

No CRM found ships a car-dealership pack, and none defines a pack as plain files
with no code. That is the gap rapport is aimed at.

## 3. Feature matrix

**v1** = in scope now. **Later** = after v1. **Drop** = deliberately never.

| # | Feature | Decision | Milestone | Notes |
|---|---|---|---|---|
| 1 | Sign-in with local accounts; first run creates the owner | v1 | M1 | A team shares one install |
| 2 | Contacts and companies: list, detail, create, edit, archive | v1 | M1 | |
| 3 | Deals in a pipeline: board by stage and list, move between stages, won and lost | v1 | M2 | Stages come from the pack |
| 4 | Activities (call, note, meeting, message) on any record, as a timeline | v1 | M2 | |
| 5 | Tasks with due dates and an owner; a "needs attention" list | v1 | M2 | |
| 6 | Typed custom fields (text, number, date, single-select) and tags on every record | v1 | M3 | The mechanism packs are built on |
| 7 | Pack format: pipelines, custom fields, default views, templates, sample data; validated | v1 | M4 | Plain files, versioned |
| 8 | Install a pack into an empty or existing install; export the current setup as a pack | v1 | M4 | |
| 9 | Saved views: filters and sorts, including on custom fields | v1 | M4 | |
| 10 | Full-text search across records | v1 | M5 | |
| 11 | CSV import with column mapping and preview; CSV export | v1 | M5 | |
| 12 | A general pack (plain sales pipeline) shipped as the default | v1 | M4 | |
| 13 | Auto-dealer pack, with sample data | v1 | M6 | Built from public research; see §9 |
| 14 | CLI and MCP server so an agent can read and write records | v1 | M7 | |
| 15 | Dockerfile, compose file, tunnel and reverse-proxy notes, backup and restore | v1 | M8 | |
| 16 | Roles and per-record permissions | Later | | v1 has owner and member only |
| 17 | Email sync over IMAP | Later | | Free, but large |
| 18 | Import from HubSpot and Salesforce exports | Later | | |
| 19 | Reports and dashboards | Later | | |
| 20 | Inventory (vehicles in stock) as a pack-defined record type | Later | | Needs packs to define new record types, not only fields |
| 20a | Lead import from a structured file with a pack-supplied mapping | Later | | Dealers receive leads as ADF XML by email. The core would read XML or JSON by a mapping file the pack ships, so no dealership code enters the core |
| 20b | Storing credit applications, Social Security numbers or ID scans | Drop | | Holding that data brings the FTC Safeguards Rule's security obligations onto whoever hosts it. The pack records a financing status, never the application |
| 21 | Sending marketing email or SMS | Drop | | Needs a paid service |
| 22 | Hosted service, billing | Drop | | |

## 4. Architecture

**Ruby on Rails 8 with SQLite**, chosen by Keith; it is his first Rails project.
Start on the current 8.1 line (8.1.4.1 as of 2026-11-28).
Rails is used the way it ships: server-rendered views with Hotwire (Turbo and
Stimulus) through import maps, so there is no Node toolchain; the built-in
authentication generator for sign-in; Solid Queue, Solid Cache and Solid Cable on
SQLite, so there is no Redis; Minitest; and the Dockerfile Rails generates. Follow
Rails conventions over invention: an agent or a newcomer should find everything
where Rails puts it.

```
app/models/          records, custom fields, pipelines, saved views; the rules live here
app/controllers/     one resourceful controller per record type
app/views/           ERB with Turbo frames and streams
app/javascript/      a few Stimulus controllers; no bundler
lib/rapport/packs/   pack format: load, validate, install, export
lib/rapport/importer/ CSV mapping, preview, import, export
lib/rapport/mcp/     MCP tools over the same model calls as the web UI
lib/tasks/           rake tasks behind bin/rapport
packs/               the general pack and the auto-dealer pack
test/                models, controllers, system tests, fixtures, goldens
bin/rapport          the command-line entry point
```

Rules:
- No trade-specific concept in `app/` or `lib/`. A word like "vehicle" or
  "trade-in" may appear only under `packs/` and in tests of pack loading.
- Business rules live in models and plain Ruby objects, never in controllers or
  views. The web UI, `bin/rapport` and the MCP server call the same code.
- SQLite is the only database, in development and in production. The search index
  is a rebuildable cache; the records are the source of truth.
- Stay on the Rails defaults. Adding a gem needs a reason written in this table.

### Dependencies and why

To be pinned in M0; current versions are unchecked.

| Gem | Why |
|---|---|
| Rails 8 defaults (`sqlite3`, `puma`, `propshaft`, `importmap-rails`, `turbo-rails`, `stimulus-rails`, `solid_queue`, `solid_cache`, `solid_cable`, `bcrypt`) | The framework as generated |
| `rubocop-rails-omakase`, `brakeman` | Lint and security scan; both ship with a new Rails app |
| `mcp` | The official Ruby SDK for the Model Context Protocol (1.12.0 as of 2026-11-28), for `bin/rapport mcp` |

Pack files are YAML, which Ruby reads without a gem. CSV handling uses the `csv`
gem.

## 5. Data model

- **Contact**, **Company**, **Deal**, **Activity**, **Task**, **User**: integer ids,
  plus a stable `external_id` on contacts and companies so a repeated import updates
  instead of duplicating.
- **Pipeline** and **Stage**: defined by the installed pack; a deal belongs to one
  stage.
- **Custom field**: a definition (record type, key, label, type, options) and
  values per record. Keys are stable; labels can change.
- **Saved view**: record type, filters, sort, columns; versioned.
- **Pack**: a folder identified by `name` and `version` in `pack.yml`:

```
packs/auto-dealer/
  pack.yml           name, version, description
  pipelines.yml      pipelines and their stages
  fields.yml         custom fields per record type
  views.yml          default saved views
  templates/         message templates
  sample/            CSV sample data
```

## 6. CLI and HTTP contract

```
bin/setup                              install gems, prepare the database
bin/dev                                run the web app on localhost
bin/rapport user add|list|passwd
bin/rapport pack list|validate <dir>|install <dir>|export <dir>
bin/rapport import <type> <file.csv> [--map <file>] [--dry-run]
bin/rapport export <type> [--json|--csv]
bin/rapport contacts|companies|deals|tasks list [--json]
bin/rapport search <query> [--json]
bin/rapport backup <file> | restore <file>
bin/rapport mcp                        stdio MCP server
bin/rapport version
```

Web routes are Rails resource routes, fixed in M1. Exit codes: 0 ok, 1 error,
2 usage, 3 not found, 4 validation failed. Configuration is by environment
variables and Rails credentials; `RAPPORT_DATA` sets where the database and
uploaded files live.

## 7. Milestones

Each milestone is one GitHub issue, one branch, one PR, one worker thread in its own
worktree. `Depends on` tells the orchestrator which milestones can run in parallel.

| M | Deliverable | Depends on | Done when |
|---|---|---|---|
| M0 | `rails new` on SQLite, CI on Linux and macOS, fixtures, `scripts/accept.sh` passing | – | `accept.sh` passes with `bin/rapport version` |
| M1 | Store, sign-in, contacts and companies in the web UI | M0 | §3 rows 1–2 |
| M2 | Deals and pipeline, activities, tasks | M1 | §3 rows 3–5 |
| M3 | Custom fields and tags | M1 | §3 row 6 |
| M4 | Pack format, install and export, saved views, general pack | M2, M3 | §3 rows 7–9, 12 |
| M5 | Search, CSV import and export | M1 | §3 rows 10–11 |
| M6 | Auto-dealer pack and sample data | M4, research | §3 row 13 |
| M7 | CLI record commands and MCP server | M2 | §3 row 14 |
| M8 | Docker, deployment notes, backup and restore | M4, M5, M7 | §3 row 15 |

M2 and M3 can run side by side; M5 and M7 beside M4. Each milestone is a GitHub
issue: M0 is #1 through M8 is #9.

## 8. Acceptance

`scripts/accept.sh` is the acceptance. It runs the gate (RuboCop, Brakeman, the
Minitest suite including system tests), prepares a scratch database from fixtures,
diffs each read command's `--json` against `test/golden/`, then the live checks
goldens cannot express: an invalid pack exits 4 and names the file and key,
installing the auto-dealer pack then exporting it round-trips, importing the same
CSV twice creates no duplicates, and an unauthenticated request to a record page is
refused. A grep fails the script if a trade word appears under `app/` or `lib/`.

## 9. Decisions

Made by Keith on 2026-11-28:

1. **Web app, not desktop.** Simple and localhost-first to get going; Docker to a
   subdomain through a Cloudflare Tunnel is the intended deployment. Because of this
   little `contractorcrm` code carries over; its data model and ideas do.
2. **First pack: auto dealers, from public research.** Keith has nobody in the
   industry to test with, so the pack is built from published dealership sales
   processes and other open-source CRMs. It is to be labelled as untested with a
   real dealer until someone in the trade has used it. `docs/RESEARCH.md` §4, §5
   and §7 hold the starting material for M6: a ten-stage pipeline, a field list
   that follows the ADF lead format, consent fields for calls and texts, and
   follow-up schedules for unsold and sold customers.
3. **Stack: Rails 8.** Keith has not built on Rails before and wants to. The plan
   therefore stays close to Rails defaults so the conventions teach themselves.

Still open:

4. **Relationship to contractorcrm.** Separate products for now, as drafted?
5. **Licence: MIT, decided by Keith on 2026-11-28.** He does not want to restrict
   anything he does not have to. (`contractorcrm` is AGPL; no code is taken from it.)
5a. **Home and copyright: Lipford-Dutch**, moved from Keith's personal account on
   2026-11-28 before any code. Organisation members have write access by default.
   The door is open to paid hosting or premium features later; the core stays MIT.
6. **Visibility.** The repo is private until Keith says to publish it.

## 10. Process

- One milestone per worker thread (`worker-brief`), draft PR, orchestrator reads the
  full diff and reruns `scripts/accept.sh`, `pr-stress` when the diff touches its
  table, then `gh pr ready` and squash merge.
- Before the tag: `skeptic-review` on main from a fresh session per platform; one
  labelled issue per confirmed bug.
- Release through `ship`.
- Tracking: GitHub issues are the truth; the Basecamp card for this repo has one
  step per milestone.
- The orchestrator writes the worklog entry after each merge; workers report only.
