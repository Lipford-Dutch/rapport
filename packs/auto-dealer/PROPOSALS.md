# Proposals for the pack format

Things this pack needed that plain pack files cannot express today. None of
them is dealership-specific: each would help any pack. The numbered proposals
are not built; each is for the maintainers to accept or reject, and none adds
trade words to the core. The ones already delivered are listed at the end (the
numbers are kept from the first version of this file).

## 1. Pack-defined task schedules

**Need.** Dealers follow up on a fixed schedule: unsold customers on days 1, 2,
3, 7, 14, 30, 60 and 90, sold customers on days 1, 3, 7, 30, 60 and 90. Today
the pack can only ship the messages as templates named by day and a
"Next follow-up on" date the salesperson sets by hand.

**Proposal.** An optional `schedules.yml`: named schedules, each a list of
steps with an offset in days, a task title and an optional template key. A
schedule is started by hand from a deal ("Start unsold schedule") or by a
status change (won starts `sold`), and creates ordinary tasks with due dates.
Stopping a schedule (opt-out, bought elsewhere) completes or removes its open
tasks. Tasks are core records, so the board's Needs attention and the CLI see
them with no new concepts.

```yaml
- key: unsold
  name: Unsold follow-up
  start: manual
  steps:
  - day: 1
    title: Send thank-you and summary
    template: unsold-day-1
  - day: 3
    title: Check-in call
    template: unsold-day-3
- key: sold
  name: Sold follow-up
  start: on_won
  steps:
  - day: 1
    title: Thank-you text
    template: sold-day-1
```

## 3. A "last activity" field, and days relative to today

**Need.** "Unsold: no activity in 3 days" means no logged call, email or note,
which is not the same as `updated_at` (editing a field changes `updated_at`;
logging a call may not). Views can now say `@today`, but not "three days ago".

**Proposal.** Expose `last_activity_at` as a core filter and sort field on
deals and contacts, kept up to date when an activity is logged, and allow an
offset on the date token (`@today-3`, `@today+7`) with the same operators.
Then `last_activity_at lt @today-3` is the view.

## 6. Hiding a single stage

**Need.** A pack sometimes wants to retire one stage of its own pipeline
without deleting it.

**Delivered in part.** Pipelines are no longer merged: each pack owns its
pipeline, and an owner can archive a whole pipeline nobody uses (the general
one is archived at first run when this pack is chosen). That solved the case
this proposal was written for. What is left is one stage.

**Proposal.** A stage flag `hidden: true` the pack can set on one of its own
stages: the stage keeps its deals but leaves the board and stage pickers once
it is empty. Still additive: nothing is deleted and the flag can be turned off.

## 7. Grouping a list by a field

**Need.** "By lead source" sorts open deals by source; a manager would rather
see a count and a total per source.

**Proposal.** An optional `group_by` on a view (a core column or
`custom.<key>`), rendered as group headers with a count and a value total.

## Delivered

These were proposals 2, 4 and 5 in the first version of this file and are now
part of rapport, so the pack uses them:

- **Relative values in view filters**: `@me` on the owner field and `@today` on
  date fields. The pack's "My open deals", "Appointments today", "Follow-up
  due today" and "Follow-up overdue" views use them.
- **Deal outcome in sample data and imports**: `status`, `lost_reason` and
  `closed_on` columns. The sample store has won and lost deals.
- **The lost reason as a view column** (with status and closing date): the
  pack's own "Lost because" field is gone and "Lost, with reasons" shows the
  core lost reason.
