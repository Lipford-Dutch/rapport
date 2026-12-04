# Changelog

## 0.1.0 (2026-12-04)

The first version: every feature marked v1 in `docs/PLAN.md` §3, each passing
`scripts/accept.sh` on Linux and macOS. An early release: it is new, no team
has used it for real work yet, and bugs are expected. Keep backups.

1. Sign-in with local accounts; the first run creates the owner, and the owner
   manages members (add, reset password, deactivate).
2. Contacts and companies: list, detail, create, edit, archive and restore.
3. Deals in a pipeline: a board by stage and a list, moves between stages, won
   and lost (with a reason), reopening; pipeline tabs when a pack adds its own
   pipeline, a primary pipeline, and archiving an unused one.
4. Activities (call, note, meeting, message) on any record, as a timeline.
5. Tasks with due dates and an owner, and a "Needs attention" list of overdue
   and due-today tasks and deals with no open task.
6. Typed custom fields (text, number, date, single-select) and tags on every
   record, grouped in forms and detail pages.
7. The pack format: pipelines, custom fields, default views, message templates
   and sample data in plain files, validated before install.
8. Installing a pack into an empty or existing install, additively and
   idempotently, from the Packs page, the first-run screen or
   `bin/rapport pack install`; exporting the current setup as a pack.
9. Saved views: filters (including on custom fields, tags, `@me` and `@today`),
   sorts and columns, shown as tabs on each list.
10. Full-text search across contacts, companies, deals and activities, from a
    dialog on every page (`/`, `Ctrl K`) and `bin/rapport search`.
11. CSV import with column mapping and a preview, matched by `external_id`;
    CSV and JSON export of every list.
12. The general pack (a plain sales pipeline), installed by default.
13. The auto-dealer pack with an invented sample store, built from published
    sources and not yet used by a dealership (`packs/auto-dealer/SOURCES.md`).
14. A command line (`bin/rapport`) and a stdio MCP server (`bin/rapport mcp`)
    so an agent can read and write records through the same rules as the web UI.
15. A Dockerfile and compose file, a deployment guide for a Cloudflare Tunnel
    or a reverse proxy (`docs/DEPLOY.md`), production settings from the
    environment, and `bin/rapport backup` and `restore`.
