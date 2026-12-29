# Settings

rapport needs no settings to start on your own computer. The few it has are
environment variables, read when the app starts, and a short list an owner
sets in the app.

With Docker, put them in a file named `.env` beside `compose.yml` (copy
`.env.example`), one per line, and run `docker compose up -d` again. See
[Install](../DEPLOY.md#2-get-the-code-and-write-env). On your own computer,
set them in the shell that runs `bin/dev` or `bin/rapport`.

A setting rapport cannot use stops it from starting, with a sentence that
says which and why: a missing or short `SECRET_KEY_BASE`, or a time zone it
does not know.

## In the app

Owners open **Settings**, **General** (`/settings/general`).

| Setting | Default | What it does |
|---|---|---|
| Currency | US dollar (USD) | How every amount is written: on lists, deal pages, the board, Today, reports and their CSV downloads, message templates and `bin/rapport`'s printed output. Pick from a list of common currencies; each is written its usual way (`$4,200.00`, `4.200,00 €`, `£4,200.00`, `¥4,200`). It never converts a value. The REST API and MCP keep returning plain numbers and name the currency once, as `instance.currency` in `GET /api/v1/me` and `currency` in the schema. A deal value shared with a connected app carries it too. |
| Business name and phone | unset | What message templates write for `{{business.name}}` and `{{business.phone}}`. Nothing else uses them: page titles and the sidebar stay as they are. Unset, the variables fill in blank and the template preview says so. |

## rapport's own

| Variable | Default | What it does |
|---|---|---|
| `RAPPORT_DATA` | `storage/` in the rapport folder | The folder for every database and uploaded file. In the Docker image it is `/data`, the `rapport-data` volume. Point it somewhere else to keep data apart from the code, or to try things on a scratch copy. |
| `RAPPORT_TIME_ZONE` | `TZ`, else machine zone, else UTC | The zone for "today": due dates, Overdue, Today, rotting deals and `@today` in views. An IANA name such as `America/Chicago`, or a Rails name such as `Central Time (US & Canada)`. Unset, rapport reads `TZ`, then the machine's `/etc/localtime` zone, then falls back to UTC. The Docker image runs in UTC, so set this in `.env` when using Docker. Times are stored in UTC either way. |
| `RAPPORT_URL` | unset | The `https://` address people use to open rapport, such as `https://crm.example.com`, with no path or trailing slash. Adds absolute record links to the API, MCP, the event feed and webhooks, and is the address rapport gives an app it pairs with under [Connected apps](../guide/connected-apps.md). |
| `RAPPORT_USER` | unset | For `bin/rapport` and the MCP server: the email of the member to act as, the same as `--as`. |
| `RAPPORT_TOKEN` | unset | For `bin/rapport`: an API token. With `RAPPORT_URL` it puts the command line in [remote mode](command-line.md#local-and-remote-mode). `RAPPORT_URL` without a token or a saved login stays local. |
| `RAPPORT_LOCAL` | unset; `1` in the Docker image | For `bin/rapport`: `1` always works on the local data folder, even after `login` or with `RAPPORT_URL` set, and says which folder on standard error. |
| `RAPPORT_CONFIG` | `~/.config/rapport/config.toml` | For `bin/rapport`: where `login` saves its profile, created readable by you only. |
| `RAPPORT_PROFILE` | `default` | For `bin/rapport`: which saved login profile to use when the config file holds more than one. |

## The API, webhooks and events

| Variable | Default | What it does |
|---|---|---|
| `RAPPORT_API_RATE_LIMIT` | `300` | Requests a minute to the [REST API](../API.md) and the remote MCP endpoint, counted per member across all of that member's tokens. |
| `RAPPORT_INBOUND_WEBHOOK_RATE_LIMIT` | `60` | Requests a minute to each inbound webhook, counted per token and source address. |
| `RAPPORT_EVENT_RETENTION_DAYS` | `30` | Days the event feed and webhook delivery logs are kept before the daily job prunes them. |
| `RAPPORT_PUBLIC_DISCOVERY` | on | `false` turns off `/llms.txt` and `/.well-known/rapport.json`, which describe the API to agents and hold no records. |
| `RAPPORT_ALLOW_LOCAL_WEBHOOKS` | off | `1` lets outbound webhooks call loopback and private addresses. Link-local and cloud metadata addresses stay refused. For testing on one machine only. |

## Production only

These are read when rapport runs in production, as it does in Docker.

| Variable | Default | What it does |
|---|---|---|
| `SECRET_KEY_BASE` | none: required | Signs sessions and cookies and encrypts the credentials of [connected apps](../guide/connected-apps.md). At least 32 characters; make one with `openssl rand -hex 64`. Keep it private. |
| `RAPPORT_HOSTS` | any host | The host names the app answers to, comma-separated, such as `crm.example.com`. A leading dot (`.example.com`) allows subdomains. A request for any other host is refused with error 403. The health check at `/up` answers to any host. |
| `RAPPORT_ASSUME_SSL` | `true` | `true` behind a tunnel or proxy that serves HTTPS: plain HTTP is sent to HTTPS, cookies are marked secure. `false` (or `0`, `no`, `off`) only for a plain-HTTP trial on localhost. |

## Docker compose only

| Variable | Default | What it does |
|---|---|---|
| `RAPPORT_PORT` | `3000` | The port on `127.0.0.1` where the container listens on this machine. |
| `TUNNEL_TOKEN` | unset | The Cloudflare Tunnel token, for `docker compose --profile tunnel up -d`. See [Install](../DEPLOY.md#4-https-through-a-cloudflare-tunnel). |

## Rails settings

rapport is a standard Rails app, so the usual Rails and Puma variables also
apply, such as `RAILS_LOG_LEVEL` (default `info` in production),
`RAILS_MAX_THREADS` (default 3 web threads) and `PORT` (the port Puma
listens on, default 3000). The Docker image sets `SOLID_QUEUE_IN_PUMA=1` so background jobs run
inside the web server. `compose.yml` does not pass these from `.env`; add one
under `environment:` there to set it. Most installs never change these.
