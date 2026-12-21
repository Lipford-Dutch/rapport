# Packs

rapport's core knows contacts, companies, deals, activities and tasks, and
nothing about any trade. A **pack** shapes it to one line of work. It is a
folder of plain files, YAML, Markdown and CSV, that can hold:

- **Pipelines** and their stages, such as a car dealership's "Road to the
  sale" from Lead received to Pending delivery.
- **Custom fields** for contacts, companies and deals, in groups.
- **Saved views**: the lists people in that trade look at every day.
- **Message templates** for emails, texts, calls and notes.
- **Task schedules**: follow-up cadences, a task for each step.
- **Sample data**: invented companies, contacts and deals to try it with,
  with open tasks, timeline entries and stage history dated from the day the
  sample is loaded, so Today and Reports have something to show at once.

A pack never runs code and never changes how the app looks. Installing one
only adds; it never deletes anything.

## The packs that ship with rapport

| Pack | What it adds |
|---|---|
| `general` | A plain four-stage sales pipeline (Lead, Qualified, Proposal, Negotiation), two fields (a contact's Source, a company's size), eight saved views (among them My contacts, My companies and My open deals), three templates, and a small sample set. Installed by default. |
| `auto-dealer` | A ten-stage car-sales pipeline, 38 fields, 16 views, 19 templates and an invented sample store. Built from published sources and not yet used by a dealership. See [The auto-dealer pack](auto-dealer.md). |

## More

- [Installing a pack](installing.md): from the first-run screen, the Packs
  page or the command line.
- [Pack format reference](../PACKS.md): every file and key, with a worked
  example, for writing your own.
