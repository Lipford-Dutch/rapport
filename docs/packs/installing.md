# Installing a pack

There are three places to install a pack. All of them read the pack folders
under `packs/` in the rapport folder, check every file first, and install in
one step: if anything is wrong, nothing is installed and you are told why.

## At first run

The **Create owner account** screen lists the packs under **Starter pack**.
The one you pick becomes the main pipeline; **Include sample data** loads its
invented records. If the pack has its own pipeline, the general pack's empty
pipeline is archived. See [First run](../getting-started/first-run.md).

## On the Packs page

Owners open **Settings**, **Packs**.

Every pack is listed once: installed packs first, each with the version
installed and the date, then the packs found under `packs/` that are not
installed yet. Each card says what the pack holds: how many pipelines, stages,
custom fields, saved views, templates and sample records. A pack built from
research rather than from people in the trade carries a note saying so. A link
at the top goes to **Pipelines**, where the stages packs added are changed. See
[Changing a pipeline's stages](../guide/deals.md#changing-a-pipelines-stages).

![The Packs page in Settings: the general pack installed with Reinstall / update, and the auto-dealer pack with its counts, its note that it was built from published sources, Load sample data, Make this the main pipeline and Install pack](../assets/screens/packs.png)

To install one:

1. Open **Preview what this pack adds** to see its stages, fields, views and
   templates by name.
2. Tick **Load sample data** if you want the invented records.
3. Leave **Make this the main pipeline** ticked for the board and new deals to
   open on this pack's pipeline, or untick it to add the pipeline as a second
   one, picked from the **Pipeline** select on the board and the deals list.
4. Press **Install pack**.

An installed pack shows **Installed**, and its own card carries **Reinstall /
update**. When the folder holds a newer version, it shows **Update available**.
A reinstall adds whatever is new in the pack and never changes the fields,
stages or names edited in the app.

## From the command line

```sh
bin/rapport pack list                                   # installed packs, and the ones under packs/
bin/rapport pack validate packs/auto-dealer             # check it without installing
bin/rapport pack install packs/auto-dealer              # pipeline, fields, views, templates
bin/rapport pack install packs/auto-dealer --sample --primary
bin/rapport pack install auto-dealer                    # a name from pack list works too
```

`--sample` loads the sample data and `--primary` makes the pack's pipeline the
main one. In Docker, put `docker compose exec rapport` in front.

## What installing does

- It **adds** what is missing: pipelines, stages, fields, views, templates and
  schedules, each matched by its key.
- It **keeps your in-app edits**: existing pipelines keep their names, existing
  stages keep their names, order, probabilities, rotting days and hidden flag,
  and existing custom fields keep their label, required flag, group, position
  and any options you added in the app. For `select` and `multi_select` fields,
  a reinstall or upgrade only appends options the pack has and the field lacks.
- It **never deletes** anything: existing stages, fields, views, templates,
  schedules and records stay.
- A template or schedule that already exists, edited or archived in the app, is
  left as it is.
- Installing the **same version** twice changes nothing. Loading the sample
  twice makes no duplicates.
- A **newer version** adds what is new and appends missing choice options. An
  **older version** is refused unless you pass `--force` on the command line.

The full rules are in the [pack format reference](../PACKS.md#install-rules).

## Your own pack

Copy a pack folder, change the files, check it with `bin/rapport pack
validate`, and drop the folder under `packs/`. It shows up on the Packs page
and the first-run screen. `bin/rapport pack export <folder>` writes your
current setup out as a pack. See the [pack format reference](../PACKS.md).
