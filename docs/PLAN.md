# rapport — Build Plan

Status: **draft**, no code yet (2026-11-28). Written from the idea brief in
`project-ideas/ideas/crm/` and a read of `contractorcrm`'s `AGENTS.md` and source
tree. No other CRM has been studied yet. The plan stops at §3: architecture, data
model, contract and milestones all depend on decision 1 and are not written.

## 1. Goal

A CRM for any small business, where the core carries contacts, companies, deals,
activities and tasks, and an **industry pack** supplies everything specific to a
line of work. A pack is a folder of plain files that anyone can write and share
without touching code. The first pack proves the idea on an industry that is not
construction; auto dealers were named as the example.

What v1 must do, and on which platforms, is set once §2 is decided.

## 2. Open decisions

These are Keith's to make. Each has a recommendation, not an answer.

### 1. Desktop app or self-hosted web app

This decides the stack, how much of `contractorcrm` carries over and who can use it.

| | Desktop, local-first | Self-hosted web |
|---|---|---|
| Shape | Tauri app, data in a SQLite file on the user's machine | One server binary, used from a browser |
| Users | One person per install | A team sharing one set of records |
| Reuse | High: `contractorcrm` is this shape and already has the record types, custom fields, saved views, import and export, search and MCP helper | Low: the data model and ideas carry over, most code does not |
| Fits | Solo operators, owner-run shops | Sales teams, which is what a dealership is |
| Cost | A general core has to be separated from the contractor features first | A new build, plus sign-in and permissions |

Recommendation: decide by the first pack's real user. A dealership sales floor is
several people on shared leads, which points to the web app; a solo operator
points to the desktop app. How cleanly `contractorcrm`'s core separates from its
contractor features has **not** been checked and should be before choosing reuse.

### 2. The first pack

Auto dealers were the example. Is that the first pack, and does Keith have someone
in that business to test it with? A pack with no real user to react to it will be
guesswork.

### 3. Relationship to contractorcrm

Does `contractorcrm` eventually become "rapport plus a contractor pack", or do the
two stay separate products? Staying separate is simpler now; merging later is
easier if the core is shared from the start.

### 4. Licence

Scaffolded as MIT, matching most of Keith's repos. `contractorcrm` is AGPL. Keith
owns that code and can relicense what he reuses, but the two should be chosen on
purpose.

### 5. Visibility

The repo is private until Keith says to publish it.

## 3. First feature list

Not yet a decided matrix: no milestones are assigned until §2 is settled.

| # | Feature | Leaning | Notes |
|---|---|---|---|
| 1 | Contacts and companies | v1 | |
| 2 | Deals in a pipeline with stages | v1 | Stages come from the pack |
| 3 | Activities (calls, notes, meetings) and tasks with reminders | v1 | |
| 4 | Typed custom fields and tags on every record | v1 | The mechanism packs are built on |
| 5 | Saved views with filters and sorts | v1 | Packs ship default views |
| 6 | Pack format: pipeline stages, custom fields, default views, message templates, sample data | v1 | Plain files, versioned, validated on install |
| 7 | Install, switch and export a pack | v1 | |
| 8 | One real industry pack | v1 | See decision 2 |
| 9 | CSV import and export | v1 | |
| 10 | Full-text search | v1 | |
| 11 | MCP server and CLI so an agent can work the records | v1 | |
| 12 | Import from HubSpot and Salesforce exports | Later | |
| 13 | Email sync over IMAP | Later | Free, but large |
| 14 | Several users, roles and permissions | Depends on decision 1 | v1 for web, Later or Drop for desktop |
| 15 | Sending marketing email or SMS | Drop | Needs a paid service |
| 16 | Hosted service, billing | Drop | |

## 4. Next

1. Keith answers the decisions in §2.
2. A research pass on existing open-source CRMs and on what the first pack's
   industry needs, with sources.
3. Then the architecture, data model, contract, milestones and
   `scripts/accept.sh`, following the plan template.
