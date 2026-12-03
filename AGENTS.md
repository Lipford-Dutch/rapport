# rapport

A self-hosted, open-source web CRM for any small business. The core knows
contacts, companies, deals, activities and tasks and nothing about any trade;
an industry pack (plain files: pipeline stages, custom fields, views,
templates) turns it into a CRM for auto dealers, real estate or anything else.
For teams who would otherwise pay for HubSpot or Salesforce. "Done" for v1 is
every row marked v1 in `docs/PLAN.md` §3 passing `scripts/accept.sh` on Linux
and macOS.

## Status
planned, no code yet. Last touched 2026-11-28. `docs/PLAN.md` is a draft: the
shape and stack are decided (Rails 8 web app on SQLite, auto-dealer pack first)
and researched (`docs/RESEARCH.md`); M0 has not happened. Issues #1 to #9 are M0
to M8.

## Commands
```bash
bash scripts/accept.sh   # the acceptance; passes once M0 lands (needs the generated Rails app)
```

## Pointers
- `docs/PLAN.md` — goal, feature matrix, architecture, contract, milestones, decisions.
- `docs/DESIGN.md` — visual principles, language, tokens, and component patterns; raw assets (CSS, font, icons, logos, app icons) are staged in `docs/design/` for M0+.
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
