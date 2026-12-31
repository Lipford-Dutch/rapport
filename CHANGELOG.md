# Changelog

## Unreleased

The desktop app now shares its window and servers page with the other
Lipford-Dutch apps. Your data and saved servers stay in place.

- Opening the app a second time shows the window that is already open.
- If the local server stops by itself, the app says so, and **Retry** goes back
  to the page you were on.
- On macOS and Linux, quitting lets the local server finish what it is doing,
  for up to 10 seconds.
- The local workspace keeps its address from one start to the next.
- A page can open links in your browser only while the app is in front, a few a
  minute.
- Setting up the database gives up after 10 minutes and says so. Before, it
  could wait for ever.
- Choose **Add a server** to save a new address.
- The Mac app needs macOS 15 or newer. The AppImage now runs on Ubuntu
  24.04, and installing the `.deb` with apt installs time zone data too.

If the desktop app crashes or is ended by force, its server now ends by itself,
also while the app is still opening. It first finishes the requests it has, and
then takes at most about 10 seconds.

The quick search shows results for what is in the box, also when the answer to an
earlier search comes late. In the same way the template preview stays with the
template chosen last, and a field that was saved does not open again.

Once you are signed out, the sign-in page is all that shows, also on Back and
Forward and when the browser opens its last pages again. Sign out takes the
browser's other tabs to the sign-in page too, with what was typed there and not
saved. A page asks the server when you come back to it whether you are still
signed in, and is not seen at all if somebody else has signed in meanwhile.

If the session ends while you type in one field of a record, what you typed stays.
A note says that you are signed out; sign in again in the new tab it opens, come
back and save.

What you will notice: after a page was loaded in full, Back loads it again instead
of showing the browser's copy, which takes a moment longer. It shows what is saved
now: Chrome no longer puts back what a form held before, in Back or on a refresh,
so text that was not saved is gone then. In the settings the browser no longer
offers its own saved name and phone for the business.

A member who signs in for a page only owners may use sees the page that says so,
instead of staying on the sign-in page.

A double press saves a change just once, a preview you close stays closed, and a
field you save keeps its new value even if you press Cancel straight away.

While the desktop app is open, a second Rapport, of any version, cannot set up
or update the same workspace.

## 0.5.5 (2026-12-31)

Updating: no steps beyond the usual update. Nobody is signed out. Update every
copy on a computer; do not open an older Rapport while a newer one is open.

The Linux files for the desktop app are back; 0.5.4 had none.

## 0.5.4 (2026-12-30)

Updating: no steps beyond the usual update. Nobody is signed out. Update every
copy on a computer; do not open an older Rapport while a newer one is open.

A quick second press at the same spot, as in a double click or a double tap,
now does something only if the same button, link or field is still there. If the
page has changed under it by then, the second press is ignored. Half a second
later the spot can be pressed as usual (#264). The same goes for Enter pressed
twice or held down: it no longer also presses what has just got the focus.
A double click on a button on a slow page no longer does it twice (#264).

**Next** and **Previous** under a list still turn a page at each quick press, as
long as the button stays in the same place.

On a phone, the record types on the import page are tall enough to tap without
hitting the one beside it.

The desktop app less often says by mistake that the workspace is in use: it
looks once more before it refuses.

## 0.5.3 (2026-12-30)

Updating: no steps beyond the usual update. Nobody is signed out. Update every
copy on a computer; do not open an older Rapport while a newer one is open.

Just after you answer a question, you can click into a text field and type.
After a double click on an answer, the keyboard focus stays on the button that
asked (#233).

A finger resting on a question no longer presses what is behind it when the
question closes. A finger that was already down when a question opens does not
answer it.

A card's menu on the deal board and **Reset password** on the users page take no
press before they are in place (#255). In the Mac app they no longer cover their
button (#259).

**Back up now…** in the desktop app says what it saves and what it leaves out
(#247). If there is no Local Workspace on this computer yet, it says that there
is nothing to back up.

When the desktop app is not sure what is using the workspace, it says so and
asks you to look for another open window before you restart the computer (#250).

The guide:

- Installing and updating with Docker or Ruby now follow the latest release,
  with a check that stops you from putting an older version on newer data.
- New pages for Today, follow-up schedules and API tokens, new pictures, and a
  clear account of what is deleted and what can be brought back.
- The desktop app page is rewritten for everyday use: downloads, connecting to a
  server, what to do when a server won't open, and what a backup does and does
  not cover.

## 0.5.2 (2026-12-30)

0.5.1 was tagged but never released; 0.5.2 has everything listed under 0.5.1
below.

A double click on a question's button no longer also presses what is behind it.

## 0.5.1 (2026-12-30)

The desktop app no longer freezes when you export a CSV or download an attached
file. The file goes straight to your Downloads folder, under a new name if that
one is taken, and the folder opens to show it. Before, the app stopped
answering and saved nothing, in every release since 0.3.0 (#226).

Rapport now asks "are you sure?" inside its own page, with the same words, in
place of the browser's box. In the desktop app the old question did not work:
archiving several records at once went ahead without asking, and removing a
file, a timeline entry or a saved view did nothing. The question starts on
Cancel, so Enter, Escape and a click outside all mean no. Known limit: when the
0.5.2 desktop app is connected to a server older than 0.5.2, these questions on
a Mac are answered "no" without being shown, so update the server too.

"Back up now…" in the desktop app says in one sentence when it may not write to
the folder you chose.

When the desktop app is force quit or crashes, its server now stops too, and
opening the app again never starts a second one on the same data. On macOS and
Linux it also stops a server that an earlier version left running. If it cannot
be sure that is safe, and always on Windows, it starts nothing and says what to
do.

The Mac app no longer changes itself when it starts. Before, its signature no
longer matched after the first start.

A file the app does not use is no longer shipped with the desktop app.

An assistant connected with `bin/rapport mcp` no longer gets log lines mixed
into its answers in production, which could stop it from connecting on a system
without libvips.

The desktop app accepts only its own launcher address for this system. Any
other address on the launcher's host name is not opened, in the window or in
the browser.

The desktop app takes a server address only written out in full, such as
`https://rapport.example.org` or `https://rapport.example.org:8443`. A saved
server whose address it no longer accepts stays in the list, marked to edit or
remove, and is not opened. If it was the one in use, the app opens on the list
and waits for you to choose. Every other saved server works as before,
including `http://` ones on a private network. An address typed with another
full stop, such as `。`, gets a hint to use a period.

When the desktop app cannot read its list of saved servers, it keeps a copy as
`server-profiles.json.bad`, beside the list, before it starts a new one.
Before, the next change to the list wrote over it. The copy is of the last
list it could not read.

## 0.5.0 (2026-12-29)

Before you update:

- **Everyone is signed out once.** Sign in again with the same password. API
  tokens and inbound webhooks keep working (#199).
- **Take a backup first, and keep it.** To go back to the version you had after
  this update, stop rapport, restore that backup with the earlier version, and
  only then start the earlier version. Do not start the earlier version on the
  updated data. The
  [update guide](https://lipfordutch.com/rapport/docs/getting-started/updating/#going-back)
  has the steps in order. The same goes for the desktop app: do not open an
  earlier release of it on data this one has updated (#199).
- The image library is updated to image_processing 2.3.4, which clears two
  critical security advisories. Photos and logos look the same, except that new
  ones are no longer sharpened after they are resized. An install that runs
  outside Docker needs libvips 8.13 or later, as before (#200).

Desktop app:

- On a Mac, Local Workspace starts without Homebrew installed (#203).
- On Windows, Local Workspace starts, and background jobs run (#209).
- On Linux, Local Workspace no longer needs the OpenSSL version of the machine
  it was built on (#203).
- Installers are built only after the Rails and desktop tests pass on the
  commit being packaged (#206).

People and permissions:

- Resetting someone's password asks first, and says that it signs them out
  everywhere and that their API tokens keep working (#213).
- Deactivating a user asks first, and says that their API tokens are revoked
  for good (#201).
- Confirmations say what will happen before you remove a file or picture, make
  an owner a member, revoke a token, delete a webhook, connected app or view,
  or unlink a record, and whether it can be undone (#198).

Records:

- You can change a deal's owner directly on the deal page again (#194).
- Long text fields still show formatting such as bold, lists and links, but a
  `class` written in the text is no longer used when the text is shown. The
  stored text is unchanged (#202).
- After you forget or disconnect a connected app, a link request that was still
  waiting can no longer be approved. It shows as a plain address without its
  Approve and Decline buttons, and unlinking it says "Unlinked" (#198).
- A CSV import that is running when its upload turns a day old is no longer cut
  off. Before, it could fail without importing anything, or import every row
  and then say "That import has already been started." instead of showing its
  report (#188).

## 0.4.1 (2026-12-29)

Webhooks and the event feed (#183): a request that changes the same record more
than once, such as a bulk request with `atomic: true` that moves a deal twice,
now sends the events for every change, in order, each with the values and the
member at that point. Before, only the last change's events were sent, and
sometimes none: winning a deal and then saving it unchanged sent nothing. A
receiver can get more events for such a request than it did; requests that
change a record once are the same as before. Connected apps get each stage a
deal moved through as well.

Installing a pack with its sample data sends no events or webhook deliveries
for the sample records (#182, #183).

Signing in or opening an import no longer fails when another request removes an
expired upload at the same moment (#186).

Docker images leave out any `*.tar.gz` file in the rapport folder, so a backup
left there is no longer copied in. The backup, update and restore steps in the
docs now keep backups in `~/rapport-backups`, outside the folder. An image
built earlier still contains the backup it was built with; delete it (#190).

Unused code, icons and the Jbuilder gem are removed (#166, #171, #173, #175,
#178, #179). The screens, REST API, MCP tools and command line work as before.

Upgrading from 0.4.0 changes no database tables or settings.

## 0.4.0 (2026-12-29)

Check three things before you update:

- With Docker, move every `*.tar.gz` backup out of the rapport folder, for
  example to `~/rapport-backups` with mode 700, and save the backup for this
  update there too. The update and backup steps in the docs saved an
  unencrypted copy inside the folder, and building the image copies the folder
  into it. Delete any Docker image built while a backup sat there: the image
  contains it.
- With Docker, `.env` now sets `RAPPORT_PUBLIC_DISCOVERY`,
  `RAPPORT_API_RATE_LIMIT`, `RAPPORT_INBOUND_WEBHOOK_RATE_LIMIT`,
  `RAPPORT_EVENT_RETENTION_DAYS` and `RAPPORT_ALLOW_LOCAL_WEBHOOKS` (#158).
  `compose.yml` did not pass them to the container, so they had no effect. A
  value that was ignored applies from the next start.
- Outbound webhooks and connected apps never call a link-local or cloud
  metadata address, even with `RAPPORT_ALLOW_LOCAL_WEBHOOKS=1` or **Allow
  private addresses** on; those are for loopback, private and Tailscale
  addresses. IPv6 ranges that lead to an IPv4 address (NAT64, 6to4, Teredo) are
  refused as well, so a webhook that used one stops being delivered (#156).

API clients and webhooks receive events that used to be lost (#159, #174). An
upsert that changed an existing contact, company or deal, over REST or MCP,
sent no `.updated` event. A bulk request with `atomic: true` sent none for
updates, deal moves, wins, losses and reopenings, archiving and restoring,
completed, reopened and rescheduled tasks, or pinned activities. They now
arrive once the whole request is saved, and none do if it fails. Several
changes to the same record in one atomic request still send only the last
change's events.

Two copies of a lead from someone new, arriving at the same moment, make one
contact and, with automatic deals on, one deal (#159). A lead refused because
its contact is not valid no longer leaves a new company behind.

A restore signs everyone out: sessions in the backup are not brought back, and
a browser that was signed in before the restore has to sign in again. Session
ids start from a new random point instead of counting up from the backup, so
an old sign-in cookie cannot open someone else's session (#155).

The daily job deletes the responses kept for `Idempotency-Key` replays once
they expire, after 24 hours. Until now they stayed in the database for good
(#157).

Screens: the list of inbound webhooks no longer scrolls sideways (#162), the
value hint in the saved-view form is no longer cut off (#163), and a long email
address on a contact breaks after the @ rather than inside the domain (#164).

Six gems are updated for 14 security advisories: action_text-trix, Bootsnap,
Crass, Nokogiri, RDoc and rubyzip (#165).

Desktop installers for a release are built only when the Apple and Azure
signing credentials are present, and an unsigned Mac or Windows installer is
never published (#161).

Upgrading from 0.3.1 changes no database tables. Updating does not sign anyone
out; only a restore does.

## 0.3.1 (2026-12-24)

Inbound webhooks and repeat leads (#144): with **Also create a deal for each
lead** on, a webhook no longer opens a second deal while the contact still has
an open one that the same webhook opened. A resent lead or a second inquiry
goes on the contact's timeline, with any deal value that differs from the open
deal, and the reply's `deal_id` names the open deal. Once that deal is won,
lost or archived, the contact's next lead opens a new one. Deals added by
hand, opened by another webhook, or opened before this version do not count.
A payload that names a deal itself (`deal` or `deal_name`) still opens one
each time when automatic deals are off.

An existing inbound webhook's settings now offer **Also create a deal for each
lead** and its default pipeline, and the list of inbound webhooks shows whether
automatic deals are on (#145). Default tags and message logging are still set
when the webhook is created.

Signing in no longer lands on a page nobody opened: a link the pointer only
rested on while signed out is not remembered as the page to return to (#149).

Upgrading from 0.3.0 adds one column to deals; the database updates itself at
the first start.

## 0.3.0 (2026-12-21)

Owner-only permanent typed erase (#88): workspace owners can permanently erase
a contact, company or deal from **Erase permanently…** in the record's **...**
menu (while **Archive** stays the default for all members). A dedicated
confirmation page lists what will be unlinked (deals for a contact; contacts
and deals for a company — never silently destroyed) and what will be
permanently deleted (timeline entries, tasks, follow-up schedules, tags,
connected-app links and files/pictures), and requires typing `DELETE <name>`
before submitting (`RecordErase`). Search drops the erased record and its
deleted activities and tasks, reindexes unlinked children, purges orphaned
Active Storage blobs after commit, and emits a minimal non-PII `contact.erased`,
`company.erased` or `deal.erased` event. Regular members never see the action
and receive `403 Forbidden`; no REST API or MCP endpoint is exposed. Local CLI
owners can also run
`bin/rapport contacts|companies|deals erase <id> --confirm "DELETE <name>" --as <owner-email>`.

Search now finds open and completed tasks by title in the app, CLI, REST API
and MCP. Results open the linked record or Today for standalone tasks.

New saved views are private by default. Choose **Save for everyone** to share
a view with the team. Existing views and pack views stay shared. Creators and
owners can manage team views. Only the creator can access a private view.

Connected apps (Link v1, #86): an owner pairs rapport with another
self-hosted app that speaks Link v1, under **Workspace**, **Connected apps**,
with a one-use code; nothing about another app shows until then. With Cairn,
a deal or company links to Cairn projects and cards and shows a delivery card
(status, *12 of 18 done · as of 3 min ago*) loaded after the page and cached
5 minutes; a won deal can **Start Cairn project**; and Cairn's milestones
land on the deal's timeline as system entries written by Cairn. Linked deals
send `deal.won` (value only when the owner opts in), `deal.lost`,
`deal.reopened` and `deal.stage_changed` back. Pushes are Standard Webhooks
signed and checked (timestamp window, constant-time signature over the raw
body, dedupe by `webhook-id`); outbound calls are origin-only, SSRF-checked
after DNS, pinned, proxy-free and never follow redirects; credentials are
digests or encrypted at rest. Restoring a backup now pauses every connection
too. The Link v1 schemas, fixtures and signing vectors are pinned in the
repository and checked by the tests. See docs/guide/connected-apps.md and
docs/reference/link-v1.md.

Merging duplicate contacts and companies (#88): from a contact's or company's
**...** menu, or from the note a new record shows when it looks like one
already here, merge it into the record to keep. A preview shows each field
side by side and what will move; nothing changes until the box is ticked.
In one transaction (`RecordMerge`) the kept record keeps its values, fills its
blanks from the duplicate and keeps the duplicate's differing values and notes
under a dated "Merged from" heading in its notes; deals, timeline entries,
tasks, follow-up schedules, files, tags, the picture and, for a company, its
contacts move to it; the duplicate is deleted; the timeline gets a system
entry; and one `contact.merged` or `company.merged` event is emitted. Search
drops the duplicate and finds the kept record by every merged email, phone
(by digits too) and tag, as a rebuild would. Also
`bin/rapport contacts|companies merge <id> --into <id> [--dry-run]`.

Set `RAPPORT_URL` to add absolute record links to API and MCP results, the
event feed and outgoing webhooks (#86). Restoring a backup now pauses outbound
webhooks unless you pass `--keep-connections`. Signing out also clears any
legacy session cookie signed by this install.

Bulk actions on lists (v0.3 slice 2, #88): tick rows on the Contacts,
Companies or Deals list, or every row on the page, and a bar above the table
adds or removes a tag, archives (after asking) or restores them, and for
deals changes the owner or moves them to a stage of the pipeline shown. Each
record goes through the same model rules as a single edit (`BulkEdit`), so a
closed or archived deal keeps its stage and is named in the note as skipped;
stage moves land on the timeline and in stage history. Up to 200 records at
once.

Phone numbers by their digits (#88): search on the web, `bin/rapport search`
and the MCP `search` tool finds a formatted number from its digits alone, so
`5551234567`, `555123` or `1234567` finds "(555) 123-4567" or
"+1 555-123-4567". Contact and company phones and Phone-type custom fields are
indexed in a new `keys` column of the search index; the migration recreates the
index empty and the first search (or `bin/rapport search --rebuild`) refills
it. Creating, editing, clearing, archiving, restoring and deleting a record
leave the index exactly as a rebuild would.

Whole-app review of 2026-12-21 (#107 to #124, #129): every bug the review
found is fixed, the interface was gone over screen by screen, and the smaller
missing features were added. The plan and its decisions are in
`docs/features/review-2026-12-21/PLAN.md`. Packs are now `general` 1.5.0 and
`auto-dealer` 1.5.0.

### Added

Owners, lists and views:

- Contacts and companies can have an owner: set it on the form (a new one starts as yours) or in place on the record page, see it in the side panel, and pick **None** to leave it empty. The lists can show, sort, filter and group by owner; the filter offers **Me**, the companies list shows Owner by default, and **Change owner** works on picked contacts and companies. The general pack adds **My contacts** and **My companies** views.
- CSV import and export of contacts and companies carry `owner_email`; the command line, REST API (`owner_id`) and both MCP transports read and set the owner; MCP `describe_fields` lists the members an owner may be.
- The Filter menu and the saved-view form match the Value control and Condition list to the chosen field: a date picker with relative dates (`@today`, `@today-7`, `@today+7` and more), a number box for numbers and money, lists of stages, owners (with Me), pipelines, statuses, tags and select options, and Yes/No for checkboxes, with a plain-text fallback when JavaScript is off.
- The Columns menu on Contacts, Companies and Deals shows or hides any built-in or custom column (Name stays), saves the choice in a view, and resets to the default columns.
- A `Deal` filter on the owner's email (`owner_email`), for one member exactly.
- **Find duplicates** for contacts and companies (from the `⋯` menu on each list): likely duplicate pairs side by side, strongest match first, with **Merge…** and **Not duplicates**. Pickers and the duplicate warnings on the new-contact and new-company forms match phone numbers by their digits as well as email, website and name.

Deals, board and reports:

- Owners can add a pipeline on the Pipelines page with a name and its first stages, rename any pipeline (its key stays the same), and make any pipeline the main one.
- The deal board has an Owner filter (Everyone, Mine, or one member) beside the pipeline. Counts and totals follow it, and it stays in the address.
- Dragging a card on the board shows Won and Lost drop zones. Lost asks for the reason first, and suggests the reasons already used in the pipeline, most used first. The card's menu offers Mark as won and Mark as lost too.
- Every row of the report's stage, forecast, won-and-lost and lost-reason tables opens the deals list filtered to exactly those deals, with the same count. Reports can show everyone's deals, only yours, or one member's, and each table downloads as CSV.
- **Settings → General** sets the workspace currency (18 common currencies, USD by default). Every amount on screen, in report CSVs, in message templates and in `bin/rapport`'s printed output is written with it; values are never converted. `GET /api/v1/me` (`instance.currency`), `GET /api/v1/schema` and the MCP `describe_schema` tool name it; amounts stay plain numbers.

Today and tasks:

- A **Get started** panel on Today for new installs, ticking itself as contacts, deals, teammates and API tokens are added; each member can dismiss it, and members see a shorter list.
- A **Coming up** section on Today: open tasks due in the next seven days, grouped by day, in both Mine and Team.
- Optional **Time** (in the workspace time zone) and **Notes** on tasks, in the app, the `.ics` calendar feed, the command line, the REST API, MCP, CSV export and the OpenAPI document.
- An optional **Remind me** date in the activity composer makes a follow-up task about the record in the same submit.
- A searchable **About** record picker in the inline task form on the Tasks page.

Templates:

- Message templates can use your first name (`{{user.first_name}}`), your business (`{{business.name}}`, `{{business.phone}}`, set under **Settings → General**) and any custom field of the contact, company or deal by key (`{{deal.custom.vehicle_make}}`), written the way the record page shows them.
- The template preview lists every blank still in the text (a variable with no value, an unknown `{{…}}` or a `[fill-in]`) before Open in Mail, Open in SMS or Copy; afterwards, "Log this message" logs the sent text on the timeline in one click. `render` on the command line, the REST API and MCP returns `unfilled`, the list of what is still blank.
- The template form lists every merge variable, custom fields included, and inserts one at the cursor with a click. Templates can be searched and filtered by kind, and the picker lists templates of the kind chosen in the composer first, with a search box when there are more than eight.

Settings and getting around:

- One **Settings** entry in the sidebar opens a page of sections (General, Users, Custom fields, Pipelines, Packs, API & Agents, Webhooks, Connected apps); members see the sections they may use. Old addresses keep working.
- `?` lists the keyboard shortcuts of the page.
- Choose Member or Owner when adding someone on the Users page.

Inbound webhooks, CSV and packs:

- "When the contact already exists" on each inbound webhook: fill blank fields only (default), leave the contact as it is, or replace with what was sent. An inbound webhook's default owner also owns the contact and company a lead creates, and fills a matched one that has no owner.
- A copy-and-paste HTML form for a website on each inbound webhook without a signing secret.
- CSV import detects semicolon-separated and tab-separated files from the header row and shows which separator was read on the mapping step.
- `bin/rapport pack validate` refuses custom field keys that collide with core record columns and reports pipeline keys already owned by an installed pack; `pack export` records the primary pipeline (`primary: true`); `pack install <name>` takes a pack's name from `pack list`.
- Both packs' samples ship with open tasks, timeline entries of every kind, real stage-move history for Reports, and dates relative to install day (`today`, `today-N`, `today+N`), so Today, dated views and reports are populated on a fresh install.

Command line:

- `bin/rapport user role <email> owner|member`, `user deactivate <email>` and `user reactivate <email>`, with the Users page's rules. `user add` makes the first account an owner.
- `bin/rapport help` explains local and remote mode and marks local-only commands.
- A restore lists the API tokens and inbound webhooks that are active again in the restored data.

Desktop app:

- Plain `http://` server profiles for localhost, private LAN ranges and Tailscale (`100.64.0.0/10`, `*.ts.net`), after confirming an unencrypted-connection warning.
- CSV exports and file downloads go through the system save dialog.
- **Show data folder** and **Back up now…** in the **Workspace** menu.
- Release builds verify the portable Ruby download against pinned SHA-256 checksums; CI runs `cargo check` and `cargo test` when `desktop/` changes.

Documentation:

- A Webhooks page in the user guide, and every environment setting the app reads on the Settings reference page.

### Changed

- Updated is no longer a default list column; sort by it or pick it in a view to show it. Empty cells in lists and tables are blank instead of "None"; detail pages keep "None".
- On Deals, the board, the new-deal form and Reports, the pipeline is a select in the page heading instead of a row of tabs. The Views menu and the sidebar offer a pack's deal views only on that pack's pipelines.
- Open stages in lists are plain text, without the grey dot, and every sortable column heading shows an arrow on hover and focus.
- Filter values that do not fit their field are refused beside the field when adding a filter or saving a view; filter chips read naturally ("Expected close is before Jan 5, 2027", "Owner is me"). A date filter on a moment, such as "Closed is greater than 2026-01-31", counts whole days in the app's time zone.
- The saved-view form is compact: typed filter rows, sort and grouping together, and a grid of built-in and custom columns.
- Open tasks on the Tasks page are grouped into **Overdue**, **Today**, **This week** and **Later**, sorted within each day by time of day, with one inline form. Today's task rows show one date per row with the linked record beside the title, and the four tiles collapse into one summary line on phones. "You are caught up" no longer appears on an install with no contacts and no deals.
- A board with no deals shows its columns open with "No deals yet" and an Add a deal button. Board cards show the owner as an avatar alone; after a move, focus stays on the moved card and screen readers hear where it went.
- A record's notes field is called "About this contact" (or company), so it is not confused with a logged Note. Form buttons read "Add deal", "Save deal", "Add contact" and so on. On a deal form, field groups from a pack that does not own the deal's pipeline start folded.
- The weighted forecast tile on Reports always shows, and explains why it is empty when no stage has a probability.
- Search results show a clean summary for each record type and a labelled "Matched in" line when the match came from a custom field, tag or notes, never raw index text or external ids. An empty search shows what can be searched and the shortcuts.
- The theme switch (Light, Dark, System) is on your account page; the sidebar footer no longer shows the pack name.
- Packs lists each pack once, installed first, with Reinstall / update on its own card. Connected apps starts with two choices, "I have a code from the other app" and "Make a code for the other app"; network options sit under Advanced. Users, Webhooks, Inbound webhooks and API & Agents share one layout.
- `/api/v1` and `/mcp` refuse a JSON body over 1 MiB from its `Content-Length`, before parsing (`413`; file uploads keep their 25 MB limit). API and MCP rate limits count per member across all of a member's tokens.
- `--all` on `contacts|companies|deals|tasks|activities list` lists every record, archived (or done) ones included, page after page.
- A deal value shared with a connected app carries the workspace currency instead of always USD.
- The documentation matches the app: settings, lists and their Views and `...` menus, typed filters and columns, owners, duplicates, tasks, the board, pipelines, currency, templates, webhooks, the command line's local and remote mode and the desktop app, with new screenshots.

### Fixed

Inbound and outbound webhooks:

- A lead sent to an inbound webhook no longer overwrites an existing contact or company. It matches by email (a company by website or name, never by an `external_id` in the payload) and by default only fills fields that are empty. Whatever was sent is kept as a note on the contact's timeline.
- Signed inbound webhooks refuse a request whose `X-Rapport-Timestamp` is missing or more than five minutes old, so a captured request cannot be replayed. Webhooks made before this release keep accepting the old signatures until "Accept legacy signatures" is turned off.
- The inbound endpoint refuses an oversized body, or an unknown token, without reading the body into memory. Inbound webhook and calendar feed tokens no longer appear in the request log.
- A delivery whose host does not resolve is retried instead of failing for good; outbound webhooks also refuse NAT64, 6to4, IPv4-compatible and discard-only addresses.
- Events raised while an outbound webhook is paused, including after a restore, are held and sent in order on resume instead of being dropped; the webhook's page says how many are waiting. Delivery logs are pruned with events, after `RAPPORT_EVENT_RETENTION_DAYS`.

Erase and merge:

- Permanent erase scrubs earlier event feed rows, webhook delivery logs and connected-app outbox entries for the erased record and its deleted activities and tasks, and tells connected apps the link was removed.
- Merging contacts or companies no longer doubles follow-up schedules running on both records, and no longer fails on a custom field value that is no longer valid (it moves to the "Merged from" notes). Old links to a merged record redirect to the survivor, and command line, REST API and MCP lookups say which record it was merged into.
- Merge and erase confirmation forms guard against a double submit and redirect cleanly when already done; the merge preview formats dates and yes/no fields consistently.
- Deactivated members can no longer be made the owner of a task or deal.

Lists and filters:

- A "contains" filter, and the contact and company pickers, find `%`, `_` and `\` as typed instead of treating them as wildcards.
- "Contact is empty" and "Contact is not …" on deals include deals with no contact; "Owner is not me" includes records with no owner.
- A filter whose value does not fit its field says so above the list, and in the command line, API and MCP notes, instead of being silently ignored.
- The contacts, companies and deals lists show their default columns on a 1280 px laptop; long values end in "…" with the full value on hover. Ticking a row no longer pushes the table down. Long names on phone lists end in an ellipsis.
- An inline edit refused because of a linked record now says why.

REST API and MCP:

- Concurrent requests with the same `Idempotency-Key` reserve the key before running and return `409` while in progress, instead of creating duplicates or returning `500`. Concurrent contact and company upserts no longer create duplicates.
- List endpoints and company timelines page by keyset cursor, so archiving, merging or erasing between pages never skips or repeats a record (old offset cursors are accepted for one more release).
- `GET /api/v1/events` echoes `since_id` as `next_since_id` on an empty page instead of `null`, and gives an `epoch` (also on `GET /api/v1/me`) so a poller can tell a restore happened.
- A `custom` that is not an object, an unparseable `occurred_at`, `tags` that are not strings and impossible dates such as `2026-02-31` are refused with `422` over REST, MCP and per item in `/api/v1/bulk`.
- Unknown `/api/v1/*` paths and unsupported methods return `404` `application/problem+json` instead of HTML.
- The OpenAPI 3.1 document at `/api/v1/openapi.json` matches the live API: request bodies, `200`/`201` upsert responses, real field types and the error responses.

Command line, backup and restore:

- A restore refuses while `bin/rapport mcp` is running on the same data folder, and says what is running. After a restore, new events never reuse an id a poller has already seen, and the events feed starts a new epoch.
- After `bin/rapport login`, the commands `import`, `export`, `backup`, `restore`, `pack`, `user`, `token` and `mcp` no longer quietly work on local data: they refuse and say how to run them locally (`RAPPORT_LOCAL=1`, which the Docker image sets). `RAPPORT_URL` without a token never means remote mode.
- Command-line lists say when there are more records and give the next `--offset`; a `--limit` outside 1 to 200 is refused.
- `bin/rapport login` saves nothing unless the server is rapport, warns about plain `http` to another computer, and never leaves the config file readable by others.
- Remote lists show names instead of `contact#12`; an HTML error page prints one line; `token create --expires 2027-01-01` works and a past time is refused; `today` shows money as money; an empty search is refused.
- Database files are created readable by their owner only (0600). `db/schema.rb` matches a fresh migrate, and the acceptance checks it.

Packs and CSV:

- Reinstalling or upgrading a pack keeps in-app edits to pipeline names and custom fields (label, required, group, position, added options) and only adds the pack's missing options.
- Export to CSV and import back round-trips values starting with `+`, `-`, `=`, `@`, a tab or a carriage return (such as international phone numbers).
- Invalid UTF-8, a byte-order mark and deeply nested YAML in pack files give clear validation errors instead of stack traces.
- The auto-dealer pack's templates no longer send raw `{{store}}`, `{{salesperson}}` or `{{vehicle}}`: they fill in from the business, the member and the deal, and what only you can know is a `[fill-in]`.

Pages:

- A member who opens an owners-only page gets a page that says so, names the owners and links back, instead of the browser's error page. Error pages are rapport's own; a record that does not exist shows a not-found page inside the app.
- A click or key press right after a page loads is no longer lost.
- Task row controls (checkbox, Tomorrow, Next week, edit) are at least 44 px on phones, and Today, Tasks and deal pages no longer scroll sideways there.
- The phone stage picker's counts update after a move on the board; a wide board no longer makes the whole page scroll sideways.
- The Packs page no longer lists an installed pack twice; the photo field on a new contact or company no longer shows two placeholder circles.

For contributors:

- Browser tests no longer fail at random (#129): Chrome's password warning after a sign-in swallowed the next clicks, a merge test acted on a page that was being replaced, and a settings test could pick a hovered menu's button. They no longer retry a failure unless `RAPPORT_SYSTEM_TEST_RETRIES=1` is set, and `RAPPORT_SYSTEM_TEST_CPU_THROTTLE=6` runs the browser six times slower to bring out a test that acts too early.
- The 10,000-row import test's time limit is 300 seconds (`RAPPORT_IMPORT_SECONDS_LIMIT`), so the acceptance passes on a busy machine.

Connected apps and desktop:

- The desktop app's Local Workspace runs background jobs, so webhooks, connected-app deliveries and daily events happen while the app is open.
- A second Cairn project can be started when a deal is reopened and won again.
- A paired app needs a member's approval before it can link itself to an unlinked deal or company, read its preview or receive its events.

## 0.2.3 (2026-12-15)

Desktop app, AI-forward API/MCP/webhooks, pipeline foundations, and UX hardening:

1. **Desktop app (macOS, Windows & Linux):** Tauri v2 desktop wrapper bundling
   portable Ruby 3.4 and the Rails app, launching Puma directly on localhost,
   with automated signed/notarized macOS `.dmg`, Azure-signed Windows NSIS
   `.exe`, and Linux `.deb`/`.AppImage` release builds.
2. **DomainEvent outbox, webhooks & remote CLI (#85, #93):** Transactional
   `DomainEvent` outbox, HMAC-signed outbound webhooks with delivery retries,
   inbound webhook ingestion, and remote CLI support over HTTP API tokens.
3. **Timeline pagination & searchable pickers (#94):** Paginated record
   timelines and searchable contact/company combobox pickers.
4. **Pre-release P0 hardening & bug sweep (#81, #82, #89, #90):** Team account
   management polish, My Work default landing, mobile UX improvements, and
   edge-case fixes.

AI-forward connectivity P0 (M19–M21, #84):

1. **API & Agent tokens (M19):** `ApiToken` (`rap_` prefix + 256-bit random token shown once, SHA-256 digest at rest, `read_only`/`read_write` access levels, optional `agent_label` and expiration, 1-minute debounced `last_used_at`, automatic revocation on `User#deactivate!`), `TokenAuthentication` with configurable per-minute rate limiting, `bin/rapport token create|list|revoke`, **Settings → API & Agents** UI with copy-paste Claude Code, Codex, `.mcp.json`, CLI, and `curl` snippets, and zero-PII public discovery at `GET /llms.txt` and `GET /.well-known/rapport.json` (disableable via `RAPPORT_PUBLIC_DISCOVERY=false`).
2. **Remote Streamable HTTP MCP & tool parity (M20):** Stateless `POST/GET/DELETE /mcp` endpoint over the `mcp` gem's `StreamableHTTPTransport` with per-request server construction and JSON-RPC 2.0 pre-transport error frames (keeping `bin/rapport mcp` stdio first-class); full v0.2.2+v0.3 tool parity (`describe_schema`, `get_today`, `get_report`, `render_template`, `start_schedule`, `stop_schedule_run`, `advance_deal`, `reopen_deal`, `reopen_task`, `reschedule_task`, `archive_record`/`restore_record`, `pin_activity`, `delete_activity`, `upsert_record`), MCP Resources (`rapport://schema`, `rapport://today`, `rapport://records/{type}/{id}`, `rapport://templates/{key}`), MCP Prompts (`daily_briefing`, `draft_followup`, `prep_for_call`), structured error payloads, and consistent `{ data, pagination, notes }` list responses.
3. **REST/JSON HTTP API v1, OpenAPI 3.1 & `skill.md` (M21):** `/api/v1` with RFC 9457 `application/problem+json` errors, opaque Base64 cursor pagination, canonicalized `Idempotency-Key` replay/conflict detection, full resource endpoints (including rolled-up company timeline, deal stage history, multipart file upload/sandboxed download, and 100-op `bulk` with optional `atomic: true`), dynamic `GET /api/v1/openapi.json` (OpenAPI 3.1), and dynamic `GET /api/v1/skill.md`.

Pipeline foundations and duplicate protection (#83):

1. **Expected close is built in:** a date on every deal (form, inline edit,
   list, sort, filters, grouping, CSV, CLI and MCP) with a forecast by month on
   Reports. The general pack's custom field of that name is migrated, with its
   values and the views that use it.
2. **Stage history:** every stage a deal enters is recorded with who moved it,
   when, and by which agent. Reports shows conversion and average stay per
   stage, unaffected by renaming one.
3. **Pipelines page (owners):** add, rename, reorder, hide and weigh stages in
   the app, in place of the forms on Packs. Installing a pack again never
   changes a stage that is already there; it only adds the missing ones.
4. **Honest forecasts:** both packs ship probabilities and rotting limits for
   new pipelines (`general` 1.2.0, `auto-dealer` 1.3.0). With none set, Reports
   links to the stage editor instead of repeating the open total.
5. **Fewer duplicates:** an import without a matching `external_id` matches
   contacts by email and companies by website domain or name, and adding one by
   hand that is already here says so without getting in the way.

## 0.2.2 (2026-12-08)

Sticky CRM workflows, Today command center, task schedules, templates, reports,
and richer custom fields (M14–M18, PRs #76–#80):

1. **Activities & tasks ergonomics + `.ics` feed (M14, #76):** Edit and delete
   own non-system activities, pin up to 3 notes per record, unified Company
   activity roll-up (rolling up linked Contact and Deal activities with a
   toggle), full Task editing and 1-click snooze/reschedule (`Tomorrow` /
   `Next week`), and a private tokenized `.ics` calendar feed per user.
2. **Today command center & deal rotting (M15, #79):** Upgraded `/attention`
   into **Today** with pipeline/won/task/rotting summary tiles, rotting-deals
   queue, taskless-deals queue, and a recent team activity stream; optional
   `rotting_days` per stage (pack- or owner-configurable) with amber `Idle` and
   red `Rotting` badges across board cards, deal lists, and deal headers.
3. **Interactive message templates (M16, #78):** Full CRUD and archiving on
   `/templates`, safe plain-text merge variables (`{{contact.*}}`,
   `{{company.*}}`, `{{deal.*}}`, `{{user.*}}`), and a **"Use template"**
   picker inside the activity composer with Insert, Copy, `mailto:`, and `sms:`.
4. **Follow-up task schedules (M17, #80):** Trade-free `TaskSchedule` and
   `ScheduleRun` models, `/schedules` management, start/stop controls on Deals
   and Contacts, automatic `on_won`/`on_lost` triggers, template badges on
   scheduled tasks, `schedules.yml` support across pack validation/install/export,
   and `unsold`/`sold` schedules shipped in the `auto-dealer` pack (`v1.2.0`).
5. **Reports & richer custom field types (M18, #77):** Lightweight `/reports`
   page with pure SQL + inline SVG/CSS charts (pipeline funnel, weighted
   forecast via optional stage `probability`, Won vs. Lost by month, lost
   reasons, team activity volume) and seven new custom field types (`textarea`,
   `currency`, `url`, `email`, `phone`, `checkbox`, `multi_select`) wired across
   web, views, CSV, packs, CLI, and MCP.

## 0.2.1 (2026-12-08)

Visual modernization, live-usage fixes, and pack-format enhancements (M9–M13,
PRs #71–#75):

1. **Visual foundation (M9, #71):** Architectural Mineral & Prussian Ink palette
   in light and dark mode with elevation tokens (`--shadow-xs` to `--shadow-lg`),
   4-tier button hierarchy, sticky `240px` scrollable sidebar with app version
   under the `rapport` wordmark (removing the confusing pack version from the
   footer), elevated menus with click-outside/`Esc` dismissal, upgraded search
   palette, and framed sign-in/setup card.
2. **Tables, toolbars & dates (M10, #72):** Full-row clickable tables across
   Contacts, Companies, Deals, Needs attention, and linked tables; quiet
   secondary links and clean scheme-stripped website labels; Import/Export CSV
   grouped into a compact `⋯` More menu; web dates now respect the configured
   and browser time zone, always show the year (`Dec 8, 2026`), and default to
   12-hour time (`Dec 8, 2026 · 2:29 AM`).
3. **Saved views & `last_activity_at` (M11, #74):** Delete and duplicate saved
   views, collapsible record-type-grouped Saved views in the sidebar with `+`
   and per-view menus, compact `Views ▾` index dropdown, `last_activity_at`
   tracking on contacts/companies/deals, relative date offsets (`@today-3`,
   `@today+7`), and `group_by` view headers with counts and deal value totals.
4. **Photos, logos & file attachments (M12, #73):** Authenticated Active
   Storage contact photos and company logos (PNG/JPEG/WebP, SVG refused,
   dark-mode-safe `--surface-logo` tile, live preview + header popover), fixed
   punctuation-stripped monogram fallback (`Alder & Pine Studio` → `AP`), and
   general business file attachments on Contacts, Companies, and Deals.
5. **Workspace, stage bar, deal board & hidden stages (M13, #75):** Wider
   `348px` detail rail with collapsible custom field groups and compact empty
   notes; upgraded deal stage bar with auto-submit dropdown; optional
   `hidden: true` pipeline stages; elevated activity composer and compact system
   timeline lines; full-height Deal Board columns with collapsible empty stages,
   full-card clicks, owner avatars, and "No next task" hints; 2-column Packs
   catalog grid.

## 0.1.2 (2026-12-05)

Fixes from the second sceptical review of 0.1.1 on macOS (issues #45 to #58,
labelled `skeptic`) and maintainer decisions from that review.

Behaviour changes:

1. Running-server check for `restore` now follows the data folder via an
   exclusive `flock` on `server.lock` inside `RAPPORT_DATA`, replacing the
   checkout pid-file check. A server on one data folder no longer blocks a
   restore into another, and a crashed server releases the lock automatically.
   The restore holds the lock itself while it replaces the data.
2. When `RAPPORT_TIME_ZONE` and `TZ` are unset, "today" now defaults to the
   machine's time zone (from `/etc/localtime`), falling back to UTC. Docker
   containers run in UTC and still need `RAPPORT_TIME_ZONE`.
3. Text length limits enforced across models and packs: 200 characters for
   names, titles, keys, labels and other one-line fields (64 for tags);
   100,000 characters for notes, activity bodies, template bodies and custom
   text fields. The limits apply when a field is written: a record that
   already holds a longer value can still be archived, moved and edited
   elsewhere.
4. Imports now count matching rows that change nothing as `unchanged` instead
   of `updated` (CLI import, `--dry-run`, and the web preview and done pages),
   including deal rows whose status, lost reason and closing date already match.
5. A missing `--as` / `RAPPORT_USER` on a write command now exits 2 (usage),
   while an unknown or deactivated member stays 3 (not found). `pack export`
   refusing a non-empty folder now exits 1.

Bug fixes:

6. `scripts/accept.sh` now runs both `bin/rails test` and `test:system` with
   `TMPDIR=/tmp` when `TMPDIR` is long, and stops its production server cleanly
   under Bash 3.2 without leaking a process.
7. Deal `value` is bounded to `decimal(14, 2)` and refuses infinite, `NaN` and
   oversized values on every surface.
8. Non-finite JSON numbers (`1e400`, `-1e400`, `NaN`) in number custom fields
   are refused before JSON encoding can turn them into null, leaving stored
   values unchanged; `-9223372036854775808` is accepted.
9. A nonexistent `company_id` on contacts or deals (`99999`, `-1`, `abc`) is a
   "Company must exist" validation error on create and update; blank still
   clears it.
10. Record CLI commands print one sentence without a `NameError` backtrace when
    Rails fails to boot.
11. CLI commands that need the database refuse an unprepared data folder with
    one sentence and leave no database file behind; `restore` treats a
    schema-less SQLite file as empty.
12. Every MCP tool rejects unknown arguments with `isError: true` naming the
    argument; an MCP request line over 4 MB prints the reason on stderr and
    exits non-zero.
13. Tasks require their subject to exist whenever a subject type or id is given.
14. Dot-files (`.DS_Store`, `._*`) in a pack's `templates/` and `sample/` are
    ignored on load, validate, install and export, and a folder holding only
    dot-files is treated as empty by `pack export`.
15. Tag names are NFC-normalized before comparison and storage on every surface
    including import.
16. Other fixes: `bin/setup` checks the Ruby version first; `--help` after
    valueless flags prints usage and exits 0; `pack install --primary` prints a
    note when another pack owns the pipeline; `deals create` requires
    whole-number `pipeline_id`/`stage_id` and names unknown stages; backup
    reports read-only data folders accurately, `restore -` names standard input
    in errors, and AppleDouble (`._*`) archive members suggest
    `COPYFILE_DISABLE=1 tar`; stale CSRF tokens while signed in redirect back
    with a message; abandoned import uploads are swept on import page visits
    and at sign-in; docs updated for macOS Ruby, GUI MCP clients, cron `PATH=`,
    per-account sign-in limits and `updating.md --force`.

## 0.1.1 (2026-12-05)

Fixes from the first sceptical review of 0.1.0 (issues labelled `skeptic`),
and from an independent read of those fixes. No new features.

1. First-run setup: two requests at once can no longer create two owners.
2. Signing in or out empties the browser session, so an import one person
   started is not shown to the next person on the same browser.
3. Sign-in attempts are limited per account as well as per address.
4. A member deactivated while `bin/rapport mcp` is running can no longer read
   or write through it.
5. `restore --force` over a damaged database works; it keeps the damaged files
   in a `pre-restore-<time>-damaged` folder. A running server is refused with
   or without `--force`.
6. `backup` refuses to write over the database or an upload, stages its
   snapshot beside the archive, and reports file errors as one line.
7. `pack export` of a setup with pipelines from several packs is named
   `custom-pack` (or `--name`) and installs over a fresh install; views that
   depend on a retired field are left out and named.
8. `export --view` takes `--as` (or `RAPPORT_USER`) for `@me`.
9. A deal created with an unknown `pipeline_key` or `pipeline_id` is refused.
10. Timeline entries written by rapport (stage moves, won, lost) cannot be
    edited through the command line or MCP.
11. An archived deal cannot be moved, won, lost or reopened until restored,
    by any route including an import; reopening an open deal is refused.
12. A number too large to store in a number field is refused.
13. List pages no longer scroll sideways when the row of view tabs is wider
    than the window.
14. Every command prints its own usage for `--help` and exits 0.
15. Sign-in returns only to a page that was asked for, never to a background
    fragment; a sign-in request whose fields are not text is turned away instead of
    failing; `pack install --primary` never promotes a pipeline another pack
    owns.

## 0.1.0 (2026-12-04)

The first version: every feature marked v1 in `docs/PLAN.md` §3, each passing
`scripts/accept.sh` on Linux and macOS. An early release: it is new, no team
has used it for real work yet, and bugs are expected. Keep backups.

1. Sign-in with local accounts; the first run creates the owner, and the owner
   manages members (add, reset password, deactivate).
2. Contacts and companies: list, detail, create, edit, archive and restore.
3. Deals in a pipeline: a board by stage and a list, moves between stages, won
   and lost (with a reason), reopening; pipeline tabs when a pack adds its own
   pipeline, a primary pipeline, and archiving an unused one.
4. Activities (call, note, meeting, message) on any record, as a timeline.
5. Tasks with due dates and an owner, and a "Needs attention" list of overdue
   and due-today tasks and deals with no open task.
6. Typed custom fields (text, number, date, single-select) and tags on every
   record, grouped in forms and detail pages.
7. The pack format: pipelines, custom fields, default views, message templates
   and sample data in plain files, validated before install.
8. Installing a pack into an empty or existing install, additively and
   idempotently, from the Packs page, the first-run screen or
   `bin/rapport pack install`; exporting the current setup as a pack.
9. Saved views: filters (including on custom fields, tags, `@me` and `@today`),
   sorts and columns, shown as tabs on each list.
10. Full-text search across contacts, companies, deals and activities, from a
    dialog on every page (`/`, `Ctrl K`) and `bin/rapport search`.
11. CSV import with column mapping and a preview, matched by `external_id`;
    CSV and JSON export of every list.
12. The general pack (a plain sales pipeline), installed by default.
13. The auto-dealer pack with an invented sample store, built from published
    sources and not yet used by a dealership (`packs/auto-dealer/SOURCES.md`).
14. A command line (`bin/rapport`) and a stdio MCP server (`bin/rapport mcp`)
    so an agent can read and write records through the same rules as the web UI.
15. A Dockerfile and compose file, a deployment guide for a Cloudflare Tunnel
    or a reverse proxy (`docs/DEPLOY.md`), production settings from the
    environment, and `bin/rapport backup` and `restore`.
