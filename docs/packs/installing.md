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

Owners open **Workspace**, **Packs**.

![The Packs page: the Pipelines list with the general pack's Sales pipeline marked Main and an Archive button, then the available packs, auto-dealer and general, each with its counts, a note on where it came from, a preview link, and the install options](../assets/screens/packs.png)

- **Installed packs** lists what is installed, with its version and date.
- **Pipelines** lists every pipeline, which pack it came from, its stages and
  open deals. The main one is marked **Main**. See
  [More than one pipeline](../guide/deals.md#more-than-one-pipeline).
- **Available packs** lists every pack folder found, with what it holds: how
  many pipelines, stages, custom fields, saved views, templates and sample
  records. A pack built from research rather than from people in the trade
  carries a note saying so.

To install one:

1. Open **Preview what this pack adds** to see its stages, fields, views and
   templates by name.
2. Tick **Load sample data** if you want the invented records.
3. Leave **Make this the main pipeline** ticked for the board and new deals to
   open on this pack's pipeline, or untick it to add the pipeline as a second
   tab.
4. Press **Install pack**.

An installed pack shows **Installed**. When the folder holds a newer version,
it shows **Update available** and the button reads **Reinstall / update**.

## From the command line

```sh
bin/rapport pack list                                   # installed packs, and the ones under packs/
bin/rapport pack validate packs/auto-dealer             # check it without installing
bin/rapport pack install packs/auto-dealer              # pipeline, fields, views, templates
bin/rapport pack install packs/auto-dealer --sample --primary
```

`--sample` loads the sample data and `--primary` makes the pack's pipeline the
main one. In Docker, put `docker compose exec rapport` in front.

## What installing does

- It **adds** what is missing: pipelines, stages, fields, views and
  templates, each matched by its key.
- It **updates** labels, groups, order and stage names to match the pack.
- It **never deletes** anything: existing stages, fields, views, templates
  and records stay.
- A template that already exists, edited or archived in the app, is left as
  it is.
- Installing the **same version** twice changes nothing. Loading the sample
  twice makes no duplicates.
- A **newer version** adds what is new and updates labels. An **older
  version** is refused unless you pass `--force` on the command line.

The full rules are in the [pack format reference](../PACKS.md#install-rules).

## Your own pack

Copy a pack folder, change the files, check it with `bin/rapport pack
validate`, and drop the folder under `packs/`. It shows up on the Packs page
and the first-run screen. `bin/rapport pack export <folder>` writes your
current setup out as a pack. See the [pack format reference](../PACKS.md).
