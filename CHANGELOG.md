# Changelog

## Unreleased

Owner-only permanent typed erase (#88): workspace owners can permanently erase
a contact, company or deal from **Erase permanently…** in the record's **...**
menu (while **Archive** stays the default for all members). A dedicated
confirmation page lists what will be unlinked (deals for a contact; contacts
and deals for a company — never silently destroyed) and what will be
permanently deleted (timeline entries, tasks, follow-up schedules, tags,
connected-app links and files/pictures), and requires typing `DELETE <name>`
before submitting (`RecordErase`). Search drops the erased record and its
deleted activities and tasks, reindexes unlinked children, purges orphaned
Active Storage blobs after commit, and emits a minimal non-PII `contact.erased`,
`company.erased` or `deal.erased` event. Regular members never see the action
and receive `403 Forbidden`; no REST API or MCP endpoint is exposed. Local CLI
owners can also run
`bin/rapport contacts|companies|deals erase <id> --confirm "DELETE <name>" --as <owner-email>`.

Search now finds open and completed tasks by title in the app, CLI, REST API
and MCP. Results open the linked record or Today for standalone tasks.

New saved views are private by default. Choose **Save for everyone** to share
a view with the team. Existing views and pack views stay shared. Creators and
owners can manage team views. Only the creator can access a private view.

Connected apps (Link v1, #86): an owner pairs rapport with another
self-hosted app that speaks Link v1, under **Workspace**, **Connected apps**,
with a one-use code; nothing about another app shows until then. With Cairn,
a deal or company links to Cairn projects and cards and shows a delivery card
(status, *12 of 18 done · as of 3 min ago*) loaded after the page and cached
5 minutes; a won deal can **Start Cairn project**; and Cairn's milestones
land on the deal's timeline as system entries written by Cairn. Linked deals
send `deal.won` (value only when the owner opts in), `deal.lost`,
`deal.reopened` and `deal.stage_changed` back. Pushes are Standard Webhooks
signed and checked (timestamp window, constant-time signature over the raw
body, dedupe by `webhook-id`); outbound calls are origin-only, SSRF-checked
after DNS, pinned, proxy-free and never follow redirects; credentials are
digests or encrypted at rest. Restoring a backup now pauses every connection
too. The Link v1 schemas, fixtures and signing vectors are pinned in the
repository and checked by the tests. See docs/guide/connected-apps.md and
docs/reference/link-v1.md.

Merging duplicate contacts and companies (#88): from a contact's or company's
**...** menu, or from the note a new record shows when it looks like one
already here, merge it into the record to keep. A preview shows each field
side by side and what will move; nothing changes until the box is ticked.
In one transaction (`RecordMerge`) the kept record keeps its values, fills its
blanks from the duplicate and keeps the duplicate's differing values and notes
under a dated "Merged from" heading in its notes; deals, timeline entries,
tasks, follow-up schedules, files, tags, the picture and, for a company, its
contacts move to it; the duplicate is deleted; the timeline gets a system
entry; and one `contact.merged` or `company.merged` event is emitted. Search
drops the duplicate and finds the kept record by every merged email, phone
(by digits too) and tag, as a rebuild would. Also
`bin/rapport contacts|companies merge <id> --into <id> [--dry-run]`.

Set `RAPPORT_URL` to add absolute record links to API and MCP results, the
event feed and outgoing webhooks (#86). Restoring a backup now pauses outbound
webhooks unless you pass `--keep-connections`. Signing out also clears any
legacy session cookie signed by this install.

Bulk actions on lists (v0.3 slice 2, #88): tick rows on the Contacts,
Companies or Deals list, or every row on the page, and a bar above the table
adds or removes a tag, archives (after asking) or restores them, and for
deals changes the owner or moves them to a stage of the pipeline shown. Each
record goes through the same model rules as a single edit (`BulkEdit`), so a
closed or archived deal keeps its stage and is named in the note as skipped;
stage moves land on the timeline and in stage history. Up to 200 records at
once.

Phone numbers by their digits (#88): search on the web, `bin/rapport search`
and the MCP `search` tool finds a formatted number from its digits alone, so
`5551234567`, `555123` or `1234567` finds "(555) 123-4567" or
"+1 555-123-4567". Contact and company phones and Phone-type custom fields are
indexed in a new `keys` column of the search index; the migration recreates the
index empty and the first search (or `bin/rapport search --rebuild`) refills
it. Creating, editing, clearing, archiving, restoring and deleting a record
leave the index exactly as a rebuild would.

## 0.2.3 (2026-12-15)

Desktop app, AI-forward API/MCP/webhooks, pipeline foundations, and UX hardening:

1. **Desktop app (macOS, Windows & Linux):** Tauri v2 desktop wrapper bundling
   portable Ruby 3.4 and the Rails app, launching Puma directly on localhost,
   with automated signed/notarized macOS `.dmg`, Azure-signed Windows NSIS
   `.exe`, and Linux `.deb`/`.AppImage` release builds.
2. **DomainEvent outbox, webhooks & remote CLI (#85, #93):** Transactional
   `DomainEvent` outbox, HMAC-signed outbound webhooks with delivery retries,
   inbound webhook ingestion, and remote CLI support over HTTP API tokens.
3. **Timeline pagination & searchable pickers (#94):** Paginated record
   timelines and searchable contact/company combobox pickers.
4. **Pre-release P0 hardening & bug sweep (#81, #82, #89, #90):** Team account
   management polish, My Work default landing, mobile UX improvements, and
   edge-case fixes.

AI-forward connectivity P0 (M19–M21, #84):

1. **API & Agent tokens (M19):** `ApiToken` (`rap_` prefix + 256-bit random token shown once, SHA-256 digest at rest, `read_only`/`read_write` access levels, optional `agent_label` and expiration, 1-minute debounced `last_used_at`, automatic revocation on `User#deactivate!`), `TokenAuthentication` with configurable per-minute rate limiting, `bin/rapport token create|list|revoke`, **Settings → API & Agents** UI with copy-paste Claude Code, Codex, `.mcp.json`, CLI, and `curl` snippets, and zero-PII public discovery at `GET /llms.txt` and `GET /.well-known/rapport.json` (disableable via `RAPPORT_PUBLIC_DISCOVERY=false`).
2. **Remote Streamable HTTP MCP & tool parity (M20):** Stateless `POST/GET/DELETE /mcp` endpoint over the `mcp` gem's `StreamableHTTPTransport` with per-request server construction and JSON-RPC 2.0 pre-transport error frames (keeping `bin/rapport mcp` stdio first-class); full v0.2.2+v0.3 tool parity (`describe_schema`, `get_today`, `get_report`, `render_template`, `start_schedule`, `stop_schedule_run`, `advance_deal`, `reopen_deal`, `reopen_task`, `reschedule_task`, `archive_record`/`restore_record`, `pin_activity`, `delete_activity`, `upsert_record`), MCP Resources (`rapport://schema`, `rapport://today`, `rapport://records/{type}/{id}`, `rapport://templates/{key}`), MCP Prompts (`daily_briefing`, `draft_followup`, `prep_for_call`), structured error payloads, and consistent `{ data, pagination, notes }` list responses.
3. **REST/JSON HTTP API v1, OpenAPI 3.1 & `skill.md` (M21):** `/api/v1` with RFC 9457 `application/problem+json` errors, opaque Base64 cursor pagination, canonicalized `Idempotency-Key` replay/conflict detection, full resource endpoints (including rolled-up company timeline, deal stage history, multipart file upload/sandboxed download, and 100-op `bulk` with optional `atomic: true`), dynamic `GET /api/v1/openapi.json` (OpenAPI 3.1), and dynamic `GET /api/v1/skill.md`.

Pipeline foundations and duplicate protection (#83):

1. **Expected close is built in:** a date on every deal (form, inline edit,
   list, sort, filters, grouping, CSV, CLI and MCP) with a forecast by month on
   Reports. The general pack's custom field of that name is migrated, with its
   values and the views that use it.
2. **Stage history:** every stage a deal enters is recorded with who moved it,
   when, and by which agent. Reports shows conversion and average stay per
   stage, unaffected by renaming one.
3. **Pipelines page (owners):** add, rename, reorder, hide and weigh stages in
   the app, in place of the forms on Packs. Installing a pack again never
   changes a stage that is already there; it only adds the missing ones.
4. **Honest forecasts:** both packs ship probabilities and rotting limits for
   new pipelines (`general` 1.2.0, `auto-dealer` 1.3.0). With none set, Reports
   links to the stage editor instead of repeating the open total.
5. **Fewer duplicates:** an import without a matching `external_id` matches
   contacts by email and companies by website domain or name, and adding one by
   hand that is already here says so without getting in the way.

## 0.2.2 (2026-12-08)

Sticky CRM workflows, Today command center, task schedules, templates, reports,
and richer custom fields (M14–M18, PRs #76–#80):

1. **Activities & tasks ergonomics + `.ics` feed (M14, #76):** Edit and delete
   own non-system activities, pin up to 3 notes per record, unified Company
   activity roll-up (rolling up linked Contact and Deal activities with a
   toggle), full Task editing and 1-click snooze/reschedule (`Tomorrow` /
   `Next week`), and a private tokenized `.ics` calendar feed per user.
2. **Today command center & deal rotting (M15, #79):** Upgraded `/attention`
   into **Today** with pipeline/won/task/rotting summary tiles, rotting-deals
   queue, taskless-deals queue, and a recent team activity stream; optional
   `rotting_days` per stage (pack- or owner-configurable) with amber `Idle` and
   red `Rotting` badges across board cards, deal lists, and deal headers.
3. **Interactive message templates (M16, #78):** Full CRUD and archiving on
   `/templates`, safe plain-text merge variables (`{{contact.*}}`,
   `{{company.*}}`, `{{deal.*}}`, `{{user.*}}`), and a **"Use template"**
   picker inside the activity composer with Insert, Copy, `mailto:`, and `sms:`.
4. **Follow-up task schedules (M17, #80):** Trade-free `TaskSchedule` and
   `ScheduleRun` models, `/schedules` management, start/stop controls on Deals
   and Contacts, automatic `on_won`/`on_lost` triggers, template badges on
   scheduled tasks, `schedules.yml` support across pack validation/install/export,
   and `unsold`/`sold` schedules shipped in the `auto-dealer` pack (`v1.2.0`).
5. **Reports & richer custom field types (M18, #77):** Lightweight `/reports`
   page with pure SQL + inline SVG/CSS charts (pipeline funnel, weighted
   forecast via optional stage `probability`, Won vs. Lost by month, lost
   reasons, team activity volume) and seven new custom field types (`textarea`,
   `currency`, `url`, `email`, `phone`, `checkbox`, `multi_select`) wired across
   web, views, CSV, packs, CLI, and MCP.

## 0.2.1 (2026-12-08)

Visual modernization, live-usage fixes, and pack-format enhancements (M9–M13,
PRs #71–#75):

1. **Visual foundation (M9, #71):** Architectural Mineral & Prussian Ink palette
   in light and dark mode with elevation tokens (`--shadow-xs` to `--shadow-lg`),
   4-tier button hierarchy, sticky `240px` scrollable sidebar with app version
   under the `rapport` wordmark (removing the confusing pack version from the
   footer), elevated menus with click-outside/`Esc` dismissal, upgraded search
   palette, and framed sign-in/setup card.
2. **Tables, toolbars & dates (M10, #72):** Full-row clickable tables across
   Contacts, Companies, Deals, Needs attention, and linked tables; quiet
   secondary links and clean scheme-stripped website labels; Import/Export CSV
   grouped into a compact `⋯` More menu; web dates now respect the configured
   and browser time zone, always show the year (`Dec 8, 2026`), and default to
   12-hour time (`Dec 8, 2026 · 2:29 AM`).
3. **Saved views & `last_activity_at` (M11, #74):** Delete and duplicate saved
   views, collapsible record-type-grouped Saved views in the sidebar with `+`
   and per-view menus, compact `Views ▾` index dropdown, `last_activity_at`
   tracking on contacts/companies/deals, relative date offsets (`@today-3`,
   `@today+7`), and `group_by` view headers with counts and deal value totals.
4. **Photos, logos & file attachments (M12, #73):** Authenticated Active
   Storage contact photos and company logos (PNG/JPEG/WebP, SVG refused,
   dark-mode-safe `--surface-logo` tile, live preview + header popover), fixed
   punctuation-stripped monogram fallback (`Alder & Pine Studio` → `AP`), and
   general business file attachments on Contacts, Companies, and Deals.
5. **Workspace, stage bar, deal board & hidden stages (M13, #75):** Wider
   `348px` detail rail with collapsible custom field groups and compact empty
   notes; upgraded deal stage bar with auto-submit dropdown; optional
   `hidden: true` pipeline stages; elevated activity composer and compact system
   timeline lines; full-height Deal Board columns with collapsible empty stages,
   full-card clicks, owner avatars, and "No next task" hints; 2-column Packs
   catalog grid.

## 0.1.2 (2026-12-05)

Fixes from the second sceptical review of 0.1.1 on macOS (issues #45 to #58,
labelled `skeptic`) and maintainer decisions from that review.

Behaviour changes:

1. Running-server check for `restore` now follows the data folder via an
   exclusive `flock` on `server.lock` inside `RAPPORT_DATA`, replacing the
   checkout pid-file check. A server on one data folder no longer blocks a
   restore into another, and a crashed server releases the lock automatically.
   The restore holds the lock itself while it replaces the data.
2. When `RAPPORT_TIME_ZONE` and `TZ` are unset, "today" now defaults to the
   machine's time zone (from `/etc/localtime`), falling back to UTC. Docker
   containers run in UTC and still need `RAPPORT_TIME_ZONE`.
3. Text length limits enforced across models and packs: 200 characters for
   names, titles, keys, labels and other one-line fields (64 for tags);
   100,000 characters for notes, activity bodies, template bodies and custom
   text fields. The limits apply when a field is written: a record that
   already holds a longer value can still be archived, moved and edited
   elsewhere.
4. Imports now count matching rows that change nothing as `unchanged` instead
   of `updated` (CLI import, `--dry-run`, and the web preview and done pages),
   including deal rows whose status, lost reason and closing date already match.
5. A missing `--as` / `RAPPORT_USER` on a write command now exits 2 (usage),
   while an unknown or deactivated member stays 3 (not found). `pack export`
   refusing a non-empty folder now exits 1.

Bug fixes:

6. `scripts/accept.sh` now runs both `bin/rails test` and `test:system` with
   `TMPDIR=/tmp` when `TMPDIR` is long, and stops its production server cleanly
   under Bash 3.2 without leaking a process.
7. Deal `value` is bounded to `decimal(14, 2)` and refuses infinite, `NaN` and
   oversized values on every surface.
8. Non-finite JSON numbers (`1e400`, `-1e400`, `NaN`) in number custom fields
   are refused before JSON encoding can turn them into null, leaving stored
   values unchanged; `-9223372036854775808` is accepted.
9. A nonexistent `company_id` on contacts or deals (`99999`, `-1`, `abc`) is a
   "Company must exist" validation error on create and update; blank still
   clears it.
10. Record CLI commands print one sentence without a `NameError` backtrace when
    Rails fails to boot.
11. CLI commands that need the database refuse an unprepared data folder with
    one sentence and leave no database file behind; `restore` treats a
    schema-less SQLite file as empty.
12. Every MCP tool rejects unknown arguments with `isError: true` naming the
    argument; an MCP request line over 4 MB prints the reason on stderr and
    exits non-zero.
13. Tasks require their subject to exist whenever a subject type or id is given.
14. Dot-files (`.DS_Store`, `._*`) in a pack's `templates/` and `sample/` are
    ignored on load, validate, install and export, and a folder holding only
    dot-files is treated as empty by `pack export`.
15. Tag names are NFC-normalized before comparison and storage on every surface
    including import.
16. Other fixes: `bin/setup` checks the Ruby version first; `--help` after
    valueless flags prints usage and exits 0; `pack install --primary` prints a
    note when another pack owns the pipeline; `deals create` requires
    whole-number `pipeline_id`/`stage_id` and names unknown stages; backup
    reports read-only data folders accurately, `restore -` names standard input
    in errors, and AppleDouble (`._*`) archive members suggest
    `COPYFILE_DISABLE=1 tar`; stale CSRF tokens while signed in redirect back
    with a message; abandoned import uploads are swept on import page visits
    and at sign-in; docs updated for macOS Ruby, GUI MCP clients, cron `PATH=`,
    per-account sign-in limits and `updating.md --force`.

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
