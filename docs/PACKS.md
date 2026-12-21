# Writing a rapport pack

A **pack** is a folder of plain YAML, Markdown, and CSV files that shapes rapport
for a specific line of work. A pack supplies pipelines and stages, custom fields,
default saved views, message templates, follow-up task schedules, and optional
sample data.
Packs are pure data: they never execute code, and they never change styles or
icons.

## Folder layout

Only `pack.yml` is required. Every other file and subfolder is optional.

```text
my-pack/
  pack.yml           # required: name, version, description, format, optional source_note
  pipelines.yml      # optional: pipelines and their ordered stages
  fields.yml         # optional: typed custom fields per record type
  views.yml          # optional: default saved views per record type
  templates/         # optional: .md or .txt message templates with YAML front matter
  schedules.yml      # optional: follow-up task schedules (cadences)
  sample/            # optional: CSV sample data (companies, contacts, deals, tasks, activities)
```

Security and size limits enforced by the loader:

- YAML is parsed with `YAML.safe_load` (no aliases, no symbols, no Ruby objects) and rejected if nested deeper than 12 levels.
- YAML and template files must be valid UTF-8 (a leading UTF-8 BOM is stripped, as in CSV).
- Symlinks and paths that escape the pack folder are rejected.
- Individual files are bounded to 1 MiB, and a pack may contain at most 100 files.

## `pack.yml`

Required metadata for the pack:

| Key | Required | Format / rules |
|---|---|---|
| `name` | yes | Lowercase kebab-case (`a-z`, `0-9`, `-`, starting with a letter), e.g. `general` |
| `version` | yes | Semantic `MAJOR.MINOR.PATCH`, e.g. `1.0.0` |
| `description` | yes | Non-empty one-line summary shown in the pack picker and admin page |
| `format` | yes | Integer `1` |
| `source_note` | no | Optional string displayed on an attention banner (used for research-built packs) |

## `pipelines.yml`

A YAML list of pipelines. Each pipeline is matched by its stable `key`, and its
stages are matched by `key` within that pipeline. Won and lost are deal statuses,
never stages.

A pipeline belongs to the pack that installed it, and pipelines are never
merged: the validator refuses a pack whose pipeline key belongs to another
pack's pipeline (the general pack owns `default`). Give your pack's pipelines
their own keys. A new pipeline goes after the ones already there; installing
with `--primary` (or "Make this the main pipeline" on the Packs page, and
always at first-run setup) moves the pack's first pipeline to the front, so
the board and new deals open on it. An owner can archive a pipeline nobody uses
from the Pipelines page: refused while it has open deals, otherwise it leaves the
tabs and forms and its won and lost deals stay readable. Choosing a pack with
its own pipeline at first-run setup archives the pipelines already there that
hold no deals.

| Key | Required | Rules |
|---|---|---|
| `key` | yes | Unique within the pack (`a-z`, `0-9`, `_`, `-`), and not the key of another pack's pipeline (checked at validate and install time) |
| `name` | yes | Display name (used when creating the pipeline; an existing pipeline keeps its name on reinstall or upgrade) |
| `primary` | no | `true` or `false` (at most one pipeline in a pack). Written by `pack export` when exporting more than one active pipeline so installing the export onto a fresh setup restores the main pipeline; ignored on reinstall/upgrade when that pipeline already exists unless `--primary` is passed |
| `stages` | yes | Non-empty ordered list of stage mappings |

Each stage mapping has:

| Key | Required | Rules |
|---|---|---|
| `key` | yes | Unique within the pipeline (`a-z`, `0-9`, `_`, `-`) |
| `name` | yes | Display name |
| `hidden` | no | `true` or `false` (default `false`). A hidden stage keeps its deals but leaves the board and the stage pickers once no open deal sits in it; nothing is deleted and the flag can be turned off again |
| `probability` | no | A whole number from `0` to `100`: the chance that a deal in this stage closes as won. The Reports page weights the open pipeline by it; a stage without one counts at 100%. |
| `rotting_days` | no | A whole number of days from `1` to `3650`. An open deal in this stage with no member-written activity for longer than this is flagged as rotting on the board, the deals list, the deal page and Today. A stage with none never rots |

Stages are edited in the app too (**Pipelines**), and an edit there wins:
everything above is what a stage **starts** with. Installing again, or a newer
version, leaves a stage that is already there exactly as it is (name, order,
`probability`, `rotting_days`, `hidden`) and adds only the stages that are
missing, each after the stage listed before it.

## `fields.yml`

A YAML mapping keyed by record type: `contact`, `company`, or `deal`. Each
record type holds a list of custom field definitions matched by `(record_type, key)`.

| Key | Required | Rules |
|---|---|---|
| `key` | yes | Unique per record type (`a-z`, `0-9`, `_`, starting with a letter), and not a core column of that record type (`id`, `email`, `first_name`, `name`, `value`, etc.). Immutable once created. |
| `label` | yes | Display label shown in forms, tables, and detail rails |
| `type` | yes | One of the types below. Immutable once created. |
| `options` | if `select` or `multi_select` | Non-empty list of strings (only allowed for those two types) |
| `required` | no | `true` or `false` (default `false`) |
| `group` | no | Optional section heading to group fields in forms and detail rails |

For a custom field that already exists, reinstalling or upgrading adds any
`options` the pack lists that the field lacks and changes nothing else: label,
required flag, group, position and options added in the app stay as they are.

Field types:

| Type | Holds | Shown as |
|---|---|---|
| `text` | One line of text | Plain text |
| `textarea` | Several lines of text, up to 100,000 characters | Text with its line breaks |
| `number` | A number | The number |
| `currency` | An amount, rounded to the cent; `$1,234.56` and `1234.56` both read | `$1,234.56` |
| `date` | A day, `YYYY-MM-DD` | The date |
| `select` | One of `options` | The option |
| `multi_select` | Any of `options`; in a CSV cell they are separated by `;` (or `,`) | The options as chips |
| `checkbox` | `true` or `false` (`yes`/`no`, `1`/`0` also read) | Yes or No |
| `url` | A web address starting with `http://` or `https://` | A link that opens in a new tab |
| `email` | An email address | A `mailto:` link |
| `phone` | A phone number: digits, spaces, `+ ( ) - . /` and an optional extension | A `tel:` link |

## `views.yml`

A YAML mapping keyed by record type: `contact`, `company`, or `deal`. Each
record type holds a list of saved views matched by `(record_type, key)`.
Pack views are team views. Installation skips a matching private view, and
pack exports include only team views.

| Key | Required | Rules |
|---|---|---|
| `key` | yes | Unique per record type (`a-z`, `0-9`, `_`, `-`) |
| `name` | yes | Tab and sidebar label |
| `filters` | no | List of filter mappings (`field`, `op`, and `value` unless valueless) |
| `sort` | no | Mapping with `field` and `direction` (`asc` or `desc`) |
| `columns` | no | List of core columns or `custom.<key>` references (deals may show `status`, `lost_reason` and `closed_at`; any record type may show `last_activity_at`) |
| `group_by` | no | One field to group the list by, with a count per group (and a value total for deals): `contact`: `company`, `title`; `deal`: `stage`, `owner`, `status`, `company`, `lost_reason`, `expected_close_on`; or `custom.<key>` on any record type |

### Filter fields and operators

- `field`: a core column for the record type, `tag`, or `custom.<key>` (referencing
  a field defined in this pack's `fields.yml` or an existing active custom field).
  - `contact` core fields: `first_name`, `last_name`, `email`, `phone`, `title`, `company`, `owner`, `created_at`, `updated_at`, `last_activity_at`
  - `company` core fields: `name`, `website`, `phone`, `address`, `owner`, `created_at`, `updated_at`, `last_activity_at`
  - `deal` core fields: `name`, `status`, `stage`, `pipeline` (by key), `value`, `owner`, `contact`, `company`, `lost_reason`, `expected_close_on`, `closed_at`, `created_at`, `updated_at`, `last_activity_at`
  - `last_activity_at` is when a member last logged a call, note, meeting or
    message on the record. Stage moves, wins and field edits do not change it,
    so it is not the same as `updated_at`.
- `op`: one of `eq`, `not_eq`, `contains`, `gt`, `lt`, `is_empty`, `is_present`.
  On a `multi_select` field, `eq` matches a record with that option among
  its choices, `not_eq` one without it, and `contains` one with a choice that
  holds the text; `gt` and `lt` match nothing. On a `checkbox` field, `eq`
  takes `true` or `false` (`yes` and `no` also work).
- `value`: required for `eq`, `not_eq`, `contains`, `gt`, `lt`; omitted for `is_empty` and `is_present`.
  Two values are relative (quote them in YAML, `"@me"`):
  - `@me` on `owner` (contacts, companies and deals; with `eq` or `not_eq`) means the member viewing the list.
    In the CLI and the MCP server it means the acting member (`--as`,
    `RAPPORT_USER`); with nobody acting, the filter matches nothing and says so.
  - `@today` on any date field, core or `custom.<key>` of type `date`, means
    today in the app's time zone, with `eq`, `lt` or `gt`. Add or take away
    days with `@today-3` (three days ago) or `@today+7` (a week ahead), so
    `last_activity_at lt "@today-3"` is "no activity in the last three days".
  The validator refuses either one anywhere else.
- A deal view with a `pipeline` filter opens on that pipeline; without one it
  follows the pipeline chosen in the page heading, or opens on the pack's own
  pipeline when the pack has one. Saving a view with another pipeline chosen
  adds the filter. A pack's deal views are offered only on its own pipelines
  (and a view filtering on another pipeline or on a stage only another
  pipeline has is left out); views members make are offered everywhere.

### Sort fields

- `field`: a core sort column (`contact`: `name`, `email`, `phone`, `title`, `company`, `created_at`, `updated_at`, `last_activity_at`;
  `company`: `name`, `website`, `phone`, `created_at`, `updated_at`, `last_activity_at`;
  `deal`: `name`, `contact`, `stage`, `value`, `owner`, `status`, `lost_reason`, `expected_close_on`, `closed_at`, `updated_at`, `last_activity_at`, `created_at`) or `custom.<key>`.
- `direction`: `asc` or `desc`.

## `templates/`

One `.md` or `.txt` file per message template. The filename without extension is
the template's stable key (`a-z`, `0-9`, `_`, `-`). Each file starts with YAML
front matter delimited by `---`:

| Key | Required | Rules |
|---|---|---|
| `name` | yes | Display name on the Templates page |
| `kind` | yes | One of `email`, `message`, `call`, `note` |
| `subject` | no | Subject line for an email template, a non-empty string |

The text after the closing `---` is the template body (must be non-empty).
The subject and body may use merge variables; the full list is in the user
guide (Activities and the timeline, Merge variables):

| Variable | Fills in |
|---|---|
| `{{contact.first_name}}`, `.last_name`, `.full_name`, `.email`, `.phone`, `.title` | The record's contact |
| `{{company.name}}`, `.website`, `.phone` | The record's company |
| `{{deal.name}}`, `.value`, `.stage` | The deal, when the template is used on one |
| `{{contact.custom.<key>}}`, `{{company.custom.<key>}}`, `{{deal.custom.<key>}}` | A custom field by key, such as one in the pack's own `fields.yml`, written as the app shows it |
| `{{user.name}}`, `{{user.first_name}}`, `{{user.email}}` | The member sending it |
| `{{business.name}}`, `{{business.phone}}` | The business, from Settings, General |

A variable with no value fills in blank; any other `{{name}}`, including the
key of a field that is not active, is left as written. Both are listed before
the text is sent, and `render` on the command line, the REST API and MCP
returns them as `unfilled`. For words the sender writes at send time, use
lowercase words in square brackets, such as `[appointment time]`: they are
listed too, with the reason `fill_in`. A pack's templates should fill in
completely on its own sample data; the repository's tests render every
template of the shipped packs and fail on a leftover `{{`.

Installing creates a template only when its key is missing; a template that
already exists (edited, archived or written in the app) is never changed. An
export holds the active templates only.

## `schedules.yml`

A YAML list of follow-up task schedules (cadences). Starting a schedule on a
deal or contact adds one ordinary task per step, due that many days after the
start, owned by the deal's owner (or, on a contact, the member who started
it). The tasks show up everywhere tasks do: the Tasks page, Needs attention,
the calendar feed, the CLI and the MCP server. Stopping a running schedule
removes its open tasks and keeps the completed ones.

| Key | Required | Rules |
|---|---|---|
| `key` | yes | Unique within the pack (`a-z`, `0-9`, `_`, `-`, starting with a letter) |
| `name` | yes | Display name in the Start schedule menu and on the Schedules page |
| `start` | yes | `manual` (started by hand from a deal or contact), `on_won` (also starts by itself when a deal is marked won) or `on_lost` (when a deal is marked lost) |
| `steps` | yes | Non-empty list of steps (at most 50) |

Each step has:

| Key | Required | Rules |
|---|---|---|
| `day` | yes | Whole number of days after the start, `0` to `3650` (`0` is the start day) |
| `title` | yes | The task's title |
| `template` | no | A message template key from this pack's `templates/` (or, at install, a template already in the app). The task links to that template filled in for its record |

Any schedule can also be started by hand. An `on_won` or `on_lost` schedule is
not started twice on a deal while it still has open tasks there, and a deal
imported (or loaded as sample data) already won or lost starts nothing.

```yaml
---
- key: welcome
  name: Welcome follow-up
  start: manual
  steps:
  - day: 1
    title: Send the welcome email
    template: welcome-email
  - day: 7
    title: Check-in call
- key: after-win
  name: After a win
  start: on_won
  steps:
  - day: 1
    title: Thank-you note
```

Like templates, installing creates a schedule only when its key is missing; a
schedule that already exists (edited or archived in the app) is never changed.
An export holds the active schedules only, and drops a step's `template` when
that template is archived (the step's task stays).

## `sample/`

Optional CSV files loaded only when the user opts in (`--sample` in the CLI or
the sample checkbox in the UI): `companies.csv`, `contacts.csv`, `deals.csv`,
`tasks.csv`, and `activities.csv`.

- `companies.csv`, `contacts.csv`, and `deals.csv` must include an `external_id`
  column with a non-blank value on every row so loading sample data twice never
  creates duplicates.
- Custom field columns use the header `custom.<key>`.
- Tags use a comma-separated `tags` column.
- `contacts.csv` links to companies via `company_external_id`.
- `deals.csv` links via `contact_external_id`, `company_external_id`, `pipeline_key`, and `stage_key`
  (or `pipeline` and `stage`), and may close deals with `status` (`open`, `won`,
  `lost`), `lost_reason` (required for `lost`) and `closed_on` (`YYYY-MM-DD` or
  a relative date), as an import does. Newly created sample deals whose stage is
  past the first stage of their pipeline walk through each earlier stage via the
  normal stage-move code so Reports shows stage conversion.
- `tasks.csv` adds open tasks (`title`, `due_on`, optional `subject_type`,
  `subject_external_id`, and `template_key`), skipped on reload when a task with
  the same subject and title already exists.
- `activities.csv` adds timeline entries (`subject_type`, `subject_external_id`,
  `kind`, `body`, `occurred_on`), skipped on reload when the same entry already
  exists.
- **Relative dates (sample files only):** any cell in `sample/*.csv` written as
  `today`, `today+N`, or `today-N` (lowercase, for example `today-3` or
  `today+7`) is resolved relative to the day the sample is loaded in the app's
  time zone. Normal CSV imports do not accept relative dates.
- Sample files for companies, contacts and deals are read and written by the CSV
  importer, so they follow `docs/IMPORT.md`: UTF-8, any import field name as a
  header, and values checked as an import checks them. A column that is no field,
  or a row that fails (a missing contact, an unknown stage), stops the install
  with the file and line. A `custom.<key>` column for a field that is not active
  is skipped.
- Loading sample data again updates the sample records but leaves a sample
  deal's pipeline and stage where a member moved it.

## Install rules

Installing a pack is **additive**, **idempotent**, and **transactional**:

1. Every file is validated before anything is written; any error stops the install.
2. Everything runs in one database transaction: a failure mid-install rolls everything back.
3. Missing pipelines, stages, custom fields, saved views, templates, and schedules are created by key.
4. What an owner changed in the app wins: existing pipelines keep their name and
   place (unless `--primary` or `primary: true` promotes one of the pack's own
   pipelines), existing stages stay as they are, and existing custom fields keep
   their label, required flag, group, position and in-app options (for `select`
   and `multi_select`, only missing pack options are appended). Existing shared
   view labels and positions are updated to match the pack.
5. Nothing is ever deleted: existing stages, fields, views, templates, schedules, and user records are untouched.
6. Changing an existing custom field's `type` or `key` is refused with a validation error.
7. Installing the same version twice is a no-op (no row's `updated_at` changes).
8. Upgrading to a newer semantic version adds new items and missing choice options without overwriting in-app edits to pipelines, stages, fields, templates or schedules.
9. Downgrading to an older version is refused unless `--force` is passed.

## Worked example

Create a folder `packs/studio/` with these files:

`packs/studio/pack.yml`:

```yaml
---
name: studio
version: 1.0.0
description: Design studio pipeline and intake fields.
format: 1
```

`packs/studio/pipelines.yml`:

```yaml
---
- key: projects
  name: Project pipeline
  stages:
  - key: inquiry
    name: Inquiry
  - key: scoped
    name: Scoped
  - key: proposal
    name: Proposal
```

`packs/studio/fields.yml`:

```yaml
---
contact:
- key: referral_partner
  label: Referral partner
  type: text
  group: Intake
deal:
- key: scope_size
  label: Scope size
  type: select
  options:
  - Small
  - Medium
  - Large
  required: true
  group: Project
```

`packs/studio/views.yml`:

```yaml
---
deal:
- key: large_projects
  name: Large projects
  filters:
  - field: status
    op: eq
    value: open
  - field: custom.scope_size
    op: eq
    value: Large
  sort:
    field: value
    direction: desc
  columns:
  - name
  - contact
  - stage
  - value
  - custom.scope_size
```

`packs/studio/templates/kickoff.md`:

```markdown
---
name: Kickoff check-in
kind: email
---

Hi {{contact.first_name}},

Excited to get started on your project. Here is our agenda for the kickoff call.
```

## A larger example: the auto-dealer pack

`packs/auto-dealer/` is a full pack built the same way: its own ten-stage
pipeline, 38 grouped custom fields, 16 views (including `@me` and `@today`
ones), 19 templates, an unsold and a sold follow-up schedule built on them,
sample data for an invented store with won and lost deals, and a `SOURCES.md`
listing the published sources it was built from (no dealership has used it
yet). Its `PROPOSALS.md` lists what the format cannot express yet.

## Validating, installing, exporting, and sharing

```bash
# Check every file and key; exits 0 if valid, 4 with every error if invalid
bin/rapport pack validate packs/studio

# List installed packs and packs found under packs/
bin/rapport pack list

# Install a pack (add --sample to load sample CSVs; --primary to make its
# pipeline the main one; --force to allow downgrade)
bin/rapport pack install packs/studio
bin/rapport pack install packs/studio --sample --primary

# Export your current setup as a canonical pack folder
bin/rapport pack export ./my-exported-pack
bin/rapport pack export ./my-exported-pack --name our-store
```

An export takes the name of the installed pack. When the setup holds pipelines
from more than one pack it is no longer any one of them, so it is exported as
`custom-pack` (or the `--name` you give). Such a pack carries the other packs'
pipelines exactly as they stand, which is the one case where a pack may name a
pipeline it does not own: installing it changes nothing in that pipeline. A
view that filters on a retired field is left out of the export, and a retired
field is dropped from a view's columns, sort and grouping; the command says which.

To share a pack, distribute the folder (for example as a git repository or zip
archive). Drop any pack folder under `packs/` and it appears automatically in
`bin/rapport pack list`, the first-run setup picker, and the owner Packs page.
