# Updating

rapport brings its databases up to date by itself when a new version starts.
Your data stays where it is. Take a backup first, so you can go back.

## With Docker

In the `rapport` folder (the one with `compose.yml`):

```sh
mkdir -p ~/rapport-backups && chmod 700 ~/rapport-backups
docker compose exec rapport bin/rapport backup /rails/tmp/rapport-backup.tar.gz --force
docker compose cp rapport:/rails/tmp/rapport-backup.tar.gz ~/rapport-backups/before-update.tar.gz
git pull
docker compose up -d --build
```

The first three lines take a [backup](backup.md) and copy it to a private folder
outside the clone, because the image build copies the clone's files. `git pull`
fetches the new version, and `docker compose up -d --build` builds it and
starts it in place of the old one. The container runs any new database
migrations when it starts. The rebuild does not touch the `rapport-data`
volume, where your data lives.

Check that it came back:

```sh
docker compose ps                       # wait for (healthy)
docker compose logs --tail 50 rapport
```

## On your own computer

Stop the app, then:

```sh
mkdir -p ~/rapport-backups && chmod 700 ~/rapport-backups
bin/rapport backup ~/rapport-backups/before-update.tar.gz --force
git pull
bin/setup --skip-server
bin/dev
```

`bin/setup --skip-server` installs any new gems and runs the migrations.

## The desktop app

Choose **Workspace → Back up now…** first, then download the new release and
install it over the old one (see [Desktop app](../DESKTOP.md)). The Local
Workspace keeps its data folder and updates its databases when it starts.

## Going back

To go back to the version you had:

1. Check out the earlier version with `git checkout <its commit>`.
2. Build and start it (`docker compose up -d --build`, or `bin/dev`).
3. [Restore](backup.md#restore) `~/rapport-backups/before-update.tar.gz`, the backup you took before updating.

A restore refuses a backup with a newer database schema than the version you
are running, so restore the one you took before the update, not a later one.
Do not skip the restore: from 0.4.1 or earlier, nobody can sign in on a
database that a later version has updated.
