# Command line

`bin/rapport` is rapport's command line. It reads and writes the same records
as the web app, through the same rules, so a script or an AI agent with a
shell can work the CRM. It is also how whoever looks after the computer adds
accounts, installs packs and takes backups.

It works on the data directly, with no sign-in: anyone who can run it has
full control, so keep that computer's accounts to the people who should.

From the rapport folder:

```sh
bin/rapport help
```

With Docker, run each command inside the container:

```sh
docker compose exec rapport bin/rapport help
```

It uses `RAPPORT_DATA` if set (see [Settings](settings.md)). Each command
prints its own usage with `--help`.

## Exit codes

| Code | Means |
|---|---|
| 0 | It worked. |
| 1 | It failed, for example a restore that would replace data without `--force`. |
| 2 | The command was typed wrong: an unknown option or a missing argument (including a missing `--as` / `RAPPORT_USER` on a write). |
| 3 | Something named was not found: a record id, a file, a saved view key, or an unknown or deactivated member. |
| 4 | The input was refused: a record that does not validate, a bad pack, a damaged backup, an import row that failed. |

## Acting as a member

Commands that change records take `--as <email>`, or read the
`RAPPORT_USER` environment variable. The change is recorded as that member's,
and `@me` in a saved view means them. `--agent <name>` adds an agent's name to
the timeline entries it writes, shown beside the member's.

```sh
export RAPPORT_USER=you@example.com
bin/rapport deals move 12 --stage proposal --agent "Follow-up script"
```

## Records

The same subcommands work for `contacts`, `companies`, `deals`, `tasks` and
`activities`:

```sh
bin/rapport contacts list [--json] [--all] [--view KEY] [--limit N] [--offset N]
bin/rapport contacts show <id> [--json]
bin/rapport contacts create [--as EMAIL] [--set key=value ...] [--json-input] [--json]
bin/rapport contacts update <id> [--as EMAIL] [--set key=value ...] [--json-input] [--json]
```

- `list` shows active records; `--all` adds archived ones (and, for tasks,
  done ones). `--view` uses a saved view's filters and sort. `--json` prints
  JSON instead of tab-separated lines.
- `create` and `update` take fields as `--set key=value`, a custom field as
  `--set custom.<key>=value`, and tags as `--set tags=vip,new` (this replaces
  the record's tags). `--json-input` reads one JSON object from standard input
  instead.
- Every value is checked as the web form checks it. A record that does not
  validate is refused with the reason (exit code 4).

```sh
bin/rapport contacts create --set first_name=Ana --set last_name=Ruiz --set custom.source=Website
echo '{"name":"Kitchen refit","contact_id":5,"value":"4200"}' | bin/rapport deals create --json-input
```

A new deal without a stage starts in the main pipeline's first stage.
`--set expected_close_on=2026-06-30` sets the day it should close.

### deals

```sh
bin/rapport deals list [--pipeline KEY] [--view KEY] [--as EMAIL]
bin/rapport deals move <id> --stage <key> [--as EMAIL] [--agent NAME]
bin/rapport deals win <id> [--as EMAIL] [--agent NAME]
bin/rapport deals lose <id> --reason <text> [--as EMAIL] [--agent NAME]
```

`list` shows open, won and lost deals; `--pipeline` keeps to one pipeline.
`move` takes a stage key of the deal's own pipeline. Each move, win and loss
is written to the deal's timeline.

### tasks and activities

```sh
bin/rapport tasks complete <id> [--as EMAIL]
bin/rapport activities list [--subject-type TYPE] [--subject-id ID]
bin/rapport activities create --set subject_type=Contact --set subject_id=1 --set kind=call --set body="Left a message"
```

An activity's `kind` is `note`, `call`, `meeting` or `message`.

## search

```sh
bin/rapport search <words> [--json] [--limit N]
bin/rapport search --rebuild
```

Searches contacts, companies, deals and activities, best match first, as the
[search box](../guide/search.md) does. Archived records are included and
marked. `--rebuild` fills the search index again from the records.

## import and export

```sh
bin/rapport import <contacts|companies|deals> <file.csv> [--map <file>] [--dry-run]
bin/rapport export <contacts|companies|deals|tasks> [--csv|--json] [--all]
bin/rapport export <contacts|companies|deals> --view <key> [--as <email>] [--csv|--json]
```

See [Import and export](../guide/import-export.md) and the
[CSV reference](../IMPORT.md).

## user

```sh
bin/rapport user add --name <name> --email <email> [--role owner|member]
bin/rapport user list [--json]
bin/rapport user passwd <email>
```

Passwords are read from a prompt or standard input, never from the command
line. See [Members and roles](../guide/members.md).

## pack

```sh
bin/rapport pack list
bin/rapport pack validate <dir>
bin/rapport pack install <dir> [--sample] [--primary] [--force]
bin/rapport pack export <dir> [--force] [--name <name>]
```

See [Installing a pack](../packs/installing.md) and the
[pack format reference](../PACKS.md).

## backup and restore

```sh
bin/rapport backup <file.tar.gz> [--force]
bin/rapport restore <file.tar.gz> [--force]
bin/rapport restore - [--force]
```

See [Backup and restore](../getting-started/backup.md).

## mcp

```sh
bin/rapport mcp [--as EMAIL] [--agent NAME] [--read-only]
```

Runs the MCP server for AI agents. See [MCP](../MCP.md).

## version

```sh
bin/rapport version
```

Prints the version, such as `rapport 0.1.2`.
