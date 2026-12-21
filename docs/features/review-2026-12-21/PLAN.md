# Build run from the 2026-12-21 review

**Status:** done. Ran on 2026-12-21 from `main` at `547c2f7`; every package
below is merged (pull requests #106, #113, #121, #125 to #128 and #130 to
#140). `CHANGELOG.md` "Unreleased" lists what changed. Still open: the list
under "Not in this run".

A full review of the application on 2026-12-21 found 38 bugs, a list of
interface defects and a set of feature gaps. The maintainers decided to fix all
of it in one run and to add the smaller features. This file is the plan: the
decisions, the work packages and their order. Each package is one issue, one
branch and one pull request.

## Decisions (maintainers, 2026-12-21)

1. **Scope.** All 38 bugs, the screen-by-screen interface fixes, the stale
   docs, and the features in 2.
2. **Features in this run.** An owner on contacts and companies; creating and
   renaming pipelines in the app; typed filter values and a column chooser that
   covers built-in columns; a duplicates page; an owner filter and Won/Lost
   drop zones on the board; reports whose rows open the deals behind them; task
   notes and a time of day; a list of keyboard shortcuts; a currency setting.
3. **Deferred to a later plan.** Email (a digest and BCC capture), fields
   scoped to one pipeline, several contacts on a deal, invite links, and full
   command-line parity with the web app.
4. **Inbound leads that match an existing contact** fill blank fields only and
   log the message as a timeline entry. An `external_id` in the payload is
   never used to find a match. Each inbound webhook has a setting, "when the
   contact already exists": never change it, fill blanks only (the default), or
   overwrite.
5. **Permanent erase** also scrubs the erased record's earlier events, webhook
   delivery logs and Link outbox rows. Delivery logs are pruned on the same
   schedule as events.
6. **Merge stays open to every member.** The surviving record's timeline gets
   an entry saying who merged what.
7. **The app wins over a pack reinstall** for custom fields and pipeline names
   as it already does for stages: a reinstall adds missing options and never
   resets a label, the required flag, a group or a name.
8. **One Settings entry** in the sidebar holds Users, Custom fields, Pipelines,
   Packs, API & Agents, Webhooks and Connected apps. The theme switch moves to
   the account page.
9. **Lists.** Updated leaves the default columns, long cells truncate, an empty
   cell is blank. On Deals the pipeline is a select in the heading, not a
   second row of tabs.
10. **First run.** Today shows a getting-started panel until its four steps are
    done; an empty board shows its columns open. Sample data gains tasks,
    timeline entries and stage history, with dates relative to the day it is
    loaded.
11. **Templates** gain `{{user.name}}`, custom-field variables and a Business
    setting (name and phone), so pack templates fill in completely.
12. **Signed inbound webhooks.** A new one requires a timestamp no older than
    five minutes. An existing one keeps accepting the old forms behind a
    per-webhook "legacy signatures" setting.
13. **The command line after `login`.** Commands that work on the local data
    folder (`import`, `export`, `backup`, `restore`, `pack`, `user`, `token`,
    `mcp`) refuse to run in remote mode unless `RAPPORT_LOCAL=1`. The Docker
    image sets it.
14. **Finish line.** Everything merged to `main` with CI green and the hosted
    install updated. The release tag is the maintainers' step.

## Work packages

Bug numbers (B1 to B38) are those of the review. Wave 2 starts when wave 1 is
merged, and so on; inside a wave the packages touch different files.

### Wave 1
| | Package | Covers |
|---|---|---|
| A1 | Inbound leads and webhook delivery | B1, B8, B11, B12, B23, decisions 4 and 12, deliveries held while a webhook is paused, pruning of delivery logs, a form snippet for a website |
| A2 | Erase and merge | B2, B7, B13, B15, B22, decisions 5 and 6, old links to a merged record reach the survivor |
| A3 | Lists and filter bugs | B3, B4, B14, B20, decision 9, views offered per pipeline |
| A4 | API contract | B6, B9 (feed side), B10, B16, B17, B25, request size limits, rate limits per member |
| A5 | Command line and backup | B9 (restore side), B27, B29, B30, B31, B35, B36, B38, decision 13, member roles from the command line |
| A6 | Packs, CSV and sample data | B26, B32, B37, decisions 7 and 10 (sample data), `;`-separated CSV, stricter pack validation |

### Wave 2
| | Package | Covers |
|---|---|---|
| B1 | Shell and settings | Decision 8, B5, B21, B24, shortcut list, connected-apps guide, templates page search, a role when adding a member |
| B2 | Today, tasks and first run | Decision 10 (panel), B19, a coming-up section, grouped tasks, task notes and time of day |
| B3 | Board and deal page | Owner filter, Won/Lost drop zones, the empty board, lost-reason suggestions, template picker by kind, smaller form and label fixes |
| B4 | Typed filters and column chooser | Decision 2 |
| B5 | Pipelines, reports and currency | Create and rename pipelines, report drill-down, a currency setting |
| B6 | Link and desktop | B28, a second cairn project after a deal is won again, what a paired app may see, desktop build checks and docs |

### Wave 3
| | Package | Covers |
|---|---|---|
| C1 | Owners on contacts and companies | Decision 2 |
| C2 | Search and duplicates | B18, phone digits in pickers, the duplicates page |
| C3 | Templates | B33, decision 11 |
| C4 | Docs | Every page the review listed as out of date, and the pages this run made so |

### Not in this run
Decision 3, and three findings the review could only suspect: moving large web
imports out of the request, revoking API tokens on a restored copy, and an
Intel build of the macOS desktop app.

## Rules for every package

- The author does not edit `CHANGELOG.md`, `AGENTS.md`, `docs/PLAN.md` or
  `lib/rapport/version.rb`. Changelog lines go in the pull request body and are
  written on `main` when it merges.
- A bug is proved by a test that fails before the fix.
- `scripts/accept.sh` passes at the head of every pull request.

## Done

Every package merged, `scripts/accept.sh` green on `main` on Linux and macOS,
and the interface walked again at laptop and phone widths.

Outcome, 2026-12-21: all sixteen packages merged, and two more came out of the
run. The plan's own pull request (#106) raised the wall-clock limit of the
10,000-row import test (B34), registered the Stimulus controllers before the
page finishes loading, and added the `WorkspaceSetting` model the later
packages share. Issue #129 found why browser tests failed at random (chiefly
Chrome's password warning after a sign-in with a fixture password, which
swallowed later clicks) and fixed it in the test setup. The acceptance passed
on Linux in CI and on macOS by hand; 28 pages were walked at 1280 and 390 px,
four of them in the dark theme, and none scrolls sideways. The desktop
window's new menu items and save dialog are covered by `cargo check` and
`cargo test` only: try them in a window before the release.
