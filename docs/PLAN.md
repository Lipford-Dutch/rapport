# rapport — Build Plan

Status: **v0.3.0 released** (2026-12-21); `CHANGELOG.md` lists each release
since v0.1.0 (2026-12-04) and what is on `main` for the next one. M0 to M8 are
the first version and every v1 row in §3 passes `scripts/accept.sh` on Linux
and macOS. Work after that is planned in `docs/features/`, most recently the
whole-app review of 2026-12-21 (`docs/features/review-2026-12-21/PLAN.md`).
The sceptical review in §10 was run after the v0.1.0 tag, on Linux (fixes in
v0.1.1) and on macOS (fixes in v0.1.2); bugs are still expected. Written from the
original idea brief,
a read of `contractorcrm` (an earlier desktop CRM for contractors by one of the
maintainers), and the research in `docs/RESEARCH.md`, which says what was checked and what
was not. Everything in it about dealerships comes from vendor and training-company
sources and is unreviewed by anyone in the trade. The shape and the stack are
decided (§9).

## 1. Goal

A self-hosted web CRM for any small business. The core carries contacts, companies,
deals, activities and tasks and knows nothing about any trade; an **industry pack**
supplies what is specific to a line of work. A pack is a folder of plain files
(pipeline stages, custom fields, default views, message templates, sample data)
that anyone can write and share without touching code. The first pack is for auto
dealers.

It runs with one command on localhost to start, and in Docker behind a subdomain
(the maintainers' own route is a Cloudflare Tunnel) for a team. v1 is done when every row
marked **v1** in §3 works on Linux and macOS and `scripts/accept.sh` passes from a
clean clone.

## 2. Inspirations and what to skip

From `docs/RESEARCH.md`. Licences in that file are unchecked; read each project's
licence file before copying anything.

| Source | Copy | Skip |
|---|---|---|
| `contractorcrm` (a maintainer's earlier desktop CRM) | Record types, typed custom fields, saved views, CSV import with stable external ids, FTS5 search | Desktop shell, contractor hand-off to jobs and quotes, single-user assumption |
| Fat Free CRM | A maintained Rails CRM (v0.28.0, April 2026): read how it lays out models, custom fields and plugins in Rails before M1 | It has no pack idea; do not fork it |
| Twenty | Installable apps that define objects, fields and views: the closest thing to a pack | Packs as code; NestJS, React, Postgres and Redis |
| EspoCRM | A free Real Estate extension shows an industry add-on people actually install | Extensions as PHP code |
| SuiteCRM, Krayin | Typed custom attributes on every record type | Module installers |
| HubSpot, Salesforce | The plain sales pipeline most people expect, for the general pack | Per-seat pricing, everything else |

No CRM found ships a car-dealership pack, and none defines a pack as plain files
with no code. That is the gap rapport is aimed at.

## 3. Feature matrix

**v1** = in scope now. **Later** = not in v1, and not ruled out. **Drop** = deliberately never.

| # | Feature | Decision | Milestone | Notes |
|---|---|---|---|---|
| 1 | Sign-in with local accounts; first run creates the owner | v1 | M1 | A team shares one install |
| 2 | Contacts and companies: list, detail, create, edit, archive | v1 | M1 | |
| 3 | Deals in a pipeline: board by stage and list, move between stages, won and lost | v1 | M2 | Stages come from the pack |
| 4 | Activities (call, note, meeting, message) on any record, as a timeline | v1 | M2 | |
| 5 | Tasks with due dates and an owner; a "needs attention" list | v1 | M2 | |
| 6 | Typed custom fields (text, long text, number, currency, date, select, multi-select, checkbox, URL, email, phone) and tags on every record | v1 | M3, M18 | The mechanism packs are built on |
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
| 19 | Reports: pipeline by stage, forecast, won and lost, lost reasons, with rows that open their deals and CSV | v1 | M18 | Shipped in 0.2.2; drill-down, owner filter and CSV in the 2026-12-21 run. Custom dashboards stay Later |
| 20 | Inventory (vehicles in stock) as a pack-defined record type | Later | | Needs packs to define new record types, not only fields |
| 20a | Lead import from a structured file with a pack-supplied mapping | Later | | Dealers receive leads as ADF XML by email. The core would read XML or JSON by a mapping file the pack ships, so no dealership code enters the core |
| 20b | Storing credit applications, Social Security numbers or ID scans | Drop | | Holding that data brings the FTC Safeguards Rule's security obligations onto whoever hosts it. The pack records a financing status, never the application |
| 21 | Sending marketing email or SMS | Later | | Needs a paid service, so not in v1 |
| 22 | A hosted or managed service, billing | Later | | Not ruled out. The licence lets anyone offer one |
| 23 | A desktop app | v1 | | Shipped in 0.2.3: a Tauri window around the web app with a bundled Ruby (`docs/DESKTOP.md`) |
| 23a | A native mobile app | Later | | Not ruled out |

## 4. Architecture

**Ruby on Rails 8 with SQLite.** Start on the current 8.1 line (8.1.4.1 as of 2026-11-28).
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

Pinned in M0 (2026-12-03) by `Gemfile.lock` on Ruby 3.4.13 (`.ruby-version`).
The lock lists both `x86_64-linux` and `arm64-darwin`.

| Gem | Version | Why |
|---|---|---|
| `rails` | 8.1.4.1 | The framework |
| `sqlite3` | 2.10.2 | The only database |
| `puma` | 8.1.4 | Web server, as generated |
| `propshaft` | 1.3.2 | Asset pipeline, as generated |
| `importmap-rails`, `turbo-rails`, `stimulus-rails` | 2.2.3, 2.0.23, 1.3.4 | Hotwire with no Node |
| `solid_queue`, `solid_cache`, `solid_cable` | 1.7.2, 1.0.10, 4.1.0 | Jobs, cache and cable on SQLite, no Redis |
| `jbuilder`, `bootsnap`, `thruster`, `image_processing`, `tzinfo-data` | 2.15.1, 1.26.2, 0.1.28, 1.14.0, – | As generated: JSON views, boot cache, HTTP front for the Dockerfile, Active Storage variants, Windows zoneinfo |
| `debug`, `web-console` | 1.11.1, 4.3.0 | Development, as generated |
| `capybara`, `selenium-webdriver` | 3.40.0, 4.54.0 | System tests in headless Chrome, as generated |
| `rubocop-rails-omakase`, `brakeman`, `bundler-audit` | 1.1.0, 8.1.1, 0.9.3 | Lint and security scans; all ship with a new Rails app |
| `bcrypt` | M1 | Arrives with the authentication generator |
| `csv` | 3.3.7 | CSV import and export; a bundled gem since Ruby 3.4, so it must be in the `Gemfile` |
| `mcp` | 1.13.0 | The official Ruby SDK for the Model Context Protocol, for `bin/rapport mcp` |
| `json_schemer` | 2.5.0 | Checks every Link v1 document Rapport receives or sends against the pinned link-protocol JSON Schemas (draft 2020-12); already in the lock through `mcp` |

Pack files are YAML, which Ruby reads without a gem. CSV handling uses the `csv`
gem. Search is an SQLite FTS5 virtual table (`search_entries`), which
`db/schema.rb` carries as `create_virtual_table`, so the schema stays in Ruby.

## 5. Data model

- **Contact**, **Company**, **Deal**, **Activity**, **Task**, **User**: integer ids,
  plus a stable `external_id` on contacts and companies so a repeated import updates
  instead of duplicating (else a contact matches by email, a company by website
  domain or name).
- **Deal stage change**: one row per stage a deal enters, with when, who and which
  agent; the Reports page's conversion and time in stage read it by stage id.
- **Pipeline** and **Stage**: defined by the installed pack; a deal belongs to one
  stage.
- **Custom field**: a definition (record type, key, label, type, options,
  optional `group` in `fields.yml` so packs can group fields in forms and
  detail rails) and values per record. Keys are stable; labels and groups can
  change.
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
bin/rapport pack list|validate <dir>|install <dir> [--sample] [--primary]|export <dir> [--name <name>]
bin/rapport import <type> <file.csv> [--map <file>] [--dry-run]
bin/rapport export <type> [--json|--csv] [--all | --view <key> [--as <email>]]
bin/rapport contacts|companies|deals|tasks|activities list|show <id>|create|update <id> [--json]
bin/rapport deals list [--pipeline <key>] [--view <key> [--as <email>]]   @me in a view is the acting member
bin/rapport deals move <id> --stage <key> | win <id> | lose <id> --reason <text>
bin/rapport tasks complete <id>
bin/rapport search <query> [--json]
bin/rapport backup <file> [--force] | restore <file|-> [--force]
bin/rapport mcp [--as <email>] [--agent <name>] [--read-only]   stdio MCP server
bin/rapport version
```

Web routes (M1, M2, M3, M4, M5):

```
GET  /                              contacts#index (root)
GET  /setup, POST /setup            first-run owner setup (gone once a user exists)
GET  /session/new                   sign-in form
POST /session, DELETE /session      sign in / sign out
GET  /users, POST /users            owner-only team management
PATCH /users/:id/reset_password     owner-only password reset
PATCH /users/:id/deactivate         owner-only member deactivation
PATCH /users/:id/reactivate         owner-only member reactivation
GET  /custom_fields, POST /custom_fields               owner-only custom field definitions (?record_type=)
GET  /custom_fields/:id/edit, PATCH /custom_fields/:id owner-only field edit (key is read-only)
PATCH /custom_fields/:id/move_up, /move_down           owner-only field reorder
PATCH /custom_fields/:id/retire, /restore              owner-only retire (keeps values) and restore
GET  /packs, POST /packs/install                       owner-only packs admin with pre-install preview and install (primary=1 makes its pipeline the main one)
GET  /pipelines, PATCH /pipelines/:id                  owner-only stage editor: one form saves every stage's name, probability and rotting days, and moves, hides or shows one
POST /pipelines/:id/stages                             owner-only; adds a stage at the end
PATCH /pipelines/:id/archive, /pipelines/:id/restore   owner-only; archive refused while the pipeline has open deals
GET  /saved_views/new, POST /saved_views               create a saved view (members and owners)
GET  /saved_views/:id/edit, PATCH /saved_views/:id     edit a saved view (including pack-shipped views)
GET  /templates                                        read-only message templates with copy button
GET  /contacts, POST /contacts      list (?archived=1, ?sort=, ?dir=, ?tag=, ?cols[]=, ?page=) and create
GET  /contacts/duplicates (?email=), /companies/duplicates (?name=, ?website=)   the new-record form's duplicate check, a Turbo Frame
GET  /contacts/new, /contacts/:id, /contacts/:id/edit, PATCH /contacts/:id
PATCH /contacts/:id/archive, /contacts/:id/restore
GET  /companies, POST /companies    list (?archived=1, ?sort=, ?dir=, ?tag=, ?cols[]=, ?page=) and create
GET  /companies/new, /companies/:id, /companies/:id/edit, PATCH /companies/:id
PATCH /companies/:id/archive, /companies/:id/restore
GET  /deals, POST /deals            list (?pipeline=<key>, ?view=open|won|lost|archived, ?sort=, ?dir=, ?tag=, ?cols[]=, ?page=) and create
GET  /deals/new (?pipeline=<key>), /deals/:id, /deals/:id/edit, PATCH /deals/:id
PATCH /deals/:id/archive, /deals/:id/restore
PATCH /deals/:id/move (stage_id), /advance, /win, /lose (lost_reason), /reopen
GET  /deals/board                   open-stage board of one pipeline (?pipeline=<key>; the main one by default)
PATCH /deals/board/:id (stage_id)   move from the board; answers with Turbo Streams
POST /contacts/:id/activities, /companies/:id/activities, /deals/:id/activities
POST /contacts/:id/tasks, /companies/:id/tasks, /deals/:id/tasks
GET  /tasks, POST /tasks, GET /tasks/new   list (?view=open|done, ?page=) and create
PATCH /tasks/:id/complete, /tasks/:id/reopen
GET  /attention                     Today: summary tiles, overdue and due-today tasks, rotting deals, deals with no open task, recent activity
GET  /search                        search results (?q=); a Turbo Frame request gets the dialog's results only
GET  /import/new, POST /import      import step 1: record type and CSV upload (?record_type=Contact|Company|Deal)
GET  /import/mapping, PATCH /import/mapping   step 2: map columns to fields
GET  /import/preview, POST /import/run        step 3: dry-run counts and row errors, then import
DELETE /import                      cancel and discard the upload
GET  /contacts.csv, /companies.csv, /deals.csv, /tasks.csv   the list as CSV, with the same params as the page
GET  /up, /manifest                 health check and web app manifest
```

Records are archived, never deleted; there are no `DELETE` routes for contacts,
companies, deals, activities or tasks. Won and lost are a deal's status, never
stages; a deal's stage moves, wins, losses and reopenings are activities of
kind `note` with `system_entry` set. Exit codes: 0 ok, 1 error, 2 usage, 3 not found, 4 validation
failed. `restore` exits 1 when it refuses to replace data without `--force`
(or while the server runs, with or without `--force`), 3 for a missing file and 4 for a damaged or altered
archive. Configuration is by environment variables (no credentials file):
`SECRET_KEY_BASE` (required in production), `RAPPORT_HOSTS`,
`RAPPORT_TIME_ZONE`, `RAPPORT_ASSUME_SSL`, and for Docker `RAPPORT_PORT` and
`TUNNEL_TOKEN` (`.env.example`, `docs/DEPLOY.md`);
`RAPPORT_DATA` sets where the database and uploaded files live.

## 7. Milestones

Each milestone is one GitHub issue, one branch, one PR, one worker thread in its own
worktree. `Depends on` shows which milestones can run in parallel.

| M | Deliverable | Depends on | Done when | Status |
|---|---|---|---|---|
| M0 | `rails new` on SQLite, CI on Linux and macOS, fixtures, `scripts/accept.sh` passing; install `tokens.css` (`docs/DESIGN.md` §7), Hanken Grotesk font, Lucide icons, logos, app icons (`docs/design/`), and base layout | – | `accept.sh` passes with `bin/rapport version` | Done (#14) |
| M1 | Store, sign-in & first-run owner setup, contacts and companies in the web UI (app shell, hairline tables, 2-column detail per `docs/DESIGN.md` §6) | M0 | §3 rows 1–2 | Done (#15) |
| M2 | Deals and pipeline, activities, tasks (scalable stage bar, open-stage deal board, pinned activity composer & timeline per `docs/DESIGN.md` §6) | M1 | §3 rows 3–5 | Done (#17) |
| M3 | Custom fields and tags (grouped custom fields & inline edit per `docs/DESIGN.md` §6) | M1 | §3 row 6 | Done (#16) |
| M4 | Pack format, install and export, saved views, general pack (pack pre-install preview & saved view tabs/filter chips per `docs/DESIGN.md` §6) | M2, M3 | §3 rows 7–9, 12 | Done (#18) |
| M5 | Search, CSV import and export (global `⌘K` / `/` search & 3-step CSV import stepper per `docs/DESIGN.md` §6) | M1 | §3 rows 10–11 | Done (#19) |
| M6 | Auto-dealer pack and sample data | M4, research | §3 row 13 | Done (#22) |
| M7 | CLI record commands and MCP server | M2 | §3 row 14 | Done (#21) |
| M8 | Docker, deployment notes, backup and restore | M4, M5, M7 | §3 row 15 | Done (#24) |
| M9 | Visual foundation: tokens, elevation, shell & auth (`v0.2.1`) | M8 | `accept.sh` + design audit checklist | Done (#71) |
| M10 | Tables, full-row clicks, toolbar declutter & dates/timezones (`v0.2.1`) | M9 | `accept.sh` + local-tz/12h/year + row-link | Done (#72) |
| M11 | Saved views overhaul, `last_activity_at`, relative dates & `group_by` (`v0.2.1`) | M9 | `accept.sh` + collapsible sidebar + `@today-N` | Done (#74) |
| M12 | Company logos, contact photos & record file attachments (`v0.2.1`) | M9 | `accept.sh` + Active Storage variants + backup | Done (#73) |
| M13 | Record workspace, stage bar, deal board, hidden stages & packs polish (`v0.2.1`) | M9, M10 | `accept.sh` + `v0.2.1` release tag | Done (#75) |
| M14 | Activities & tasks ergonomics, company activity roll-up & `.ics` feed (`v0.2.2`) | M10 | `accept.sh` + task edit + roll-up + `.ics` | Done (#76) |
| M15 | Today command center & deal rotting indicators (`v0.2.2`) | M11, M13, M14 | `accept.sh` + Today view + rotting badges | Done (#79) |
| M16 | Interactive message templates with CRUD & merge variables (`v0.2.2`) | M9 | `accept.sh` + template CRUD + composer picker | Done (#78) |
| M17 | Follow-up task schedules / cadences (`schedules.yml`) (`v0.2.2`) | M14, M16 | `accept.sh` + pack schedule round-trip | Done (#80) |
| M18 | Lightweight reports & richer custom field types (`v0.2.2`) | M11, M13 | `accept.sh` + `/reports` + `v0.2.2` release tag | Done (#77) |
| M19 | `ApiToken` auth, Settings → API & Agents UI, `bin/rapport token` & public discovery | M1, M7 | `accept.sh` + token auth + `/llms.txt` + `/.well-known/rapport.json` | Done (#84) |
| M20 | Remote Streamable HTTP MCP (`/mcp`), v0.2.2+v0.3 tool parity, Resources & Prompts | M19 | `accept.sh` + stateless `/mcp` + resources/prompts | Done (#84) |
| M21 | Core REST/JSON HTTP API (`/api/v1`), RFC 9457 errors, cursor pagination, idempotency, OpenAPI 3.1 & `skill.md` | M19, M20 | `accept.sh` + route-covered OpenAPI 3.1 + `skill.md` | Done (#84) |

M2 and M3 can run side by side; M5 and M7 beside M4. For `v0.2.1`, M10, M11 and M12 run in parallel after M9; for `v0.2.2`, M14 and M16 run in parallel, followed by M15, M17 and M18. Each milestone is a GitHub issue: M0–M8 are #1–#9, M9–M18 are #61–#70.

## 8. Acceptance

`scripts/accept.sh` is the acceptance. It runs the gate (RuboCop, Brakeman, the
Minitest suite including system tests), prepares a scratch database from fixtures,
diffs each read command's `--json` against `test/golden/`, then the live checks
goldens cannot express: an invalid pack exits 4 and names the file and key,
installing the auto-dealer pack then exporting it round-trips, importing the same
CSV twice creates no duplicates, an unauthenticated request to a record page is
refused, a backup restored with `--force` brings back an earlier value, and a
production server needs `SECRET_KEY_BASE`, refuses a foreign Host, sets secure
cookies and limits sign-in attempts. A grep fails the script if a trade word appears under `app/` or `lib/`.

## 9. Decisions

Decided on 2026-11-28:

1. **Web app, not desktop.** Simple and localhost-first to get going; Docker to a
   subdomain through a Cloudflare Tunnel is the intended deployment. Because of this
   little `contractorcrm` code carries over; its data model and ideas do.
2. **First pack: auto dealers, from public research.** Nobody on the project works
   in that industry, so the pack is built from published dealership sales
   processes and other open-source CRMs. It is to be labelled as untested with a
   real dealer until someone in the trade has used it. `docs/RESEARCH.md` §4, §5
   and §7 hold the starting material for M6: a ten-stage pipeline, a field list
   that follows the ADF lead format, consent fields for calls and texts, and
   follow-up schedules for unsold and sold customers.
3. **Stack: Rails 8.** The plan stays close to Rails defaults so that someone new
   to Rails finds everything where Rails puts it.
4. **Licence: MIT, copyright Lipford-Dutch.** Nothing is restricted that does not
   have to be. (`contractorcrm` is AGPL; no code is taken from it.) The door is
   open to paid hosting or premium features later; the core stays MIT.

Decided on 2026-12-04:

5. **No relationship to contractorcrm.** rapport is its own product: it shares
   no code, data or roadmap with `contractorcrm`, and neither depends on the
   other.

Decided on 2026-12-09:

- **Stages edited in the app win over a pack reinstall.** Installing a pack
  again only adds the stages that are missing; names, order, probabilities,
  rotting days and hidden flags stay as they are in the app.

Still open:

6. **Visibility.** The repo is private until the maintainers publish it.

## 10. Process

- One milestone per worker session in its own worktree, delivered as a draft PR. A
  maintainer reads the full diff and reruns `scripts/accept.sh` before the PR is
  marked ready and squash-merged.
- A diff that touches input handling, concurrency, permissions or stored data gets
  a short edge-case test pass from someone who did not write it.
- Before a release tag: a sceptical review of main from a fresh session on each
  shipping platform, one labelled issue per confirmed bug, each fixed with a test.
- GitHub issues are the record of what is planned and what is done.
