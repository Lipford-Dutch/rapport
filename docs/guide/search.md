# Search

Search finds contacts, companies, deals, activities and tasks from any page.

## Opening it

- Click **Search** at the top of the sidebar, or the search button on a
  phone.
- Or press ++slash++, or ++ctrl+k++ (++cmd+k++ on a Mac), anywhere that you
  are not typing in a field.

A search box opens over the page. Results show as you type, grouped by
type, up to five of each. Use ++arrow-down++ and ++arrow-up++ to move through
them and ++enter++ to open one. ++esc++, or a click outside the box, closes
it.

Press ++enter++ in the box itself to open the full results page, which shows
more.

## What it matches

- Every word you type must appear in the record. The last word matches as the
  start of a word, so `ald` finds "Alder & Pine" while you are still typing.
- It looks in names, emails, phone numbers, titles, notes, custom field
  values and tags, and in the text of activities.
- A phone number is found by its digits alone, whatever its punctuation:
  `5551234567`, `555123` or `1234567` finds "(555) 123-4567" and
  "+1 555-123-4567", and so does `+1 555 123 4567`. This covers phone fields
  on contacts and companies and custom fields of the Phone type.
- Archived records are found too, and marked **Archived**.
- Under each name, a result shows only the fields you expect: company, email
  and phone for a contact; website and phone for a company; contact, stage and
  value for a deal; linked record and due date for a task. When the match was
  in another field (a custom field, notes, a tag or an address), a second line
  names that field and highlights the match. Raw index text and external IDs
  are never shown.
- An activity opens the contact, company or deal it was logged on, at that
  entry of the timeline.
- Search matches [task](tasks.md) titles, including completed tasks. Each
  result shows the due date, **Done** when complete and the linked record’s
  name when present. Open a result to go to that record or, for a standalone
  task, to **Today**.

The command line has the same search: `bin/rapport search <words>`. See
[Command line](../reference/command-line.md#search).
