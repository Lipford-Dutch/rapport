# Contacts and companies

A **contact** is a person you deal with. A **company** is the business or
household they belong to. A contact can belong to one company; a company can
have many contacts.

## The lists

**Contacts** and **Companies** in the sidebar open a table of each. Along the
top:

- **Tabs**: **Active** and **Archived**, then a **Views** menu with your
  [saved views](saved-views.md) and the team's. The view you have open shows
  as a tab of its own.
- **The count** of records the list shows.
- **Filter**, **Tag** and **Columns**: narrow the list, or choose which
  columns it shows. See [Saved views and filters](saved-views.md).
- **Save view**: keep the list as it is now, in the **Views** menu.
- The **...** menu: **Find duplicates**, **Import CSV** and **Export CSV**.
  See [Import and export](import-export.md).

Click a column heading to sort by it; click again to reverse. A tag in the
**Tags** column shows only the records with that tag.

## Owners

A contact or company may have an **owner**: the member who looks after it.
It is optional. A contact or company you add on its form starts as yours, and
you can pick another member or **None**. One that arrives any other way (an
import, the command line, the REST API, an agent over MCP or an inbound lead)
has no owner unless one is given. A deactivated member cannot be made owner;
a record they already own keeps them until someone changes it.

The owner is a column, a sort and a filter on both lists. The companies list
shows it by default; on the contacts list, turn it on under **Columns**. The
filter offers **Me**, so **Owner is me** shows your own, and the general pack's
**My contacts** and **My companies** tabs are just that. A contact's owner is
its own: it does not change who owns the contact's deals or tasks, and
**Today** and **Tasks** are as before.

## Changing many at once

Tick the box beside a name to pick that record; the box in the **Name**
heading picks every record on the page. Once one is picked, a bar above the
table says how many, and offers:

- **Add a tag** or **Remove a tag**: type the tag (the ones already in use
  are suggested), or several separated by commas as in a record's **Tags**
  field. Records that already have it, or lack it, are left alone.
- **Change owner**: pick an active member to own every picked record.
- **Archive** (it asks first), or **Restore** on the **Archived** tab.

**Apply** changes every picked record and returns to the same list, with a
note such as "3 contacts tagged; 1 contact already tagged." **Clear
selection** unticks them all. Up to 200 records can be changed at once. The
boxes are not shown on a phone.

## Adding one

Press **Add a contact** (or **Add a company**), or press ++c++ on the list.

| Contact field | Notes |
|---|---|
| First name, Last name | The name shown everywhere. |
| Email, Phone, Title | Optional. |
| Company | Pick one of your companies, or leave it empty. |
| Owner | The member who looks after the contact: you, to start with, or **None**. |
| External ID | Optional. The key an [import](import-export.md) matches on. |
| About this contact | Free text shown on the contact's page (the record's notes; a Note logged in the activity box is separate). |
| Tags | Comma-separated, such as `vip, wholesale`. |

If a contact with the same email or phone number, or a company with the same
website, name or phone number, is already here, the form says so with a link to
it. It is only a note: you can save the second one, and
[merge](#finding-and-merging-duplicates) the two later.

A company has a **Name**, **Website**, **Phone**, **Address**, **Owner**,
**External ID**, **About this company** (its notes) and **Tags**. Any [custom fields](custom-fields-and-tags.md)
appear in the form under their group headings.

## A contact's page

![A contact's page scrolled down: details, tags and custom fields on the left; on the right the open tasks form, the contact's two deals, the timeline with a note from an agent and a note from a member, and files](../assets/screens/contact-timeline.png)

The left column holds the facts: **Details** (email, phone, title, company,
owner, external ID, when it was created and updated), **Tags**, and each group of
custom fields. Click a value, or the pencil beside it, to change just that
field in place; **Save** keeps it and **Cancel** leaves it.

The right column holds the work, from the top:

- **The activity box**: log a note, call, meeting or message. See
  [Activities and the timeline](activities.md).
- **Open tasks**, with a short form to add one. See [Tasks](tasks.md).
- **About this contact**: the contact's notes, or a link to add them.
- **Deals**: the contact's deals, with **Add a deal**.
- **Activity**: the timeline.
- **Files**: see [Photos, logos and files](photos-and-files.md).

A company's page is the same, with its **Contacts** listed below its deals,
and a timeline that can also show what was logged on its contacts and deals.

**Edit** opens the whole form. The **...** menu beside it holds **Merge into
another contact…** (or company), and **Archive**, or **Restore** on an
archived record. Owners also see **Erase permanently…** at the bottom of the
menu.

## Finding and merging duplicates

To review likely duplicates across your list, open the **...** menu on
**Contacts** or **Companies** and choose **Find duplicates**. Pairs are listed
strongest match first:

- **Contacts**: same email; same phone digits (seven or more); same full name
  and same company.
- **Companies**: same website host; same phone digits (seven or more); same
  name ignoring case, punctuation and suffixes such as Inc and LLC.

Archived records are left out. Each row shows both records side by side with
what matched, **Merge…** to open the merge preview with that pair filled in,
and **Not duplicates** to hide the pair so it does not come back.

When the same person or business is here twice, merge the duplicate into the
one to keep. Open the duplicate and choose **Merge into another contact…** (or
**Merge into another company…**) from its **...** menu, or follow **Merge…**
from the duplicates page or the note a new record shows when it looks like one
already here. Pick
the record to keep from the likely matches or by searching, and **Preview
merge** shows, before anything changes:

- each field side by side, and what the kept record will hold;
- how many deals, timeline entries, tasks, follow-up schedules and files move
  (and, for a company, its contacts), and the tags it gains;
- the text added to the kept record's notes.

**Keep … instead** swaps the two. Nothing changes until you tick the box and
press **Merge into …**. Then, in one step that is undone whole if anything
fails:

- The kept record keeps every value it has. A blank field is filled from the
  duplicate (a custom value that no longer validates for the field, or an
  owner who has since been deactivated, goes into the notes instead). A value
  it already has a different one for (another email, phone, name, owner or
  custom value) and the duplicate's notes are written at
  the end of its notes under "--- Merged from contact #12, Jordan Ellis (date) ---",
  so search still finds it, phone numbers by their digits too.
- Everything on the duplicate moves to the kept record: deals, timeline
  entries, tasks, follow-up schedules, files and, for a company, its contacts.
  If both records are running the same follow-up schedule, the duplicate's run
  is stopped (its open tasks removed) before the rest moves. Tags are combined.
  Its photo or logo moves if the kept record has none, and is kept as a file if
  it has one. Pinned entries stay within three, the kept record's own first.
- The duplicate is deleted, and the kept record's timeline records who merged
  it as a system entry. Old links to the merged record redirect to the kept
  record on the web, and the command line, REST API and MCP report which ID it
  was merged into. Outgoing webhooks and the event feed get one
  `contact.merged` or `company.merged` event naming both.

Any member can merge. From the command line:
`bin/rapport contacts merge <duplicate-id> --into <id> [--dry-run]` (see
[the command line](../reference/command-line.md)).

## Archiving

Archiving takes a record out of the lists, the counts and the pickers, but
keeps it and its history. It shows on the **Archived** tab, marked
"Archived", and search still finds it. **Restore** in its **...** menu brings
it back.

## Erasing permanently (owners only)

Archiving is the default when you are done with a record. When a record must be
removed for good—for example, a privacy request or test entry—a workspace
**owner** can choose **Erase permanently…** from the record's **...** menu.

Before anything changes, the confirmation page lists:

- what will be **unlinked** (never silently deleted): erasing a contact leaves
  its deals in place without a contact; erasing a company leaves its contacts
  and deals in place without a company;
- what will be **permanently deleted**: the record itself and its own timeline
  entries, tasks, follow-up schedules, tags, connected-app links, photo or logo
  and uploaded files.

To proceed, the owner must type `DELETE <record name>` (matching the contact's
full name or company name, case-insensitive). Nothing is removed until that
phrase matches. Erasing removes the record from search, reindexes any unlinked
contacts or deals, scrubs earlier event payloads, webhook delivery payloads and
connected-app outbox rows for the record and its deleted timeline entries and
tasks (keeping only event types, IDs and timestamps), notifies connected apps
that the link was removed, removes any merge redirects pointing to it, and
emits a minimal `contact.erased` or `company.erased` event with only the record
type, ID and acting owner (no erased personal data).

Regular members do not see the option and cannot erase records. Permanent
erasure is interactive-only and is not exposed over the REST API or MCP. From
the local command line, owners can run
`bin/rapport contacts|companies erase <id> --confirm "DELETE <name>" --as <owner-email>`.
