# rapport

A self-hosted, open-source web CRM for any small business. The core knows
contacts, companies, deals, activities and tasks and nothing about any trade;
an industry pack (plain files: pipeline stages, custom fields, views,
templates) turns it into a CRM for auto dealers, real estate or anything else.
For teams who would otherwise pay for HubSpot or Salesforce. "Done" for v1 is
every row marked v1 in `docs/PLAN.md` §3 passing `scripts/accept.sh` on Linux
and macOS.

## Status
M5 (#6), last touched 2026-12-03: full-text search over contacts, companies,
deals and activities in one SQLite FTS5 table kept in step by the `Searchable`
concern and rebuildable (`Rapport::Search`); a search dialog on every page (`/`,
`Ctrl K` / `⌘K`) and a `/search` results page; CSV import for contacts,
companies and deals through `lib/rapport/importer/` (mapping, preview, runner,
matched by `external_id`) as a 3-step web stepper and `bin/rapport import`;
CSV export of every list and `bin/rapport export`. See `docs/IMPORT.md`.

M4 (#5): pack format (`pack.yml`, `pipelines.yml`,
`fields.yml`, `views.yml`, `templates/`, `sample/`), loader, validator,
transactional additive/idempotent installer, canonical byte-for-byte exporter,
and `bin/rapport pack list|validate|install|export`; saved views (`SavedView`,
`Rapport::Views::Query` with all 7 ops across core, custom, and tag fields, list
view tabs, removable filter chips, Save/Edit view UI, sidebar Saved views);
read-only message templates page with copy buttons; the `packs/general/` default
pack installed on `bin/setup` and first-run setup; first-run pack picker,
owner-only Packs admin page with pre-install preview, sidebar pack footer, and
`docs/PACKS.md`. Built on M1 (#2), M2 (#3), and M3 (#4). Next up: M6 (auto-dealer pack), M7 (CLI record commands, MCP).
`docs/PLAN.md` is the plan; issues #1 to #9 are M0 to M8.

## Commands
```bash
bin/setup                            # install gems, prepare the database, start bin/dev
bin/dev                              # serve the app on http://localhost:3000
bin/rails test                       # unit, controller, CLI and helper tests
bin/rails test:system                # browser tests in headless Chrome or Chromium
bin/rapport version                  # the CLI; commands live under lib/rapport/cli/
bin/rapport user add|list|passwd     # manage local user accounts
bin/rapport pack list|validate|install|export  # manage industry packs
bin/rapport contacts list [--json]   # list active contacts
bin/rapport companies list [--json]  # list active companies
bin/rapport deals list [--json]      # list active deals (--all adds archived)
bin/rapport tasks list [--json]      # list open tasks (--all adds done)
bin/rapport search <query> [--json]  # search records (--rebuild refills the index)
bin/rapport import <type> <file.csv> [--map <file>] [--dry-run]   # contacts, companies or deals
bin/rapport export <type> [--csv|--json] [--all]                  # contacts, companies, deals or tasks
bash scripts/accept.sh               # the acceptance: lint, Brakeman, all tests, goldens, live checks
```
`RAPPORT_DATA` sets where databases and uploads live (default `storage/`).

## Pointers
- `docs/PLAN.md` — goal, feature matrix, architecture, contract, milestones, decisions.
- `docs/PACKS.md` — pack format reference, every key, install rules, worked example, and CLI workflow.
- `docs/DESIGN.md` — visual principles, language, tokens, and component patterns; raw assets (CSS, font, icons, logos, app icons) are staged in `docs/design/` for M0+.
- `docs/RAILS.md` — where things live in this Rails app, for newcomers.
- `docs/IMPORT.md` — CSV shape, the map file, `external_id`, limits, export escaping.
- `docs/RESEARCH.md` — background, with a list of what was and was not checked.
- Prior art: `contractorcrm`, an earlier desktop CRM for contractors by one of
  the maintainers (Tauri, Rust and TypeScript, SQLite, AGPL). Take the data model
  and ideas, not the code.

## Conventions & Gotchas
- Nothing in the build or at runtime may need a paid service.
- No trade-specific concept goes in the core. If a feature only makes sense for
  one industry, it belongs in a pack under `packs/`; trade words never appear in `app/` or `lib/`.
- Localhost first: `bin/setup` then `bin/dev` with no configuration must give a
  working app. Docker and a tunnel are a deployment, not a requirement.
- The auto-dealer pack is built from public research, not from a dealer. Say so
  wherever it is described, and keep its sources in the repo.
- Stands alone: it must install and run without any other project.
- Rails 8 the way it ships: Hotwire with import maps (no Node), SQLite for the
  database, queue, cache and cable (no Redis, no Postgres), Minitest, the
  built-in authentication generator. Prefer the Rails convention over a
  cleverer structure, and give a reason in
  `docs/PLAN.md` §4 before adding a gem.
- Business rules live in models and plain Ruby objects; the web UI,
  `bin/rapport` and the MCP server call the same code.
- One milestone = one issue = one branch = one PR = one worker thread in its own worktree.
- Commits: `<type>: <description>`. The author is the person who ran the
  session; no tool credits and no co-author trailers.

## Not in v1
None of these is ruled out for good; each is simply not part of the first version.
- A hosted or managed service, billing or licence keys.
- Sending marketing email or SMS, which needs a paid service.
- A native mobile or desktop app.

## Never
- Storing credit applications, Social Security numbers or ID scans.
- A trade-specific concept in the core. Anything for one industry is a pack.
