# rapport MCP Server

`bin/rapport mcp` runs a local stdio [Model Context Protocol](https://modelcontextprotocol.io) server backed by the same `Rapport::Records` and ActiveRecord model rules as the web UI and CLI.

## Starting the server

```bash
bin/rapport mcp [--as <email>] [--agent <name>] [--read-only]
```

- `--as <email>` (or `RAPPORT_USER`): the active team member whose account writes are attributed to. The user must exist and be active, or the server exits with code `3` before serving.
- `--agent <name>`: optional agent label stored on activities and deal timeline entries (rendered as `<Agent> · <Member>`). When omitted, the server uses the MCP client name from `initialize`, or `agent` if the client does not send one.
- `--read-only`: disables every write tool. Write tools are omitted from `tools/list`, and calling one returns an error.
- Without `--as` (and with `RAPPORT_USER` unset), the server starts in read-only mode and says so in its `initialize` instructions.

There are no API tokens or remote HTTP endpoints in v1; the server runs over stdio for a user who already has shell access to the install. `stdout` carries only JSON-RPC protocol frames; logs go to the Rails log file or `stderr`.

## Exposed tools

Read-only tools (always registered):

- `search`: full-text FTS5 search across contacts, companies, deals, and activities (including custom field values and tags), bounded by `limit` (default 20, max 50).
- `list_records`: list records of one type (`contact`, `company`, `deal`, `task`, `activity`) with `limit` (default 50, max 200), `offset`, optional `view` (saved view key for contacts, companies, and deals; `@me` in a view means the acting member, and with none the result says it matched nothing), optional `pipeline` (a pipeline key, deals only), and optional `include_all` (includes archived records or completed tasks). Contacts, companies and deals carry `last_activity_at`: when a member last logged a call, note, meeting or message on the record (null if never), so a view such as `last_activity_at lt "@today-3"` finds records nobody has been in touch about.
- `get_record`: fetch a single record by `type` and `id`.
- `describe_fields`: inspect the active custom field definitions (key, label, type, select options, required flag, group) and configured pipeline stages. In `custom`, a `multi_select` value is a list of options, a `checkbox` a boolean, and a `currency` a number.

Write tools (registered only when `--as` / `RAPPORT_USER` is set and `--read-only` is not passed):

- `create_record`: create a contact, company, deal, task, or activity. Pass standard attributes in `fields`, custom field values in `custom`, and tag names in `tags`.
- `update_record`: update an existing record's `fields`, `custom` values, or `tags`.
- `move_deal_stage`: move an open deal to another stage in its own pipeline (the stage key is looked up there only) and log the move on its timeline. Its description lists the stages of each active pipeline, the main one first.
- `close_deal`: mark an open deal as `won` or `lost` (`lost` requires `reason`).
- `log_activity`: log a `note`, `call`, `meeting`, or `message` on a contact, company, or deal timeline.
- `complete_task`: mark an open task complete.

Tool descriptions and the `custom` object schema on `create_record` and `update_record` are built at server start from the installed custom field definitions, so an agent sees every field from the active industry pack. Deleting and archiving records are not exposed to agents in v1.

Invalid writes return `isError: true` with the model's validation messages (never a stack trace or file path), including unknown, non-settable, or retired field keys. Unknown record ids and unknown saved view keys return a not-found error.

To keep responses bounded, any single text field longer than 4,000 characters in an MCP response (such as long activity bodies or record notes) is truncated to 4,000 characters with `"truncated": true` beside it.

A single JSON-RPC request line over stdio is limited to 4 MB; a larger line causes the server to write an error to `stderr` and exit non-zero.

## Ruby path in GUI MCP clients

`bin/rapport` uses `#!/usr/bin/env ruby`. On macOS, a client started from a GUI or `launchd` often inherits a minimal `PATH` (`/usr/bin:/bin`) and finds the system Ruby 2.6 instead of Ruby 3.4. Point the client at the full Ruby 3.4 binary (or a small wrapper script that sets `PATH`):

```toml
[mcp_servers.rapport]
command = "/Users/you/.local/share/mise/installs/ruby/3.4.13/bin/ruby"
args = ["/path/to/rapport/bin/rapport", "mcp", "--as", "member@example.com", "--agent", "Codex"]

[mcp_servers.rapport.env]
RAPPORT_DATA = "/path/to/rapport-data"
```

## Connecting to Claude Code

Read-write (attributed to a team member, with a custom `RAPPORT_DATA` directory):

```bash
claude mcp add rapport \
  -e RAPPORT_DATA=/path/to/rapport-data \
  -- /path/to/rapport/bin/rapport mcp --as member@example.com --agent "Claude Code"
```

Read-only:

```bash
claude mcp add rapport-readonly \
  -e RAPPORT_DATA=/path/to/rapport-data \
  -- /path/to/rapport/bin/rapport mcp --read-only
```

## Connecting to Codex

Add an entry to `~/.codex/config.toml`:

```toml
[mcp_servers.rapport]
command = "/path/to/rapport/bin/rapport"
args = ["mcp", "--as", "member@example.com", "--agent", "Codex"]

[mcp_servers.rapport.env]
RAPPORT_DATA = "/path/to/rapport-data"
```

For read-only access in Codex, replace `args` with `["mcp", "--read-only"]`.
