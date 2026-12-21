# CSV import and export

rapport imports contacts, companies and deals from CSV, and exports any list.
The web import (Contacts, Companies or Deals → Import) and `bin/rapport import`
run the same code in `lib/rapport/importer/`.

## The file

- UTF-8 text with a header row. A byte-order mark is fine. Other encodings are
  refused with a message: in a spreadsheet, save as "CSV UTF-8".
- Comma-separated, semicolon-separated (`;`), and tab-separated files are
  detected automatically from the header line; the mapping step shows which
  separator was read.
- At most 10 MB and 50,000 rows. Split larger files. Imports run in the
  request, not in the background, so these caps keep one import to a few
  minutes at most.
- Line numbers in messages count the header as line 1, as a spreadsheet shows
  them. Fully blank rows are skipped.

## Columns

Each column maps to one field, or is skipped. Columns are guessed from their
headers (`First Name`, `E-mail`, `Surname`, a custom field's key or label, and
so on); in the web import you can change any of them and see the first row as
it will be read.

| Record | Fields |
|---|---|
| Contact | `external_id`, `first_name`, `last_name`, `full_name` (split at the first space), `email`, `phone`, `title`, `notes`, `company` (by name), `company_external_id`, `owner_email`, `tags` |
| Company | `external_id`, `name`, `website`, `phone`, `address`, `notes`, `owner_email`, `tags` |
| Deal | `external_id`, `name`, `value`, `pipeline` (key or name), `stage` (key or name), `contact_external_id`, `contact_email`, `company`, `company_external_id`, `owner_email`, `status`, `lost_reason`, `expected_close_on` (`YYYY-MM-DD`), `closed_on`, `tags` |

Every active custom field is a target as `custom.<key>`. Values are checked as
the record form checks them: numbers as plain numbers, dates as `YYYY-MM-DD`,
select options by name (in any case). A currency cell may carry `$` and
thousands commas (`$1,234.56`). A multi-select cell lists its choices
separated by semicolons (`Email; Phone`), or by commas when no option holds
one; export writes semicolons. A checkbox reads `true`, `yes`, `1` or `x` as
yes and `false`, `no` or `0` as no. A URL must start with `http://` or
`https://`.

- `tags` is a list separated by commas or semicolons; it replaces the record's
  tags.
- A blank cell leaves that field as it is.
- A company named in a contact or deal row is found by name (in any case) and
  created if no company has that name. By `company_external_id` it must exist.
- A deal needs a contact (by `contact_external_id` or `contact_email`). Without
  `pipeline` a new deal goes in the main pipeline, and without `stage` in its
  first stage; without `owner_email` it belongs to the member importing (on the command line, the
  first owner).
- `status` (`open`, `won` or `lost`) closes or reopens a deal the way the deal
  page does, so its timeline records it. A `lost` row needs a `lost_reason`
  (or a deal that already has one); without it the row is an error.
  `closed_on` (`YYYY-MM-DD`; an export's `closed_at` also reads) sets the
  closing date of a won or lost deal and is an error on an open one. Importing
  the same outcome again changes nothing.
- An archived pipeline takes no new deals.
- `owner_email` (a column headed `owner` reads too) names the member who owns
  a contact or company. A row naming no member with that email is an error; a
  deactivated member cannot be made owner. Without it a new contact or company
  has no owner.

## Matching

A row that matches an existing record updates it when any mapped value
differs, or is counted as `unchanged`, so importing the same file again changes
nothing new (`Imported: 0 created, 0 updated, N unchanged, 0 failed.`). A row
that matches nothing creates a record. The mapping and preview steps say what
the columns you mapped will match on. In order:

1. **`external_id`**, for every record type.
2. **A contact's `email`**, whatever its case.
3. **A company's `website`**, by its domain: `https://www.example.com/about`,
   `http://example.com` and `example.com` are one. Sites many businesses share,
   such as facebook.com, do not count.
4. **A company's `name`**, exact but for its case and spaces.

Deals match by `external_id` only. An active record is matched before an
archived one. A record matched by email, website or name keeps the
`external_id` it has, and takes the row's if it has none.

rapport does not guess between two records or fold two rows into one:

- The same `external_id` twice in a file is an error on the later line. So is
  the same email, website or name, when the rows also have the same name and do
  not each have an `external_id` of their own.
- Two people on one email address, by different names, are two contacts.
- When several records here share the key, the one with the row's name is
  updated. If none or several have it, the row is an error; give it an
  `external_id`.

A `website` without `http://` or `https://` (`example.com`) is read as
`https://example.com`.

## Bad rows

A row that fails is reported with its line number and why, and the rows around
it are still imported. The preview (step 3 of the web import, or `--dry-run`)
shows the same outcome before anything is written. The import writes 500 rows
per transaction with a savepoint per row, through the models, so every
validation applies.

## The map file

`bin/rapport import <type> <file.csv> --map map.yml` uses a saved mapping
instead of the guess. Headers missing from the map are skipped; `skip` skips a
column by name.

```yaml
columns:
  Customer number: external_id
  Given name: first_name
  Family name: last_name
  Segment: custom.account_tier
  Internal note: skip
```

`bin/rapport import ... --dry-run` prints the mapping it would use, so you can
start a map file from it. Exit codes: 0 every row imported, 4 a row failed
(line numbers on stderr) or the map or file is invalid, 3 a file is missing,
2 a usage error.

## Export

**Export CSV** in the **...** menu of the contacts, companies and deals lists,
and **Export** on the Tasks page, download the list as it is shown: its saved
view or tab, any filter chips added on top and its sort, with every built-in
field and the custom fields shown as columns. `bin/rapport export <type>
[--csv|--json] [--all]` writes every record with every active custom field;
`--view <key>` writes a saved view instead (exit 3 if no view has that key).
Pack sample data (`packs/*/sample/*.csv`) is loaded by the same importer. Headers are the
import field names, so an exported file imports back onto the same records.

A cell that starts with `=`, `+`, `-`, `@`, a tab or a carriage return is
written with a leading `'` so a spreadsheet shows it as text rather than
running it as a formula. On import, a single leading `'` followed by one of
those characters is stripped again, so values like `+1 555 0100` round-trip
unchanged without touching ordinary leading apostrophes.
