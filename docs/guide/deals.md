# Deals and pipelines

A **deal** is a sale you are working on. It has a name, a contact (and so,
usually, a company), a value, an owner, and a **stage** in a **pipeline**:
the ordered steps a sale goes through. The general pack's pipeline has four
stages: Lead, Qualified, Proposal, Negotiation.

**Won** and **lost** are not stages. They are how a deal ends, so a deal can
be won from any stage, and a lost deal keeps the stage it reached.

## The board

**Deals**, then **Board**, shows the open deals of one pipeline as columns,
one per stage, with the number of deals and their total value at the top of
each. Amounts are written in the workspace currency, which an owner sets in
[General settings](../reference/settings.md#in-the-app).

![The deal board of the general pack's sample data: the Owner filter set to Everyone beside List and Add a deal; one deal in Lead, two in Qualified, two in Proposal and one in Negotiation, each card with the deal name, contact, value, the owner's avatar and, where it applies, Idle and No next task](../assets/screens/deal-board.png)

The **Owner** list beside the pipeline shows **Everyone**'s deals, only
**Mine**, or one member's; the counts and totals follow it, and the choice
stays in the page's address, so a link to it opens the same board.

Move a deal to another stage in either of two ways:

- **Drag** its card to another column.
- Open the card's **...** menu, pick the stage under **Move to**, and press
  **Move**. This works from the keyboard and on a touch screen.

To close a deal from the board, drag its card: **Won** and **Lost** appear at
the foot of the window while you drag. Dropping on **Won** marks the deal won;
dropping on **Lost** first asks for the reason. The card's **...** menu has
the same **Mark as won** and **Mark as lost** (with its **Lost reason**). A won
or lost deal leaves the board.

After a move the moved card keeps the keyboard focus, and a screen reader
hears "Moved *deal* to *stage*".

Click anywhere on a card to open the deal. The avatar at the foot of a card is
its owner (point at it for the name). A card says **No next task** when no
open task is planned for the deal.

An empty stage folds into a slim rail with its name running down; you can
still drop a card on it, and its arrow opens it. A hidden stage stays on the
board only while deals sit in it. A board with no deals at all shows every
column open, with **No deals yet** and an **Add a deal** button in the first.

On a narrow screen the board shows one stage at a time; the **Stage** list
above it picks which.

**List** switches to the table of deals, and **Board** back.

## The list

The deals list has tabs for **Open**, **Won**, **Lost** and **Archived**
deals, then the **Views** menu of [saved views](saved-views.md). It has the
same Filter, Tag, Columns and Save view buttons as the
[contact list](contacts-and-companies.md#the-lists), and **Import CSV** and
**Export CSV** in its **...** menu.

Pick deals with the boxes beside their names to
[change many at once](contacts-and-companies.md#changing-many-at-once). As
well as tags and archiving, the bar offers:

- **Change owner**: hand the picked deals to another active member.
- **Move to stage**: one of the stages of the pipeline you are looking at.
  Each move is recorded on the deal's timeline and in its stage history, as
  a move on the deal's page is. A won, lost or archived deal keeps its stage;
  the note after **Apply** names each deal skipped and why.

## Adding a deal

Press **Add a deal** on the board or the list, on a contact's or company's
page, or press ++c++. A deal needs a **Name** and a **Contact**. The
**Company** fills in from the contact's company when left empty. Pick the
**Value**, the **Expected close** date if you have one, the **Owner** (the
member responsible) and the **Stage**; the
deal goes in the pipeline you are looking at. Press **Add deal** to save it
(**Save deal** when editing).

An [inbound webhook](webhooks.md#inbound-taking-leads-in) can also open a deal
for each lead it takes in. A lead from a contact who still has an open deal
from the same webhook opens no second one; its message goes on the contact's
timeline.

Custom fields a pack adds for its own pipeline start folded on a deal in
another pipeline: the group shows its name and how many fields it has, and a
click opens it. A group with a value, or a required field, is always open.

## A deal's page

![A deal's page: the stage bar shows stage 4 of 4, Negotiation, with the Move to stage list, Mark as won and Mark as lost; below are the activity box, one open task due today, and the timeline starting with a stage move](../assets/screens/deal-stage-bar.png)

The **Stage** bar at the top shows how far the deal has come ("Stage 4 of 4 ·
Negotiation"). Under it:

- **Move to stage**: pick any stage of the deal's pipeline and the deal
  moves there at once.
- **Advance to** *next stage*: one step forward. It is not shown at the last
  stage.
- **Mark as won**.
- **Mark as lost**: asks for a **Reason**, which is required. The box
  suggests the reasons already used in this pipeline, most used first, and
  takes any other text. The reason shows on the deal and in the **Lost** tab;
  reports count reasons that differ only in capitals or spaces as one.

A won or lost deal shows its outcome and date instead, with **Reopen** to put
it back in play at the stage it had.

Each move, win, loss and reopening is written to the deal's
[timeline](activities.md) with who did it and when, such as "Moved from
Proposal to Negotiation".

The left column has the deal's **Details** (value, expected close, status,
stage, contact, company, owner, pipeline, dates), its **Tags** and custom fields. As on a contact,
click a value to change it in place.

The **...** menu beside **Edit** lets any member **Archive** or **Restore** the
deal. Workspace owners also see **Erase permanently…** at the bottom of the
menu, which opens a confirmation page listing the deal's timeline entries,
tasks, follow-up schedules, tags, connected-app links and files that will be
removed, and requires typing `DELETE <deal name>` before erasing (see
[Erasing permanently](contacts-and-companies.md#erasing-permanently-owners-only)).

## Deals that have gone quiet

A stage can have a **rotting limit**: the number of days a deal may sit in it
with no call, note, meeting or message before rapport flags it. Owners set
them on the [Pipelines page](#changing-a-pipelines-stages). A blank stage never
rots.

The clock starts from the deal's last member-written activity, or from when
the deal was made if it has none; stage moves and other system entries do not
reset it. Once a deal has gone longer than its stage allows, the board card,
the deals list and the deal's page show **Idle · 12d** in amber; at twice the
limit it turns red, **Rotting · 24d**. Logging an activity on the deal clears
it. Won, lost and archived deals never rot. [Today](tasks.md#today) lists every
rotting deal.

## Changing a pipeline's stages

Owners open **Settings**, **Pipelines**. Each pipeline lists its stages:

- **Rename** a stage by typing over its name. Set its **Probability**, the
  chance a deal in it is won, and the days it is **Rotting after**. **Save
  stages** keeps every change in that pipeline.
- **Up** and **Down** change the order, which is the order of the board.
- **Hide** takes a stage off the board and out of the stage lists once no open
  deal is in it. Deals closed there and the reports keep it, and **Show**
  brings it back. A stage is never deleted.
- **Add stage** puts a new one at the end.

What you change here stays. Installing or updating a pack later adds the
stages it has that you do not, and leaves yours as they are.

## More than one pipeline

A second way of selling, such as renewals or projects, gets its own pipeline.
Owners add one at the foot of the **Pipelines** page, under **Add a
pipeline**: a **Name** and its **First stages**, one per line, then **Add
pipeline**. It belongs to no pack
and shows "made in rapport"; add, rename, reorder and hide its stages like any
other. A pack can also add its own pipeline. When there is more than one, the
board, the deals list, the new-deal form and Reports have a **pipeline
select** at the top right, beside the page's buttons: pick a pipeline and the
page shows it. It is the same select on a phone. Each deal stays in the
pipeline it was made in.

On a list or board for one pipeline, the **Views** menu and the sidebar's
saved views for deals leave out the views a pack made for another pipeline;
pick that pipeline to see them. Views members made are offered on every
pipeline.

The **main pipeline** is the one the board and new deals open on. Owners
manage pipelines on the **Pipelines** page:

- **Pipeline name** renames it; **Save stages** keeps the new name. Its key
  (shown under the name, such as `renewals`) never changes, so saved
  addresses, views and the command line (`--pipeline renewals`) keep working,
  and installing a pack again never renames it back.
- The main pipeline is marked **Main**. **Make main** moves another one to the
  front. Installing a pack with **Make this the main pipeline** ticked does
  the same for that pack's pipeline.
- **Archive** hides a pipeline you do not use from the pipeline select and forms. It is
  refused while the pipeline still has open deals. Its won and lost deals
  stay readable through **Won and lost deals**, and **Restore** brings the
  pipeline back.

See [Installing a pack](../packs/installing.md).
