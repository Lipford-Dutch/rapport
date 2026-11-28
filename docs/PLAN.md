# rapport — Build Plan

Status: **draft**, no code yet (2026-11-28). Written from the idea brief in
`project-ideas/ideas/crm/` and a read of `contractorcrm`'s `AGENTS.md` and source
tree. No other CRM and no dealership workflow has been studied yet; §2 and the
auto-dealer pack wait on that research. Keith decided the shape (§9); the stack in
§4 is a proposal he has not confirmed.

## 1. Goal

A self-hosted web CRM for any small business. The core carries contacts, companies,
deals, activities and tasks and knows nothing about any trade; an **industry pack**
supplies what is specific to a line of work. A pack is a folder of plain files
(pipeline stages, custom fields, default views, message templates, sample data)
that anyone can write and share without touching code. The first pack is for auto
dealers.

It runs as one binary on localhost to start, and in Docker behind a subdomain
(Keith's own route is a Cloudflare Tunnel) for a team. v1 is done when every row
marked **v1** in §3 works on Linux and macOS and `scripts/accept.sh` passes from a
clean clone.

## 2. Inspirations and what to skip

To be filled by a research pass before M1. Candidates to study: Twenty, EspoCRM and
SuiteCRM (open-source CRMs), HubSpot and Salesforce (the products being replaced),
and `contractorcrm` for the data model Keith has already proven.

| Source | Copy | Skip |
|---|---|---|
| `contractorcrm` (Keith's) | Record types, typed custom fields, saved views, CSV import with stable external ids, FTS5 search | Desktop shell, contractor hand-off to jobs and quotes, single-user assumption |
| _others not yet studied_ | | |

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
| 21 | Sending marketing email or SMS | Drop | | Needs a paid service |
| 22 | Hosted service, billing | Drop | | |

## 4. Architecture

Proposed stack, not yet confirmed by Keith: **Go, SQLite and server-rendered HTML
with htmx**. One binary serves everything, which keeps localhost use to a single
command and the Docker image small, and it matches `penciled` and `on-cue` so the
three share habits. The alternative worth naming is Rails 8, which is faster to
build CRUD in but is a different toolchain from the rest of Keith's projects.

```
cmd/rapport/         main, flag parsing, command dispatch
internal/core/       record types, validation, pipeline rules; no I/O
internal/store/      SQLite: records, custom field values, activities, users
internal/packs/      pack format, validation, install, export
internal/search/     FTS5 index and queries
internal/importer/   CSV mapping, preview, import, export
internal/auth/       accounts, sessions, password hashing
internal/web/        HTTP handlers and templates
internal/mcpserver/  MCP tools over the same core calls as the web UI
packs/               the general pack and the auto-dealer pack
testdata/            fixture data and goldens
```

Rules:
- No trade-specific concept in `internal/`. A word like "vehicle" or "trade-in" may
  appear only under `packs/` and in tests of pack loading.
- `internal/store` alone imports `database/sql`.
- The web UI, the CLI and the MCP server call the same functions; none reaches the
  store directly.
- The search index is a rebuildable cache; the records are the source of truth.

### Dependencies and why

Proposed; versions and fitness are unchecked until M0.

| Module | Why |
|---|---|
| `modernc.org/sqlite` | SQLite without CGO, so one command cross-compiles |
| `golang.org/x/crypto` | Password hashing |
| `github.com/BurntSushi/toml` | Pack files |
| `github.com/modelcontextprotocol/go-sdk` | MCP server |
| htmx (one vendored JS file) | Partial page updates without a front-end build |

## 5. Data model

- **Contact**, **Company**, **Deal**, **Activity**, **Task**, **User**: integer ids,
  plus a stable `external_id` on contacts and companies so a repeated import updates
  instead of duplicating.
- **Pipeline** and **Stage**: defined by the installed pack; a deal belongs to one
  stage.
- **Custom field**: a definition (record type, key, label, type, options) and
  values per record. Keys are stable; labels can change.
- **Saved view**: record type, filters, sort, columns; versioned.
- **Pack**: a folder identified by `name` and `version` in `pack.toml`:

```
packs/auto-dealer/
  pack.toml          name, version, description
  pipelines.toml     pipelines and their stages
  fields.toml        custom fields per record type
  views.toml         default saved views
  templates/         message templates
  sample/            CSV sample data
```

## 6. CLI and HTTP contract

```
rapport serve                       run the web app
rapport init <dir>                  create a data folder
rapport user add|list|passwd
rapport pack list|validate <dir>|install <dir>|export <dir>
rapport import <type> <file.csv> [--map <file>] [--dry-run]
rapport export <type> [--json|--csv]
rapport contacts|companies|deals|tasks list [--json]
rapport search <query> [--json]
rapport backup <file> | restore <file>
rapport mcp                         stdio MCP server
rapport version
```

The web routes are fixed in M1. Exit codes: 0 ok, 1 error, 2 usage, 3 not found,
4 validation failed. Global flags: `--data <dir>`, `--json`. Config precedence:
flag > env > file > default.

## 7. Milestones

Each milestone is one GitHub issue, one branch, one PR, one worker thread in its own
worktree. `Depends on` tells the orchestrator which milestones can run in parallel.

| M | Deliverable | Depends on | Done when |
|---|---|---|---|
| M0 | Scaffold, CI on Linux and macOS, fixture data, `scripts/accept.sh` passing | – | `accept.sh` passes with `rapport version` |
| M1 | Store, sign-in, contacts and companies in the web UI | M0 | §3 rows 1–2 |
| M2 | Deals and pipeline, activities, tasks | M1 | §3 rows 3–5 |
| M3 | Custom fields and tags | M1 | §3 row 6 |
| M4 | Pack format, install and export, saved views, general pack | M2, M3 | §3 rows 7–9, 12 |
| M5 | Search, CSV import and export | M1 | §3 rows 10–11 |
| M6 | Auto-dealer pack and sample data | M4, research | §3 row 13 |
| M7 | CLI record commands and MCP server | M2 | §3 row 14 |
| M8 | Docker, deployment notes, backup and restore | M4, M5, M7 | §3 row 15 |

M2 and M3 can run side by side; M5 and M7 beside M4.

## 8. Acceptance

`scripts/accept.sh` is the acceptance. It runs the gate (tests with the race
detector, gofmt, vet, staticcheck), builds, seeds a scratch data folder from
`testdata/`, diffs each read command's `--json` against `testdata/golden/`, then the
live checks goldens cannot express: an invalid pack exits 4 and names the file and
key, installing the auto-dealer pack then exporting it round-trips, importing the
same CSV twice creates no duplicates, and an unauthenticated request to a record
page is refused. A grep fails the script if a trade word appears under `internal/`.

## 9. Decisions

Made by Keith on 2026-11-28:

1. **Web app, not desktop.** Simple and localhost-first to get going; Docker to a
   subdomain through a Cloudflare Tunnel is the intended deployment. Because of this
   little `contractorcrm` code carries over; its data model and ideas do.
2. **First pack: auto dealers, from public research.** Keith has nobody in the
   industry to test with, so the pack is built from published dealership sales
   processes and other open-source CRMs. It is to be labelled as untested with a
   real dealer until someone in the trade has used it.

Still open:

3. **Stack.** Go, SQLite and htmx as proposed in §4, or something else?
4. **Relationship to contractorcrm.** Separate products for now, as drafted?
5. **Licence.** MIT as scaffolded; `contractorcrm` is AGPL.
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
