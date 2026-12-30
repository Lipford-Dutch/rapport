# First run

The first time anyone opens rapport, it asks for the **owner** account: the
person who manages members, custom fields and packs. Until that account
exists, the first-run screen is open to whoever reaches the address first, so
create it before the app is reachable from the internet.

## On your own computer

You need Ruby 3.4 (see `.ruby-version` in the repository) with the tools to
build native gems. No Node, no Redis, no database server.

The first command asks GitHub which release is the latest and fetches that one.

```sh
git clone --branch "$(curl -fsSL -o /dev/null -w '%{url_effective}' https://github.com/Lipford-Dutch/rapport/releases/latest | sed -n 's|^.*/releases/tag/\(v[0-9][0-9.]*\)$|\1|p')" https://github.com/Lipford-Dutch/rapport.git
cd rapport
bin/setup
```

`bin/setup` installs the gems, prepares the databases, installs the general
pack, and starts the app at <http://localhost:3000>. Later, start it with
`bin/dev`.

With Docker, follow [Install](../DEPLOY.md) up to step 3.

## Create the owner in the browser

Open the app. The **Create owner account** screen asks for:

- **Name** and **Email address**: the email is what you sign in with.
- **Password** and **Confirm password**: at least 8 characters.
- **Starter pack**: the packs found in the `packs/` folder. The general pack
  is picked unless you choose another.
- **Include sample data**: tick it to load the pack's invented records, so
  you can try things before entering your own.

Press **Create owner account**. You are signed in and land on **Today**, where
a **Get started** panel walks you through adding or importing contacts, adding
a deal, adding a teammate, and connecting an agent or the command line. Each
step ticks itself as you complete it, and you can dismiss the panel any time.

Picking a pack here makes its pipeline the main one, the one the board and
new deals open on. If you pick a pack with its own pipeline, such as the
auto-dealer pack, the general pack's empty pipeline is archived, so the board
shows only the new pack's stages.

## Create the owner from the command line

This works before anything is reachable from outside:

```sh
bin/rapport user add --name "Your Name" --email you@example.com --role owner
```

It asks for the password once, without showing it as you type (or reads it
from standard input), and the first account is an owner. Once any account exists, the first-run screen
is gone and every page asks for a sign-in. The general pack is already
installed; to add its sample records, or another pack:

```sh
bin/rapport pack install packs/general --sample
bin/rapport pack install packs/auto-dealer --sample --primary
```

In Docker, put `docker compose exec rapport` in front of each command.

## Next

- Add the people who will use it: [Members and roles](../guide/members.md).
- Bring in what you have: [Import and export](../guide/import-export.md).
- Learn the screens: [User guide](../guide/index.md).
