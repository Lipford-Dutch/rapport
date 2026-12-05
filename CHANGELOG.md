# Changelog

## 0.1.1 (2026-12-05)

Fixes from the first sceptical review of 0.1.0 (issues labelled `skeptic`),
and from an independent read of those fixes. No new features.

1. First-run setup: two requests at once can no longer create two owners.
2. Signing in or out empties the browser session, so an import one person
   started is not shown to the next person on the same browser.
3. Sign-in attempts are limited per account as well as per address.
4. A member deactivated while `bin/rapport mcp` is running can no longer read
   or write through it.
5. `restore --force` over a damaged database works; it keeps the damaged files
   in a `pre-restore-<time>-damaged` folder. A running server is refused with
   or without `--force`.
6. `backup` refuses to write over the database or an upload, stages its
   snapshot beside the archive, and reports file errors as one line.
7. `pack export` of a setup with pipelines from several packs is named
   `custom-pack` (or `--name`) and installs over a fresh install; views that
   depend on a retired field are left out and named.
8. `export --view` takes `--as` (or `RAPPORT_USER`) for `@me`.
9. A deal created with an unknown `pipeline_key` or `pipeline_id` is refused.
10. Timeline entries written by rapport (stage moves, won, lost) cannot be
    edited through the command line or MCP.
11. An archived deal cannot be moved, won, lost or reopened until restored,
    by any route including an import; reopening an open deal is refused.
12. A number too large to store in a number field is refused.
13. List pages no longer scroll sideways when the row of view tabs is wider
    than the window.
14. Every command prints its own usage for `--help` and exits 0.
15. Sign-in returns only to a page that was asked for, never to a background
    fragment; a sign-in request whose fields are not text is turned away instead of
    failing; `pack install --primary` never promotes a pipeline another pack
    owns.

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
