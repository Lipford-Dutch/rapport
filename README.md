# rapport

rapport is a self-hosted, open-source web CRM for a small business: contacts,
companies, deals in a pipeline, activities and tasks, run on your own machine
with SQLite and nothing else to install. The core knows nothing about any trade; a pack of
plain files shapes it to one.

Documentation: <https://lipfordutch.com/rapport/docs/> (built from [docs/](docs/)).

![The deal board with the auto-dealer pack's invented sample store: the Road to the sale pipeline from Lead received onward, an owner filter, and each stage's deals with their values and owners](docs/assets/screens/auto-dealer-board.png)

## Industry packs

A pack is a folder of plain files that shapes the core to one line of work:
pipelines and their stages, custom fields, saved views, message templates and
sample data. It is YAML, Markdown and CSV only and never runs code. Part of the
general pack's `fields.yml`:

```yaml
contact:
- key: source
  label: Source
  type: select
  options: [ Referral, Website, Inbound, Outbound, Other ]
```

Two packs ship with rapport:

- `packs/general/`: a plain sales pipeline, installed by default.
- `packs/auto-dealer/`: a car-sales pipeline from lead to delivery (the board
  above), lead and trade fields, consent records, follow-up templates and an
  invented sample store. **It is built from published sources and has not been
  used by a dealership.** See its [README](packs/auto-dealer/README.md) and
  [SOURCES.md](packs/auto-dealer/SOURCES.md).

Choose a pack on the first-run screen, on the Packs page, or with
`bin/rapport pack install <name|dir> [--sample] [--primary]`. Writing your own:
[docs/PACKS.md](docs/PACKS.md).

## Quick start on localhost

Needs Ruby 3.4 (see `.ruby-version`) with the tools to build native gems. No
Node, no Redis, no database server.

On macOS, install the Xcode Command Line Tools (`xcode-select --install`) and
Ruby 3.4 with `mise` or `rbenv` (the system `/usr/bin/ruby` is 2.6 and will not
run rapport). With `mise`, enable `.ruby-version` reading once:
`mise settings add idiomatic_version_file_enable_tools ruby`, then `mise install`.

The first command asks GitHub which release is the latest and fetches that one.

```bash
git clone --branch "$(curl -fsSL -o /dev/null -w '%{url_effective}' https://github.com/Lipford-Dutch/rapport/releases/latest | sed -n 's|^.*/releases/tag/\(v[0-9][0-9.]*\)$|\1|p')" https://github.com/Lipford-Dutch/rapport.git
cd rapport
bin/setup      # installs gems, prepares the database, starts http://localhost:3000
```

The first visit asks for the owner account and offers the sample data. Later,
`bin/dev` starts the app. `RAPPORT_DATA` sets where the databases and uploads
live (default `storage/`), and "today" for due dates follows `RAPPORT_TIME_ZONE`,
then `TZ`, then your machine's time zone (falling back to UTC).

## Desktop app

For one computer, the desktop app for macOS (Apple silicon), Windows and
Linux runs rapport in its own window with nothing else to install, and can
also open a rapport server you run elsewhere. Download it from the
[latest release](https://github.com/Lipford-Dutch/rapport/releases/latest);
see [docs/DESKTOP.md](docs/DESKTOP.md).

## Quick start in Docker

In the same `rapport` folder, fetched as above:

```bash
cp .env.example .env     # then set SECRET_KEY_BASE (openssl rand -hex 64) and RAPPORT_HOSTS
docker compose up -d --build
```

The app listens on `127.0.0.1:3000` and expects HTTPS from a tunnel or proxy in
front of it. [docs/DEPLOY.md](docs/DEPLOY.md) goes from a clean machine to a
signed-in session over HTTPS through a Cloudflare Tunnel, with notes for Caddy
and nginx, updating, and backup and restore.

## Agents: CLI, MCP and the REST API

`bin/rapport` reads and writes the same records as the web UI, through the
same rules, so a script or an agent with a shell can work the CRM:

```bash
bin/rapport contacts list --json
bin/rapport deals create --as you@example.com --set name="Renewal" --set contact_id=3
bin/rapport search renewal
bin/rapport pack install packs/auto-dealer --primary
```

`bin/rapport help` lists every command; packs are managed as in
[docs/PACKS.md](docs/PACKS.md).

`bin/rapport mcp` runs a local stdio [MCP](https://modelcontextprotocol.io)
server for agents such as Claude Code or Codex: search, list and read records,
and (when started `--as` a team member) create and update them, with every
write attributed to that member. See [docs/MCP.md](docs/MCP.md).

From another computer, an agent or script uses an API token a member makes
under **Settings**, **API & Agents**: the same tools over HTTP at `/mcp`, a
[REST API](docs/API.md) at `/api/v1`, signed outgoing and incoming webhooks,
and `bin/rapport login` to point the command line at a server. Whatever a
token writes is recorded as its member's.

## Status

v1 is feature-complete: every feature marked v1 in
[docs/PLAN.md](docs/PLAN.md) §3 passes `scripts/accept.sh` on Linux and macOS.
The latest release is 0.5.5 (2026-12-31; the first was 0.1.0), and
[CHANGELOG.md](CHANGELOG.md) lists what each release contains and what is on
`main` since. It is new and no team has
used it for real work yet, so expect bugs and keep backups. The auto-dealer pack is
built from published sources and untested with a dealership. Not in v1:
sending email or SMS, a hosted service, mobile apps. New to Rails? Start with
[docs/RAILS.md](docs/RAILS.md).

## Licence

MIT. See [LICENSE](LICENSE).
