# rapport

rapport is a CRM for a small business: a place to keep the people you sell
to, the companies they work for, the deals you are chasing, what was said,
and what to do next. It runs in a web browser, on a computer you own, with
SQLite and nothing else to install. There is no fee per person and nobody
else holds your data.

The core knows nothing about any one trade. A **pack**, a folder of plain
files, shapes it to your line of work: the stages a deal goes through, the
extra fields you keep, the views you look at, and message templates. Scripts
and AI agents can read and change the same records through a command line,
an MCP server and a REST API. A desktop app runs it in its own window on one
computer.

![The deal board with the general pack's sample data: stages from Lead to Negotiation with an Owner filter at the top, each column with its deals, their contacts, values, owners and idle badges](assets/screens/deal-board.png)

## Who it is for

- **A small team** that keeps customers in a spreadsheet, or pays per seat
  for a hosted CRM.
- **Whoever looks after the computer** it runs on. You need to type a few
  commands and edit a small text file, nothing more.
- **Builders of scripts and agents** that need to read and write a team's
  customer records.

## Where to start

<div class="grid cards" markdown>

- **Install it**

    Put rapport on a computer with Docker, run it on your laptop, or install
    the desktop app, then create the owner's account and pick a pack.

    [Install](DEPLOY.md) · [Desktop app](DESKTOP.md) · [First run](getting-started/first-run.md)

- **Use it**

    Contacts, companies, deals, the timeline, tasks, views and search, task
    by task, in plain words.

    [User guide](guide/index.md) · [Members and roles](guide/members.md)

- **Shape it**

    Install a pack for your trade, or write your own from plain files.

    [Packs](packs/index.md) · [Pack format](PACKS.md)

- **Connect agents**

    Work the CRM from a shell, give an AI agent the MCP server, or call the
    REST API with a token.

    [Command line](reference/command-line.md) · [MCP](MCP.md) · [REST API](API.md)

</div>

## The words rapport uses

| Word | Means |
|---|---|
| Contact | A person you deal with. A contact can belong to one company. |
| Company | A business or household that contacts belong to. |
| Deal | A sale you are working on: a contact, a value, an owner and a stage. |
| Pipeline | The ordered stages a deal moves through, such as Lead, Qualified, Proposal, Negotiation. |
| Stage | One step of a pipeline. Won and lost are not stages: they are how a deal ends. |
| Activity | A note, call, meeting or message logged on a contact, company or deal. |
| Timeline | A record's activities, newest first. |
| Task | Something to do by a date (and, if you like, a time), owned by one member, often about a record. |
| Custom field | An extra typed field (text, number, money, date, a choice, a link and more) on contacts, companies or deals. |
| Tag | A short label on a record, such as `vip`. |
| Saved view | A named list with its own filters, sort and columns, kept in the list's Views menu and the sidebar. |
| Pack | A folder of plain files that adds pipelines, fields, views, templates, task schedules and sample data. |
| Member | A person who signs in. Each is an owner or a member. |

!!! note "Status"
    The latest release of rapport is 0.5.3, an early one. Every feature
    planned for the first version is built and passes its tests on Linux and
    macOS, but no real team has used it yet. Expect bugs, and keep backups.
    The [changelog](reference/changelog.md) lists each release.

**For contributors:** how rapport is built and why is on GitHub:
[Rails notes](https://github.com/Lipford-Dutch/rapport/blob/main/docs/RAILS.md), [design](https://github.com/Lipford-Dutch/rapport/blob/main/docs/DESIGN.md), [plan](https://github.com/Lipford-Dutch/rapport/blob/main/docs/PLAN.md) and
[research](https://github.com/Lipford-Dutch/rapport/blob/main/docs/RESEARCH.md).
