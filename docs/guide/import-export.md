# Import and export

Bring contacts, companies and deals in from a spreadsheet, and take any list
out as a CSV file. The [CSV reference](../IMPORT.md) has every column and
rule; this page is the walk-through.

## Before you import

- Save the sheet as **CSV UTF-8** with a header row. Other encodings are
  refused with a message.
- Up to 10 MB and 50,000 rows per file. Split a bigger file.
- Import **companies first**, then contacts, then deals: a contact row names
  its company, and a deal row needs its contact.
- Give each row an **external ID** if you can, such as the record's number in
  the old system. Importing the same file again then updates those records
  instead of making copies. Without one, a contact is matched by its email and
  a company by its website or name, so a file from Google or HubSpot updates
  who you already have. See [Matching](../IMPORT.md#matching).

## Importing in the app

Open the **...** menu above the contacts, companies or deals list and choose
**Import CSV** (on a new install, **Import CSV** on Today's **Get started**
panel does the same). There are three steps:

1. **Upload**: pick the record type and the CSV file, and press **Upload and
   map columns**.
2. **Map columns**: the separator (comma, semicolon or tab) is detected from
   the header row and shown under the heading. Each column of your file is
   matched to a field from its header (`First Name`, `E-mail` and the like).
   Change any of them, or pick **Skip this column**. A sample row on the right
   shows how the first row will be read. Press **Check rows**.
3. **Check and import**: a dry run counts the rows **To create**, **To
   update** and **Skipped with errors**, and lists each error by line number.
   Nothing has been written yet. Press **Import** (the button says how many
   records) when it looks right, or **Back to mapping** to change the
   columns.

A row that fails does not stop the others. **Import finished** lists the
failed rows with their line numbers; fix them in the sheet and import the
file again.

## Importing from the command line

```sh
bin/rapport import contacts customers.csv --dry-run
bin/rapport import contacts customers.csv
```

`--dry-run` shows the mapping and the outcome without writing anything.
`--map map.yml` uses a saved mapping instead of the guess; see
[The map file](../IMPORT.md#the-map-file).

## Exporting

**Export CSV** in the **...** menu above the contacts, companies and deals
lists, and **Export** on the Tasks page, download a CSV of exactly what the
list shows: the tab or saved view, the filters on top of it and its sort. The
file has every built-in field, so it imports back, plus the custom fields
shown as columns.

From the command line, `bin/rapport export contacts` writes every active
contact with every custom field; `--json` writes JSON, `--all` adds archived
records, and `--view <key>` writes a saved view.

The column headers are the import field names, so an exported file imports
back onto the same records.

A cell that starts with `=`, `+`, `-`, `@`, a tab or a carriage return is
written with a `'` in front, so a spreadsheet shows it as text instead of
running it as a formula. Importing that file back strips the guard apostrophe
automatically so values such as `+1 555 0100` round-trip unchanged.
