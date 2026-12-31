# Updating

rapport brings its databases up to date by itself when a new version starts.
Your data stays where it is. Take a backup first, so you can go back.

## With Docker

In the `rapport` folder (the one with `compose.yml`):

```sh
mkdir -p ~/rapport-backups && chmod 700 ~/rapport-backups
docker compose exec rapport bin/rapport backup /rails/tmp/rapport-backup.tar.gz --force
docker compose cp rapport:/rails/tmp/rapport-backup.tar.gz ~/rapport-backups/before-update.tar.gz
git describe --tags
```

The first three lines take a [backup](backup.md) and copy it to a private folder
outside the clone, because the image build copies the clone's files. The last
one prints the version you have now, such as `v0.5.0`. Write it down: you need
it if you ever want to [go back](#going-back).

Then ask GitHub which release is the latest, and switch to that one.

If you used to update with `git pull`, your copy may be newer than the latest
release. Check before switching so you never start an older version on
updated data.

```sh
git fetch --tags
release=$(curl -fsSL -o /dev/null -w '%{url_effective}' https://github.com/Lipford-Dutch/rapport/releases/latest | sed -n 's|^.*/releases/tag/\(v[0-9][0-9.]*\)$|\1|p') && printf '%s\n' "$release"
git rev-list --count "refs/tags/$release..HEAD"
```

The second line prints the release name. If it prints nothing, check your
connection and try again. Stop if any command reports an error.

- **0**: go ahead with the update.
- **Any higher number**: your copy has changes the release does not include,
  so wait for the next release.

Continue in the same terminal so Git uses the release you just checked.

```sh
git checkout "$release"
```

Last, build the new version and start it in place of the old one:

```sh
docker compose up -d --build
```

If you use the tunnel, that is `docker compose --profile tunnel up -d --build`.
The container brings the databases up to date when it starts. The rebuild does
not touch the `rapport-data` volume, where your data lives.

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
git describe --tags
```

The last line prints the version you have now. Write it down. Check your copy
and switch to the latest release with the `git` steps [above](#with-docker),
then in the same folder:

```sh
bin/setup --skip-server
bin/dev
```

`bin/setup --skip-server` installs any new gems and runs the migrations.

Coming from 0.5.0 or earlier, read the [0.5.2
notes](https://github.com/Lipford-Dutch/rapport/releases/tag/v0.5.2) first.

## The desktop app

Choose **Workspace → Back up now…** first, then download the new release and
install it over the old one (see [Desktop app](../DESKTOP.md)). The Local
Workspace keeps its data folder and updates its databases when it starts.

## Going back

To go back to the version you had, restore the backup you took before updating,
and only then start the earlier version. **Do not start the earlier version on
the updated data.**

In these commands, put the version you wrote down in place of `v0.5.0`.

With Docker:

```sh
docker compose stop rapport
git checkout v0.5.0
docker compose build
docker compose run --rm -T rapport bin/rapport restore - --force < ~/rapport-backups/before-update.tar.gz
docker compose up -d
```

On your own computer, stop the app, then:

```sh
git checkout v0.5.0
bundle install
bin/rapport restore ~/rapport-backups/before-update.tar.gz --force
bin/dev
```

If the restore fails, do not start the earlier version. Switch back to the newer
one, for example `git checkout v0.5.5`, and start that: with Docker, `docker
compose up -d --build`; on your own computer, `bundle install` and `bin/dev`.

The desktop app starts its server when it opens, so do not open an earlier
release of it on data that a later one has updated.

A restore refuses a backup with a newer database schema than the version you
are running, so restore the one you took before the update, not a later one.
[Backup and restore](backup.md#restore) says what else a restore does.
