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

To go back to the version you had, restore the backup you took before updating,
and only then start the earlier version. **Do not start the earlier version on
the updated data.**

With Docker:

```sh
docker compose stop rapport
git checkout <its commit>
docker compose build
docker compose run --rm -T rapport bin/rapport restore - --force < ~/rapport-backups/before-update.tar.gz
docker compose up -d
```

On your own computer, stop the app, then:

```sh
git checkout <its commit>
bundle install
bin/rapport restore ~/rapport-backups/before-update.tar.gz --force
bin/dev
```

If the restore fails, do not start the earlier version: go back to the newer one
with `git checkout main` and start that.

The desktop app starts its server when it opens, so do not open an earlier
release of it on data that a later one has updated.

A restore refuses a backup with a newer database schema than the version you
are running, so restore the one you took before the update, not a later one.
[Backup and restore](backup.md#restore) says what else a restore does.
