# Deploying rapport

This guide takes a machine with nothing on it to a signed-in session over
HTTPS: rapport in Docker on your own computer or server, reached through a
Cloudflare Tunnel on a subdomain such as `crm.example.com`. Notes for a plain
reverse proxy (Caddy, nginx) follow for those who already run one.

What runs: one container (Thruster in front of Puma, background jobs inside
Puma) with every database and uploaded file in one Docker volume mounted at
`/data`. The container listens only on `127.0.0.1`; the tunnel or proxy is
what faces the network and serves HTTPS.

## 1. Prerequisites

- A Linux server or a Mac or Windows computer that stays on.
- Docker with Compose v2: Docker Engine and the compose plugin on Linux
  (<https://docs.docker.com/engine/install/>), Docker Desktop on Mac and
  Windows. `docker compose version` should print a version.
- `git` and `openssl` (both ship with macOS and most Linux distributions).
- For HTTPS through a tunnel: a free Cloudflare account and a domain whose DNS
  is on Cloudflare. The tunnel is free; the domain is whatever you already pay
  your registrar. Without a domain on Cloudflare, use a reverse proxy (§6) or
  stay on localhost (§7).

## 2. Get the code and write `.env`

```bash
git clone https://github.com/Lipford-Dutch/rapport.git
cd rapport
cp .env.example .env
```

Put a fresh secret in `.env` (it signs sessions; keep it private and never
commit it):

```bash
sed -i.bak "s/^SECRET_KEY_BASE=.*/SECRET_KEY_BASE=$(openssl rand -hex 64)/" .env && rm .env.bak
```

Then edit `.env` with any text editor:

| Variable | What it does |
|---|---|
| `SECRET_KEY_BASE` | Required. The app refuses to start without it and says how to make one. |
| `RAPPORT_URL` | Optional origin for absolute record links, such as `https://crm.example.com` or `http://localhost:3000`. Use HTTP or HTTPS with no credentials, path, trailing slash, query or fragment. Invalid values stop startup. On its own (with no `RAPPORT_TOKEN` and no saved `bin/rapport login`) it never sends CLI commands to a server, and the image sets `RAPPORT_LOCAL=1`, so `docker compose exec rapport bin/rapport …` always works on the container's data. |
| `RAPPORT_HOSTS` | The host names the app answers to, comma-separated, such as `crm.example.com`. A request for any other host is refused (403); a leading dot (`.example.com`) allows subdomains. Empty allows any host. |
| `RAPPORT_TIME_ZONE` | The zone for "today" (due dates, Overdue), such as `America/Chicago`. Empty uses `TZ`, else the machine's zone, else UTC. The Docker image runs in UTC, so set this in `.env` (UTC is already tomorrow on a US evening). Database timestamps stay UTC. |
| `RAPPORT_PORT` | The port on `127.0.0.1` where the app listens on this machine (default `3000`). |
| `RAPPORT_ASSUME_SSL` | `true` (the default) behind a tunnel or proxy that serves HTTPS: sessions get secure cookies and HSTS. `false` only for a plain-HTTP trial on localhost (§7). |
| `RAPPORT_PUBLIC_DISCOVERY` | `false` turns off `/llms.txt` and `/.well-known/rapport.json`. Empty leaves them on. |
| `RAPPORT_API_RATE_LIMIT`, `RAPPORT_INBOUND_WEBHOOK_RATE_LIMIT` | Requests a minute for the API (per member, default `300`) and for each inbound webhook address (default `60`). |
| `RAPPORT_EVENT_RETENTION_DAYS` | Days the event feed and webhook delivery logs are kept (default `30`). |
| `RAPPORT_ALLOW_LOCAL_WEBHOOKS` | `1` lets outbound webhooks call loopback and private addresses, for testing only. Empty is off. |
| `TUNNEL_TOKEN` | Only for the Cloudflare Tunnel (§4). |

`.env` is ignored by git and left out of the Docker image; the secrets reach
the container as environment variables when it starts.

## 3. Start it and create the owner

```bash
docker compose up -d --build
docker compose ps          # wait until the rapport service shows (healthy)
curl -fsS http://127.0.0.1:3000/up
```

The first build takes a few minutes. On its first start the container
prepares the databases and installs the general pack, as `bin/setup` does on
a laptop.

Create the owner account now, before the hostname is reachable from the
internet: until a user exists, the first-run screen is open to whoever reaches
the URL first. There are two ways.

**From the command line** (works before anything is exposed):

```bash
docker compose exec rapport bin/rapport user add --name "Your Name" --email you@example.com --role owner
```

It asks for a password (at least 8 characters). Once a user exists, the
first-run screen is gone and every page asks for a sign-in. Then choose the
pack. The general pack (a plain sales pipeline) is already installed; to load
its sample records, or to make another pack's pipeline the main one:

```bash
docker compose exec rapport bin/rapport pack install packs/general --sample
docker compose exec rapport bin/rapport pack install packs/auto-dealer --sample --primary
```

`--primary` makes that pack's pipeline the one the board and new deals open on;
the general pipeline stays as a second one in the **Pipeline** select, and the
owner can archive it on the **Pipelines** page while it holds no open deals. Leave out `--sample` for an empty install.
The auto-dealer pack is built from published sources and has not been used by a
dealership; see `packs/auto-dealer/README.md`.

**In the browser**: open the first-run screen on this machine before the tunnel
or proxy is running (§7 shows how to reach it over plain HTTP on localhost),
create the owner, pick a pack and tick "Include sample data" if you want it.
Picking a pack there installs it as the main pipeline and archives the general
pipeline while it is unused, so a new auto-dealer install shows only the
"Road to the sale" stages.

## 4. HTTPS through a Cloudflare Tunnel

The tunnel is an outbound connection from your machine to Cloudflare, so no
port is opened on your router or firewall, and Cloudflare serves the HTTPS
certificate. It needs a free Cloudflare account and a domain on Cloudflare.

In the Cloudflare dashboard (menu names change from time to time):

1. Open **Zero Trust**, then **Networks → Tunnels**, and choose **Create a
   tunnel**. Pick **Cloudflared** as the connector type and name the tunnel,
   for example `rapport`.
2. On the install step, choose **Docker**. The command shown ends in
   `--token <long value>`. Copy only that value into `.env` as
   `TUNNEL_TOKEN=<long value>`. You do not run the command shown; compose runs
   the connector.
3. Add a **public hostname**: subdomain `crm`, domain `example.com`, path empty,
   service type **HTTP**, URL `rapport:80`. (`rapport` is the compose service
   name; the connector reaches it inside the compose network.)
4. Save. Cloudflare creates the DNS record for `crm.example.com`.

Make sure `RAPPORT_HOSTS=crm.example.com` in `.env`, then start the app and
the connector:

```bash
docker compose --profile tunnel up -d
docker compose --profile tunnel ps    # cloudflared should be running
```

Open `https://crm.example.com` and sign in with the owner account. If the
browser shows an empty page with error 403, the name in `RAPPORT_HOSTS` does
not match the hostname you configured; fix `.env` and run
`docker compose up -d` again.

Leave `--profile tunnel` on every later `up`, or add `COMPOSE_PROFILES=tunnel`
to `.env` so plain `docker compose up -d` includes it.

Cloudflare Access (in the same dashboard) can put a login in front of the
whole hostname; it is optional, and rapport's own sign-in still applies. If you
enable Cloudflare Access, add a bypass rule for `/calendar/*` so external
calendar apps can still fetch token-authenticated `.ics` feeds.

## 5. Updating

Back up first (§8), then:

```bash
git pull
docker compose up -d --build
```

The container runs any new database migrations when it starts. Check with
`docker compose ps` and `docker compose logs --tail 50 rapport`.

## 6. A reverse proxy instead of a tunnel

If the machine already serves HTTPS with Caddy or nginx, point it at
`127.0.0.1:3000` and leave the tunnel profile off. The proxy must pass the
original `Host` header (so `RAPPORT_HOSTS` matches) and `X-Forwarded-Proto`,
and allow WebSocket upgrades.

Caddy gets a certificate on its own and forwards `Host` and
`X-Forwarded-Proto` by default:

```
crm.example.com {
	reverse_proxy 127.0.0.1:3000
}
```

nginx, with a certificate you already have (for example from certbot):

```nginx
server {
    listen 443 ssl;
    server_name crm.example.com;
    ssl_certificate     /etc/letsencrypt/live/crm.example.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/crm.example.com/privkey.pem;
    client_max_body_size 100m;

    location / {
        proxy_pass http://127.0.0.1:3000;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
    }
}
```

`client_max_body_size` is set to `100m` so multi-file uploads are not rejected
at the proxy before reaching rapport (attachments allow up to 25 MB per file
and up to 20 files per upload; raise it further if your team uploads large
batches at once).

If the proxy runs on another machine, change the `ports` line in
`compose.yml` from `127.0.0.1:` to the private address it reaches, never to
`0.0.0.0` on a machine with a public address.

## 7. A plain-HTTP trial on localhost

To try the Docker setup in a browser on the same machine without HTTPS, set in
`.env`:

```
RAPPORT_ASSUME_SSL=false
RAPPORT_HOSTS=localhost
```

run `docker compose up -d`, and open <http://localhost:3000>. Set them back
(`true` and your hostname) before you start the tunnel or proxy: with
`RAPPORT_ASSUME_SSL=false` cookies are not marked secure.

## 8. Backup and restore

A backup is one `.tar.gz` file: a consistent snapshot of the database (safe to
take while the app runs), every uploaded file and a `manifest.json` with
checksums. The cache, queue and cable databases are left out; a restore
recreates them empty.

Back up from the running container and copy the file to the host:

```bash
docker compose exec rapport bin/rapport backup /rails/tmp/rapport-backup.tar.gz
docker compose cp rapport:/rails/tmp/rapport-backup.tar.gz ./rapport-backup.tar.gz
docker compose exec rapport rm /rails/tmp/rapport-backup.tar.gz
```

The file lands in the current directory on the host (the clone, in these
commands). Backups are not encrypted: they hold every record in the CRM. Keep
them where only you can read them, such as an encrypted disk or another
machine you control, and keep more than one.

A nightly backup with cron (`crontab -e` on the host; `%` must be escaped in a
crontab; change `/srv/rapport` and `/srv/rapport-backups` to your paths). Put
the `PATH=` line above the job because cron runs with a minimal `PATH`
(`/usr/bin:/bin`) that does not include Docker on macOS:

```
PATH=/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin
15 2 * * * cd /srv/rapport && docker compose exec -T rapport bin/rapport backup /rails/tmp/nightly.tar.gz --force && docker compose cp rapport:/rails/tmp/nightly.tar.gz /srv/rapport-backups/rapport-$(date +\%F).tar.gz
```

Restore with the app stopped, reading the file from the host on standard
input:

```bash
docker compose stop rapport
docker compose run --rm -T rapport bin/rapport restore - --force < rapport-backup.tar.gz
docker compose start rapport
```

Restore pauses outbound webhooks and every [connected app](guide/connected-apps.md)
by default, including with `--force`, before rapport serves a request, so a
restored copy can never post as the live install. Review destinations at
`/webhooks` before reactivating them, and resume each connection under
**Connected apps** (on a restored copy, such as staging, use **Forget on this
install only** instead). Only pass `--keep-connections` when the restored
instance is the live install and should send live deliveries to the original
destinations. Previously paused hooks stay paused. Events raised while a
webhook is paused wait and are sent, in order, when you resume it, so check
the destination first.

The restore checks the whole archive (manifest, checksums, member names,
database integrity) before it touches anything, and refuses a damaged or
altered file (exit 4) or a backup from a newer version of rapport (update
first). Without `--force` it refuses to replace existing data (exit 1); a new
install already has a database, so a restore into it needs `--force` too. With
`--force` it first writes a safety copy of the current data into the volume
(`/data/pre-restore-<time>.tar.gz`) and prints the name; copy it out with
`docker compose cp` if you want to keep it. It then runs migrations and
rebuilds the search index, signs everyone out, moves new event ids past every
id the data had used, and lists the API tokens and inbound webhooks active in the restored
data so you can revoke any that should not work again.

Outside Docker the same commands work against `RAPPORT_DATA` (or `storage/`):
`bin/rapport backup <file>`, `bin/rapport restore <file> [--force]`. Stop the
server and any `bin/rapport mcp` first; the restore refuses while either holds
the lock on that data folder, with or without `--force`, and names it.

## 9. When something is wrong

- `docker compose logs --tail 100 rapport` shows the app's log.
- The container keeps restarting and the log says `SECRET_KEY_BASE is not
  set`: put one in `.env` (§2) and `docker compose up -d`.
- `RAPPORT_TIME_ZONE=... is not a time zone Rails knows`: use an IANA name such
  as `America/New_York`.
- An empty page with error 403: `RAPPORT_HOSTS` does not include the name in
  the address bar.
- Sign-in says "Too many sign-in attempts": ten attempts from one address in
  three minutes; wait and try again.

## Not verified

The maintainers ran every command in this guide on Linux with Docker Engine,
with Caddy (`tls internal`) standing in for the HTTPS front. These parts were
not run:

- the Cloudflare dashboard steps and a real tunnel (§4);
- whether the tunnel passes the original `Host` header through to the app
  unchanged (if it does not, `RAPPORT_HOSTS` refuses the request with 403;
  set the public hostname's "HTTP Host Header" option to your hostname);
- the nginx configuration (§6);
- Docker Desktop on macOS and Windows.

## Not covered

- Kamal, Kubernetes and other orchestrators. The Dockerfile is the one Rails
  generates, so Kamal can deploy it, but this guide does not describe it.
- Off-site or scheduled backups inside the app, and encrypted backup files:
  use cron and your own storage as in §8.
- Postgres or any database other than SQLite.
- Publishing the image to a registry; build it from the clone as above.
