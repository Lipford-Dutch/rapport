# Backup and restore

A backup is one `.tar.gz` file. It holds a consistent snapshot of the
database (safe to take while the app runs), every uploaded file, and a
`manifest.json` with checksums. The cache, queue and cable databases are
left out; a restore makes them again, empty.

Backups are not encrypted: they hold every record in the CRM. Keep them where
only you can read them, such as an encrypted disk or another machine you
control, and keep more than one.

## Back up

On your own computer, from the rapport folder:

```sh
mkdir -p ~/rapport-backups && chmod 700 ~/rapport-backups
bin/rapport backup ~/rapport-backups/rapport-2026-12-03.tar.gz
```

The folder must exist. The backup refuses to replace a file that is already
there unless you add `--force`. It reads the data from `RAPPORT_DATA`, or `storage/` when that is not set
(see [Settings](../reference/settings.md)).

With Docker, back up inside the container and copy the file to a private folder
outside the clone. The image build copies the clone's files, so a backup kept
there could end up inside the image.

```sh
mkdir -p ~/rapport-backups && chmod 700 ~/rapport-backups
docker compose exec rapport bin/rapport backup /rails/tmp/rapport-backup.tar.gz
docker compose cp rapport:/rails/tmp/rapport-backup.tar.gz ~/rapport-backups/rapport-backup.tar.gz
docker compose exec rapport rm /rails/tmp/rapport-backup.tar.gz
```

### Every night

A crontab line (`crontab -e` on the host) that takes a backup at 2:15 each
night. `%` must be escaped in a crontab; change `/srv/rapport` and
`/srv/rapport-backups` to your own folders, the second one private and outside
the clone. Put the `PATH=` line above the job because cron runs with a minimal
`PATH` (`/usr/bin:/bin`) that does not include Docker on macOS:

```
PATH=/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin
15 2 * * * cd /srv/rapport && docker compose exec -T rapport bin/rapport backup /rails/tmp/nightly.tar.gz --force && docker compose cp rapport:/rails/tmp/nightly.tar.gz /srv/rapport-backups/rapport-$(date +\%F).tar.gz
```

Old files are not deleted for you.

## Restore

Stop the app first. Then, on your own computer:

```sh
bin/rapport restore ~/rapport-backups/rapport-2026-12-03.tar.gz --force
```

With Docker, read the file from the host on standard input:

```sh
docker compose stop rapport
docker compose run --rm -T rapport bin/rapport restore - --force < ~/rapport-backups/rapport-backup.tar.gz
docker compose start rapport
```

What a restore does:

1. It checks the whole archive first: the manifest, every checksum, the file
   names, and the database's integrity. A damaged or changed file is refused
   (exit code 4) and nothing is touched. A backup with a
   newer database schema than this rapport knows is refused too (exit code 1):
   update first.
2. Without `--force` it refuses to replace data that is already there (exit
   code 1). A new install already has a database, so a restore into it needs
   `--force` too.
3. With `--force` it first writes a safety copy of the current data,
   `pre-restore-<time>.tar.gz`, next to the database, and prints its name (with
   Docker it is in `/data`; copy it out with `docker compose cp`). If
   the current database is too damaged to read, the copy is a folder,
   `pre-restore-<time>-damaged`, holding the files as they were.
4. It puts the backup's database and files in place, runs any migrations, and
   rebuilds the search index.

Restore pauses outbound webhooks and every [connected app](../guide/connected-apps.md)
by default, including with `--force`, before rapport serves a request, so a
restored copy can never post as the live install. Review destinations at
`/webhooks` before reactivating them, and resume each connection under
**Connected apps** (on a restored copy, such as staging, use **Forget on this
install only** instead). Only pass `--keep-connections` when the restored
instance is the live install and should send live deliveries to the original
destinations. Previously paused hooks stay paused. Events raised while a
webhook is paused wait and are sent, in order, when you resume it, so check
the destination first.

The restore also refuses while the app or a `bin/rapport mcp` server (which a
desktop AI client may keep running all day) is running against that data
folder, with or without `--force`, and names what is running. Each holds a
lock on `server.lock` in its data folder, released automatically when it stops
or exits. Stop them first. A server running on one data folder never blocks a
restore into another.

After a restore:

- Everyone is signed out, on every browser, and signs in again.
- New event ids continue past every id the data folder had used before, and
  the [events feed](../API.md) starts a new epoch, so an API client that polls
  it never mistakes a new event for one it has seen.
- It lists the API tokens and inbound webhooks that are active in the restored
  data, since they work again. Revoke a token with
  `bin/rapport token revoke <id>` or under **API & Agents**; turn an inbound
  webhook off under **Inbound webhooks**.

`bin/rapport backup` will not write its file over the database or an uploaded
file, even with `--force`.

## Try it

Now and then, restore a backup into a scratch folder to check that it
works:

```sh
(
  set -e
  check="$(mktemp -d)"
  trap 'rm -rf "$check"' EXIT
  export RAPPORT_LOCAL=1 RAPPORT_DATA="$check"
  bin/rapport restore ~/rapport-backups/rapport-2026-12-03.tar.gz
  bin/rapport contacts list
)
```

`RAPPORT_DATA` points every command at a new, empty folder, and
`RAPPORT_LOCAL=1` keeps them off a server you have logged in to, so your real
data is not touched. The first error stops it, and the folder is removed
either way.
