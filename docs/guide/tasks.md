# Tasks

A **task** is something to do by a date: "Send the revised proposal", "Call
back Tuesday". Each has a title, a due date and an owner, the member who
should do it. A task can be about a contact, a company or a deal, or about
nothing in particular.

## Adding a task

- **On a record**: every contact, company and deal page has an **Open tasks**
  section with a short form: **Task**, **Due** (today unless you change it)
  and **Owner** (you unless you change it). Press **Add a task**. The task is
  about that record.
- **On the Tasks page**: the same form sits at the top of the **Open** tab.
  **Add a task** at the top right, or ++c++, opens it as a page of its own.

## Doing a task

Tick the box in front of a task to mark it done. It leaves the open list and
moves to the **Done** tab of the Tasks page. Tick it again there to reopen
it.

Each task shows its due date and its owner's initials. One that is due today
is marked **Today**; one that is late is marked **Overdue** with the number of
days, such as "Overdue · 2d". "Today" follows the app's time zone (see
[Settings](../reference/settings.md)).

On the Tasks page each task about a record links to it.

## Moving and editing a task

Hover a task (on a phone the buttons are always there) for one-click
snoozes: **Tomorrow** moves it to tomorrow, **Next week** to the Monday of
next week. They work on the Tasks page, on Today and in a record's
**Open tasks**.

The pencil opens the whole task to change its title, due date, owner or what
it is **About** (a contact, company or deal, or nothing in particular). From
the command line, `bin/rapport tasks update <id> --set due_on=2026-12-15`
does the same; see the [command line](../reference/command-line.md).

## Your tasks in a calendar app

At the bottom of the Tasks page, **Calendar feed (.ics)** holds a private
link to your open tasks as all-day events on their due dates. **Copy URL** and
subscribe to it in Google Calendar, Apple Calendar, Outlook or any app that
takes an iCalendar link; the app refreshes it on its own schedule, and a
finished task drops off.

Anyone with the link can read your task titles and what they are about, so
keep it to yourself. **Rotate link** makes a new one at once and the old link
stops working; subscribe again with the new link. A deactivated member's link
stops working too. The calendar app must be able to reach your rapport
address; a copy that only runs on your own computer can be subscribed to only
from that computer.

## Today

**Today**, at the top of the sidebar (++g++ then ++a++), is the page to start
the day with. Its count adds up overdue and due-today tasks and deals with no
next task. The page shows:

- **Four tiles**: the open pipeline (deals and value), deals won this month,
  tasks overdue or due today, and rotting deals (tinted when there are any).
- **Overdue and due today**: everyone's tasks, with the same complete,
  **Tomorrow** and **Next week** buttons as the Tasks page.
- **Rotting deals**: open deals that have gone longer than their stage's
  rotting limit with no activity, oldest first, with the stage, the days idle,
  the value and the owner. It appears only when a deal is rotting; see
  [Deals that have gone quiet](deals.md#deals-that-have-gone-quiet).
- **Deals with no next task**: open deals that have no open task about them.
  Add a task on the deal to take it off this list.
- **Recent team activity**: the last ten calls, notes, meetings and messages
  logged by anyone, with who, when and on which record.

When there are no due tasks, no rotting deals and no deals without a next task,
the page says **You are caught up.**

## Exporting tasks

**Export** on the Tasks page downloads the tab you are on as CSV. See
[Import and export](import-export.md).
