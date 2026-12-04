# rapport

rapport is a self-hosted, open-source web CRM for a small business: contacts,
companies, deals in a pipeline, activities and tasks, run on your own machine
with one SQLite database. The core knows nothing about any trade; a pack of
plain files shapes it to one.

<!-- M8 rebase round: screenshot (docs/images/, 1400x900, general pack sample data) goes here. -->

## Packs

A pack is a folder of YAML, Markdown and CSV files: pipeline stages, custom
fields, saved views, message templates and sample data. It never runs code.
Part of the general pack's `fields.yml`:

```yaml
contact:
- key: source
  label: Source
  type: select
  options: [ Referral, Website, Inbound, Outbound, Other ]
```

<!-- M8 rebase round: Industry packs (general and auto-dealer) to be finished once M6 merges. -->
### Industry packs

`packs/general/` (a plain sales pipeline) is installed by default. Install
another with `bin/rapport pack install <dir>` or from the Packs page, or write
your own: [docs/PACKS.md](docs/PACKS.md) has the format and a worked example.

## Quick start on localhost

Needs Ruby 3.4 (see `.ruby-version`) with the tools to build native gems. No
Node, no Redis, no database server.

```bash
git clone https://github.com/Lipford-Dutch/rapport.git
cd rapport
bin/setup      # installs gems, prepares the database, starts http://localhost:3000
```

The first visit asks for the owner account and offers the sample data. Later,
`bin/dev` starts the app. `RAPPORT_DATA` sets where the databases and uploads
live (default `storage/`).

## Quick start in Docker

```bash
cp .env.example .env     # then set SECRET_KEY_BASE (openssl rand -hex 64) and RAPPORT_HOSTS
docker compose up -d --build
```

The app listens on `127.0.0.1:3000` and expects HTTPS from a tunnel or proxy in
front of it. [docs/DEPLOY.md](docs/DEPLOY.md) goes from a clean machine to a
signed-in session over HTTPS through a Cloudflare Tunnel, with notes for Caddy
and nginx, updating, and backup and restore.

## Agents: CLI and MCP

`bin/rapport` reads and writes the same records as the web UI, through the
same rules:

```bash
bin/rapport contacts list --json
bin/rapport deals create --as you@example.com --set name="Renewal" --set contact_id=3
bin/rapport search renewal
bin/rapport backup rapport.tar.gz
```

`bin/rapport help` lists every command. `bin/rapport mcp` runs a local stdio
[MCP](https://modelcontextprotocol.io) server so an agent such as Claude Code or
Codex can search, list, create and update records, attributed to a team member
or read-only. There are no API tokens or remote endpoints in v1. See
[docs/MCP.md](docs/MCP.md).

## Status

Version 0.1, working toward v1: every feature marked v1 in
[docs/PLAN.md](docs/PLAN.md) §3 passing `scripts/accept.sh` on Linux and macOS.
Not in v1: sending email or SMS, a hosted service, mobile apps. New to Rails?
Start with [docs/RAILS.md](docs/RAILS.md).

## Licence

MIT. See [LICENSE](LICENSE).
