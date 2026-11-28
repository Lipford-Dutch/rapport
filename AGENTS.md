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
shape is decided (web app, auto-dealer pack first), the stack in its §4 is
proposed and not confirmed.

## Commands
```bash
bash scripts/accept.sh   # the acceptance; passes once M0 lands (needs go.mod and cmd/rapport)
```

## Pointers
- `docs/PLAN.md` — goal, feature matrix, architecture, contract, milestones, decisions.
- Origin of the idea: `~/Projects/project-ideas/ideas/crm/`.
- Prior art of Keith's own: `~/Projects/contractorcrm` (Tauri desktop app, Rust
  and TypeScript, SQLite, AGPL). Take the data model and ideas, not the code.
- Session logs: `~/Projects/worklog/projects/rapport.md` (not in this repo).

## Conventions & Gotchas
- Nothing in the build or at runtime may need a paid service.
- No trade-specific concept goes in the core. If a feature only makes sense for
  one industry, it belongs in a pack under `packs/`.
- Localhost first: `rapport serve` with no configuration must give a working
  app. Docker and a tunnel are a deployment, not a requirement.
- The auto-dealer pack is built from public research, not from a dealer. Say so
  wherever it is described, and keep its sources in the repo.
- Stands alone: it must install and run without any other repo of Keith's.
- Pure Go only (`modernc.org/sqlite`, no CGO) if the proposed stack is confirmed.
- One milestone = one issue = one branch = one PR = one worker thread in its own worktree.
- Commits: `<type>: <description>`, author @ContractorKeith only.

## Out of Scope
- A hosted service, billing or licence keys.
- Sending marketing email or SMS.
- Contractor features. Those stay in `contractorcrm`.
