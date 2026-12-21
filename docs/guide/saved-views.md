# Saved views and filters

The contacts, companies and deals lists can be cut down with filters, sorted,
and given extra columns. Keep a cut you use often as a **saved view**: it
sits in the list's **Views** menu and in the sidebar.

## Filtering a list

![The deals list with the Filter menu open on Expected close: a Condition list, a date box and a list of relative dates for the Value, and an Add filter button; tabs along the top for Open, Won, Lost and Archived, then the Views menu](../assets/screens/deal-filter.png)

1. Press **Filter** above the list.
2. Pick a **Field**: a core field such as Stage or Owner, Tag, or a custom
   field.
3. Pick a **Condition**. The choices fit the field: dates offer **is**,
   **is before**, **is after**, **is empty** and **is present**; numbers offer
   **is**, **is not**, **is greater than**, **is less than**, **is empty** and
   **is present**; text fields offer **contains** as well.
4. Pick or type a **Value**. The control fits the field: a date picker with
   relative date choices (Today, 7 days ago, In 7 days and so on) for dates; a
   number box for numbers and money; a list of stages (of the current
   pipeline), owners (with **Me**), pipelines, statuses, tags, or a select
   field's options; **Yes** or **No** for checkboxes; text otherwise. For
   **is empty** and **is present**, no value is needed.
5. Press **Add filter**.

Each filter shows as a chip above the list that reads as a phrase, such as
"Expected close is before Jan 5, 2027", "Owner is me" or "Value is greater than
10000". Add more and a record must match them all. The **x** on a chip
removes that filter.

A value that does not fit its field, such as text on **Value** or a date that
is not a date, is refused beside the field before the filter is added. If a
link or an older saved view already carries a value its field cannot compare
with, it matches nothing and a note above the list says which filter and why:
"Value is greater than abc: abc is not a number, so this filter matches
nothing". Dates are written `2026-12-31`. **contains** looks for the text as
typed, so `50%` and `off_` find just those characters.

Two values change with who and when:

- **`@me`** (shown as **Me** in the Owner list) means whoever is looking at
  the list. "Owner is me" is "my deals" (or my contacts, my companies) for
  every member; "Owner is not me" includes records with no owner.
- **`@today`** (and offsets such as **`@today-3`** or **`@today+7`**, picked
  from the relative date choices on any date field) means today, with **is**,
  **is before** or **is after**. The chip reads "Last activity is before 3 days
  ago".

Without JavaScript the form still works as plain text, and the CLI, REST API
and MCP accept the same filter grammar.

**Last activity** is a date field on contacts, companies and deals: when a
member last logged a call, note, meeting or message there. Editing a field or
moving a deal to another stage does not change it, so "Last activity is before
3 days ago" (`@today-3`) lists the records nobody has been in touch about for three
days. A record with no logged activity has no last activity, and a date filter
leaves it out; sort by Last activity instead to see those first.

## Sort and columns

Click a column heading to sort by it, and again to reverse; an arrow shows on
a heading you point at, and stays on the one the list is sorted by. **Columns**
lists every built-in and custom column in its current order; tick or untick
columns and press **Apply** (**Name** always stays). Press **Reset to default**
to return to the default columns. Your column choice stays in the page address
and is saved when you press **Save view**.

The lists show their usual columns within a laptop screen. A long name, email
or company ends in "…"; point at it to read it all, or open the record. An
empty cell is left blank. **Updated** is not one of the usual columns: sort by
it, or tick it in **Columns** or in a view, and it shows. With more columns
than fit, the table scrolls sideways and a shadow at its edge says there is
more.

## Saving a view

When the list looks right, press **Save view** and give it a name. The view
keeps the filters, tag, sort and columns. It appears:

- in the **Views** menu next to the list's tabs (Active and Archived, or Open,
  Won, Lost and Archived on deals). The view you have open shows as a tab of
  its own, marked with a bookmark;
- under **Saved views** in the sidebar, grouped by Contacts, Companies and
  Deals. The section folds away with its arrow and remembers whether you left
  it open; with more than five views it starts folded unless one is open.

The **+** beside **Saved views** in the sidebar (or **New view** at the
bottom of a Views menu) starts an empty view. Choose whether it shows
Contacts, Companies or Deals at the top of the form.

New views appear under **My views**. Only you can see, change or delete
them. Check **Save for everyone** when creating or editing a private view to
move it to **Team views**. Everyone can use a team view, and `@me` refers to
whoever opens it. The creator and workspace owners can edit or delete it.
Existing views and views from packs stay on the team list.

A deal view keeps the pipeline and the Open, Won or Lost status you saved.

To change a view, open it and press **Edit view**, or use **Edit** in the
**⋯** menu beside it in the sidebar. The form uses the same typed filter rows
(**Add filter** adds a row), **Sort by**, **Direction**, **Group rows by**, and
the full built-in and custom **Columns** list (with **Reset to default**).
**Update view** saves it. A view a pack added says so ("From general pack").
Owners can edit pack views.

**Duplicate** (on the edit page and in the sidebar's **⋯** menu) makes a private copy
named "... (copy)" and opens it for editing. **Delete view** removes the
view after you confirm. Your records stay in place. A view a pack added
comes back if the pack is installed again.

## Grouping a view

Pick a **Group rows by** field on the view's form, such as Stage, Owner or a
custom field, and the list shows a header row for each value, with how many
records it holds and, on deals, their total value. Counts and totals are for
the whole list, not only the page shown. Records with no value fall in a
**None** group at the end. Within a group the view's own sort applies.

## Exporting a view

**Export CSV** on a list downloads what the list shows: the view or tab, the
filter chips on top of it, its sort and its custom columns. See
[Import and export](import-export.md).
