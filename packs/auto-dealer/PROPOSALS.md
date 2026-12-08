# Proposals for the pack format

Things this pack needed that plain pack files cannot express today. None of
them is dealership-specific: each would help any pack. The numbered proposals
are not built; each is for the maintainers to accept or reject, and none adds
trade words to the core. The ones already delivered are listed at the end (the
numbers are kept from the first version of this file). Every proposal so far
has been delivered.

## Delivered

These were proposals 1 to 7 in the first version of this file and are now
part of rapport, so the pack uses them:

- **Pack-defined task schedules** (proposal 1, v0.2.2): an optional
  `schedules.yml` of named schedules, each a list of steps with a day offset,
  a task title and an optional template key. A schedule starts by hand from a
  deal or contact ("Start schedule") or when a deal is won (`on_won`) or lost
  (`on_lost`), and adds ordinary tasks with due dates, so Needs attention, the
  calendar feed, the CLI and the MCP server see them. Stopping one (an opt-out,
  bought elsewhere) removes its open tasks and keeps the completed ones, so the
  history stays accurate. The pack's `unsold` (by hand) and `sold` (on won)
  schedules use its day-named templates.
- **Relative values in view filters**: `@me` on the owner field and `@today` on
  date fields. The pack's "My open deals", "Appointments today", "Follow-up
  due today" and "Follow-up overdue" views use them.
- **Deal outcome in sample data and imports**: `status`, `lost_reason` and
  `closed_on` columns. The sample store has won and lost deals.
- **The lost reason as a view column** (with status and closing date): the
  pack's own "Lost because" field is gone and "Lost, with reasons" shows the
  core lost reason.
- **A last-activity field and days relative to today** (proposal 3, v0.2.1):
  `last_activity_at` on deals, contacts and companies, moved only by a logged
  call, note, meeting or message, and `@today-3` / `@today+7` on any date
  field. "Stale deals" sorts by it.
- **Hiding a single stage** (proposal 6, v0.2.1): `hidden: true` on a stage in
  `pipelines.yml`. The stage keeps its deals but leaves the board and stage
  pickers once no open deal sits in it; nothing is deleted and the flag can be
  turned off. The pack does not hide any of its stages today.
- **Grouping a list by a field** (proposal 7, v0.2.1): `group_by` on a view,
  with a count and, for deals, a value total per group. "Open by stage" and
  "By lead source" use it.
