# rapport REST API v1

rapport ships a JSON HTTP API under `/api/v1`, authenticated with personal `ApiToken` bearer credentials and backed by the same `Rapport::Records` and ActiveRecord model rules as the web UI, CLI, and MCP server.

## Record links

When the server sets `RAPPORT_URL`, records and search results include an
absolute `url` for the browser. Task records link to their edit page. Task search
hits include `due_on`, `done`, and a `path` to the parent record or `/today`
for a standalone task. Attached tasks include `subject_name`. Activities link
to their parent timeline. Event feed rows and outbound event webhooks carry
the subject link at the top level. Without this setting, the field is absent.
Links require the usual browser sign-in.

The token user can list, inspect and apply team views and their own private
views. The same scope applies to schema and skill responses.

## Authentication & tokens

Create a personal token in the web UI under **Settings → API & Agents** (`/settings/api`) or from the CLI:

```bash
bin/rapport token create --user member@example.com --name "Sync Script" --agent "SyncBot"
bin/rapport token list --user member@example.com
bin/rapport token revoke <id>
```

Tokens carry the `rap_` prefix + 256 bits of random hex and are shown only once on creation; only the SHA-256 digest is stored at rest. Send the token on every request:

```bash
curl -H "Authorization: Bearer rap_YOUR_TOKEN" https://crm.example.com/api/v1/me
```

- Every active member can create unlimited personal tokens (`read_only` or `read_write`, optional `agent_label` and expiration).
- Owners can view and revoke any token across the workspace.
- Deactivating a user automatically revokes all of their active tokens.
- Requests are rate-limited (default 300/min per member across all of that member's tokens, configurable via `RAPPORT_API_RATE_LIMIT`).
- JSON request bodies on `/api/v1` and `/mcp` are limited to 1 MiB (rejected on `Content-Length` with `413` before parsing; file uploads keep their own 25 MB per-file limit).

## Public discovery & dynamic documentation

- `GET /llms.txt` and `GET /.well-known/rapport.json` publish zero-PII endpoint discovery (set `RAPPORT_PUBLIC_DISCOVERY=false` to return `404`).
- `GET /api/v1/openapi.json` (authenticated) serves a dynamic OpenAPI 3.1.0 specification reflecting the instance's installed custom fields and pipelines.
- `GET /api/v1/skill.md` (authenticated) serves a dynamic Markdown skill guide tailored to the instance's installed pack, pipelines, stages, custom fields, templates, schedules, and saved views.

## Errors, pagination & idempotency

- **Errors**: Every `/api/v1/*` error — including unknown paths or methods (`404`), malformed JSON (`400`), oversized request bodies (`413`), malformed cursors or validation failures (`422`), concurrent idempotency conflicts (`409`), and rate limits (`429`) — returns RFC 9457 `application/problem+json` with `type`, `title`, `status`, `detail`, `instance`, and optional `errors`.
- **Pagination**: List endpoints (and `/api/v1/companies/:id/timeline`) return `{ data, pagination: { limit, next_cursor, has_more }, notes }` using opaque Base64 **keyset** cursors (`?limit=50&cursor=<token>`). Keyset cursors never skip or repeat records when an item is archived, merged, or erased between pages, including under saved-view sorts. Legacy offset cursors remain accepted for one release.
- **Idempotency**: Pass `Idempotency-Key: <unique-key>` on any mutating request (`POST`, `PATCH`, `PUT`, `DELETE`). The key is reserved before the action runs: a second concurrent request with the same key and body receives `409` (`application/problem+json`) while the first is in progress. Once the first finishes, replays return the stored response with `Idempotency-Replayed: true`. Request JSON bodies are canonicalized before fingerprinting; reusing a key with a different method, path, or payload returns `422`.
- **Events feed (`GET /api/v1/events`)**: Returns `{ epoch, data, pagination: { limit, next_since_id, has_more } }`. When a page is empty, `next_since_id` echoes the `since_id` you passed (or `0` when omitted), never `null`. `epoch` (also exposed at `GET /api/v1/me` under `instance.events_epoch`) changes whenever the database is restored from backup. Poll clients should store `epoch` alongside `since_id`; if `epoch` changes, discard the old `since_id` (reset to `0` or re-sync state from list endpoints) because event IDs may have rewound.

## Endpoints

- `GET /api/v1/me`, `GET /api/v1/schema`, `GET /api/v1/openapi.json`, `GET /api/v1/skill.md`
- `GET|POST /api/v1/contacts`, `POST /api/v1/contacts/upsert`, `GET|PATCH /api/v1/contacts/:id`, `POST /api/v1/contacts/:id/archive|restore`
- `GET|POST /api/v1/companies`, `POST /api/v1/companies/upsert`, `GET|PATCH /api/v1/companies/:id`, `POST /api/v1/companies/:id/archive|restore`, `GET /api/v1/companies/:id/timeline`
- `GET|POST /api/v1/deals`, `POST /api/v1/deals/upsert`, `GET|PATCH /api/v1/deals/:id`, `POST /api/v1/deals/:id/archive|restore|move|advance|win|lose|reopen`, `GET /api/v1/deals/:id/stage_changes`
- `GET|POST /api/v1/tasks`, `GET|PATCH /api/v1/tasks/:id`, `POST /api/v1/tasks/:id/complete|reopen|reschedule`
- `GET|POST /api/v1/activities`, `GET|PATCH|DELETE /api/v1/activities/:id`, `POST /api/v1/activities/:id/pin|unpin`
- `GET /api/v1/search?q=...`, `GET /api/v1/today?scope=mine|team`, `GET /api/v1/reports/summary?pipeline=...&range=90d`
- `GET /api/v1/saved_views`, `GET /api/v1/saved_views/:id`
- `GET /api/v1/templates`, `GET /api/v1/templates/:id`, `POST /api/v1/templates/:id/render`
- `GET /api/v1/schedules`, `GET /api/v1/schedules/:id`, `POST /api/v1/schedules/:id/start`, `POST /api/v1/schedule_runs/:id/stop`
- `GET|POST /api/v1/{contacts|companies|deals}/:id/files`, `GET|DELETE /api/v1/{contacts|companies|deals}/:id/files/:file_id`
- `POST /api/v1/bulk` (up to 100 operations per request, optional `atomic: true`)
- `GET /api/v1/events?since_id=&types=&limit=` (append-only `DomainEvent` cursor pull feed; supports comma-separated event types and wildcards like `deal.*`)

## Outbound webhooks (`/webhooks`)

Workspace owners can manage outbound webhooks under **Workspace → Webhooks** (`/webhooks`), with delivery history, **Test Ping**, and **Replay**.

- Events are emitted in `after_commit` for core CRM mutations (`contact.*`, `company.*`, `deal.*`, `task.*`, `activity.*`; a merge emits one `contact.merged` or `company.merged` on the kept record, with the deleted record's snapshot under `merged`; an owner-only permanent erase emits one minimal non-PII `contact.erased`, `company.erased` or `deal.erased` event with only `id`, `record_type` and `erased_by_id`) plus a daily recurring job (`DailyDomainEventsJob`) that emits deduplicated `deal.rotting` and `task.due` events and prunes old events (default 30-day retention via `RAPPORT_EVENT_RETENTION_DAYS`).
- Deliveries run on Solid Queue (`DeliverWebhookJob`) with exponential backoff retries (5 attempts) and a 4 KB response cap.
- Every outbound delivery is signed with both **Standard Webhooks** headers (`webhook-id`, `webhook-timestamp`, `webhook-signature: v1,<base64-HMAC-SHA256>`) and `X-Rapport-Signature-256: sha256=<hex>` (`X-Rapport-Timestamp`, `X-Rapport-Event`, `X-Rapport-Delivery`).
- Target URLs pass a strict SSRF + DNS-pinning guard rejecting loopback, private, link-local, and cloud metadata IP ranges with proxies and redirects disabled. Set `RAPPORT_ALLOW_LOCAL_WEBHOOKS=1` only for local testing.

## Inbound lead webhooks (`POST /hooks/in/:token`)

Workspace owners can create inbound lead capture endpoints under **Workspace → Webhooks → Inbound webhooks** (`/inbound_webhooks`).

- Accepts `application/json` or `application/x-www-form-urlencoded` payloads (up to 256 KB, rate-limited via `RAPPORT_INBOUND_WEBHOOK_RATE_LIMIT`, default 60/min).
- Upserts the contact (and optional company), applies configured default tags, and optionally creates a deal (in the configured default owner/pipeline/stage) and logs an activity note.
- Optionally requires HMAC-SHA256 verification via `X-Rapport-Signature-256` or `X-Hub-Signature-256`.
