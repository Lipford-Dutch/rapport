# rapport

A general-purpose open-source CRM. The core knows contacts, companies, deals,
activities and tasks and nothing about any trade; an industry pack (plain
files: pipeline stages, custom fields, templates) turns it into a CRM for auto
dealers, real estate or anything else. For small businesses who would otherwise
pay for HubSpot or Salesforce. What "done" means for v1 is not set yet.

## Status
planned, no code yet. Last touched 2026-11-28. `docs/PLAN.md` is a draft and
stops at its open decisions: the stack and shape are Keith's call and are not
made.

## Pointers
- `docs/PLAN.md` — goal, the open decisions, a first feature list.
- Origin of the idea: `~/Projects/project-ideas/ideas/crm/`.
- Prior art of Keith's own: `~/Projects/contractorcrm` (Tauri desktop app, Rust
  and TypeScript, SQLite, AGPL) already has contacts, companies, a pipeline,
  activities, tasks, tags, typed custom fields, saved views, CSV import and
  export, full-text search and an MCP helper.
- Session logs: `~/Projects/worklog/projects/rapport.md` (not in this repo).

## Conventions & Gotchas
- Nothing in the build or at runtime may need a paid service.
- No trade-specific concept goes in the core. If a feature only makes sense for
  one industry, it belongs in a pack.
- Stands alone: it must install and run without any other repo of Keith's.
- Commits: `<type>: <description>`, author @ContractorKeith only.

## Out of Scope
- A hosted service, billing or licence keys.
- Contractor features. Those stay in `contractorcrm`.
