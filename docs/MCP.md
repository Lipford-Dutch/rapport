# rapport MCP Server

rapport exposes a [Model Context Protocol](https://modelcontextprotocol.io) server backed by the same `Rapport::Records` and ActiveRecord model rules as the web UI, CLI, and REST API. It supports two first-class transports:

- **Remote Streamable HTTP (`POST /mcp`)**: stateless HTTP MCP authenticated with a personal `Authorization: Bearer rap_<token>` header, ready for deployed servers, Claude Code, Codex, and custom agents. Each request builds a fresh server so custom field schemas, pipelines, templates, and schedules are never stale.
- **Local stdio (`bin/rapport mcp`)**: runs locally over stdin/stdout for users with shell access to the install.

Set `RAPPORT_URL` in the server or local stdio process to include absolute
browser links in record and search results. For example, `https://crm.example.com`
adds a `url` like `https://crm.example.com/contacts/201`. Omit the setting to
keep results unchanged.

Task search results include the due date, completion status and a path to
the parent record or `/today`. The schema and record lists expose team views
and the acting member’s private views. Without an acting member, only team
views are available.

## Connecting over Streamable HTTP (`/mcp`)

Create a personal API token under **Settings → API & Agents** (`/settings/api`) or via `bin/rapport token create --user <email> --name "<label>"`.

### Claude Code

```bash
claude mcp add --transport http rapport https://crm.example.com/mcp \
  --header "Authorization: Bearer rap_YOUR_TOKEN"
```

### Codex

```bash
export RAPPORT_TOKEN="rap_YOUR_TOKEN"
codex mcp add rapport --url https://crm.example.com/mcp --bearer-token-env-var RAPPORT_TOKEN
```

### `.mcp.json`

```json
{
  "mcpServers": {
    "rapport": {
      "type": "http",
      "url": "https://crm.example.com/mcp",
      "headers": {
        "Authorization": "Bearer rap_YOUR_TOKEN"
      }
    }
  }
}
```

Pre-transport authentication (`401`), authorization (`403`), payload-size (`413`, 1 MiB limit), and per-member rate-limit (`429`) errors return valid JSON-RPC 2.0 error frames. Read-only tokens (`access_level: "read_only"`) omit every write tool from `tools/list` and refuse write calls.

## Starting the local stdio server

```bash
bin/rapport mcp [--as <email>] [--agent <name>] [--read-only]
```

- `--as <email>` (or `RAPPORT_USER`): the active team member whose account writes are attributed to. The user must exist and be active, or the server exits with code `3` before serving.
- `--agent <name>`: optional agent label stored on activities and deal timeline entries (rendered as `<Agent> · <Member>`). When omitted, the server uses the MCP client name from `initialize`, or `agent` if the client does not send one.
- `--read-only`: disables every write tool. Write tools are omitted from `tools/list`, and calling one returns an error.
- Without `--as` (and with `RAPPORT_USER` unset), the server starts in read-only mode and says so in its `initialize` instructions.

`stdout` carries only JSON-RPC protocol frames; logs go to the Rails log file or `stderr`.

The stdio server works on the local data folder, so after `bin/rapport login`
it refuses to start (exit code `2`) unless run with `RAPPORT_LOCAL=1`; to work
on a server from an agent, use its `/mcp` endpoint instead. While it runs it
holds the data folder's lock shared, as the web app does: `bin/rapport restore`
refuses and names it, since the server would go on writing to the database
file the restore replaced. It will not start while a restore is in progress
(exit code `1`).

## Exposed tools

### Read-only tools (always registered)

- `search`: full-text FTS5 search across contacts, companies, deals, activities, and task titles (including completed tasks), bounded by `limit` (default 20, max 50).
- `list_records`: list records of one type (`contact`, `company`, `deal`, `task`, `activity`) returning a consistent `{ data, pagination, notes }` envelope, bounded by `limit` (default 50, max 200) and `offset`, with optional `view`, `pipeline` (deals only), `subject_type`/`subject_id` (activities), and `include_all`.
- `get_record`: fetch a single record by `type` and `id` (for deals, also includes `stage_changes` history).
- `describe_fields`: inspect the active custom field definitions, configured pipeline stages, and the active `members` an `owner_id` may name. Contacts and companies take an optional `owner_id` in `fields` (none unless given); deals and tasks always have one.
- `describe_schema`: inspect the full workspace schema — custom fields grouped by record type, pipelines and stages (with `probability`, `rotting_days`, and `hidden`), saved views, active users, message templates, follow-up schedules, and installed packs.
- `get_today`: fetch the Today command center snapshot (`scope: "mine"` or `"team"`): overdue and due-today tasks, rotting deals, taskless open deals, and summary totals.
- `get_report`: fetch the pipeline report summary (`pipeline`, `range`: `30d`, `90d`, `12m`, or `all`): open pipeline by stage, weighted forecast by expected close month, stage conversion and stay times, won/lost by month, lost reasons, and member activity.
- `render_template`: render a message template (`template` key or id) with merge variables filled in for a contact, company, or deal. The result has `unfilled`: each variable left empty or unknown, and each `[fill-in]`, with its reason (`empty`, `unknown`, `fill_in`).

### Write tools (registered only with read-write access)

- `create_record`: create a contact, company, deal, task, or activity (`fields`, `custom`, `tags`).
- `update_record`: update an existing record's `fields`, `custom` values, or `tags`.
- `upsert_record`: create or update a contact, company, or deal by matching `external_id` (or contact `email`, or company `website`/`name`).
- `archive_record`: archive a contact, company, or deal.
- `restore_record`: restore an archived contact, company, or deal.
- `move_deal_stage`: move an open deal to another stage in its own pipeline and log the move on its timeline.
- `advance_deal`: advance an open deal to the next visible stage in its pipeline.
- `close_deal`: mark an open deal as `won` or `lost` (`lost` requires `reason`).
- `reopen_deal`: reopen a won or lost deal back to open status.
- `log_activity`: log a `note`, `call`, `meeting`, or `message` on a contact, company, or deal timeline.
- `pin_activity`: pin or unpin a member-written activity (`pinned: true|false`, up to 3 pinned per record).
- `delete_activity`: delete a member-written activity (authors can delete their own; owners can delete any; system entries cannot be deleted).
- `complete_task`: mark an open task complete.
- `reopen_task`: reopen a completed task.
- `reschedule_task`: reschedule a task's due date using `YYYY-MM-DD` or a preset (`tomorrow`, `next_week`).
- `start_schedule`: start a follow-up task schedule on a deal or contact, creating one task per step.
- `stop_schedule_run`: stop a running follow-up schedule run and remove its remaining open tasks.

## MCP Resources & Prompts

Static resources and URI templates:

- `rapport://schema` — full workspace schema JSON.
- `rapport://today` — Today command center snapshot JSON.
- `rapport://records/{type}/{id}` — single CRM record JSON.
- `rapport://templates/{key}` — raw message template JSON.

Prompts:

- `daily_briefing` — daily CRM briefing from Today (`scope`: `mine` or `team`).
- `draft_followup` — personalized follow-up draft for a record (`subject_type`, `subject_id`, optional `template_key`, `goal`).
- `prep_for_call` — call-prep brief with record facts, recent timeline, and open tasks (`subject_type`, `subject_id`).

## Error handling & response bounds

Invalid writes return `isError: true` with a structured JSON payload (`{ "error": { "code", "message", "details" } }`) containing the model's validation messages (never a stack trace or file path).

To keep responses bounded, any single text field longer than 4,000 characters in an MCP response is truncated to 4,000 characters with `"truncated": true` beside it. A single JSON-RPC request line over stdio is limited to 4 MB.

## Ruby path in GUI stdio MCP clients

`bin/rapport` uses `#!/usr/bin/env ruby`. On macOS, a client started from a GUI or `launchd` often inherits a minimal `PATH` (`/usr/bin:/bin`) and finds the system Ruby 2.6 instead of Ruby 3.4. Point the client at the full Ruby 3.4 binary (or connect over Streamable HTTP `/mcp` instead):

```toml
[mcp_servers.rapport]
command = "/Users/you/.local/share/mise/installs/ruby/3.4.13/bin/ruby"
args = ["/path/to/rapport/bin/rapport", "mcp", "--as", "member@example.com", "--agent", "Codex"]

[mcp_servers.rapport.env]
RAPPORT_DATA = "/path/to/rapport-data"
```
