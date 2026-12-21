# Tasks

A **task** is something to do by a date: "Send the revised proposal", "Call
back Tuesday". Each has a title, a due date, an owner (the member who should
do it), and optionally a time of day and notes. A task can be about a contact,
a company or a deal, or about nothing in particular.

## Adding a task

- **On a record**: every contact, company and deal page has an **Open tasks**
  section with a short form: **Task**, **Due** (today unless you change it),
  optional **Time**, and **Owner** (you unless you change it). Press **Add a
  task**. The task is about that record.
- **When logging an activity**: the composer's optional **Remind me** date
  creates a follow-up task for you about that record in the same submit.
- **On the Tasks page**: the inline form sits at the top of the page, above
  the **Open** and **Done** tabs, and includes a searchable **About** picker so you can attach a task to a
  contact, company or deal. Press ++c++ to open the full form with **Notes**.

## Doing a task

Tick the box in front of a task to mark it done. It leaves the open list and
moves to the **Done** tab of the Tasks page. Tick it again there to reopen
it.

Open tasks on the Tasks page are grouped into **Overdue**, **Today**, **This
week** and **Later**, sorted within a day by time of day (tasks without a time
last). Each task shows its due date (and time when set), a note icon that opens
its notes when present, and its owner's initials. One that is due today is
marked **Today**; one that is late is marked **Overdue** with the number of
days, such as "Overdue · 2d". "Today" and task times follow the app's time
zone (see [Settings](../reference/settings.md)).

The Tasks page opens on your own tasks; **Team** shows everyone's. On it each task about a record links to it.

## Moving and editing a task

Hover a task (on a phone the buttons are always there) for one-click
snoozes: **Tomorrow** moves it to tomorrow, **Next week** to the Monday of
next week. They work on the Tasks page, on Today and in a record's
**Open tasks**.

The pencil opens the whole task to change its title, due date, time, owner,
notes or what it is **About** (a contact, company or deal, or nothing in
particular). From the command line,
`bin/rapport tasks update <id> --set due_on=2026-12-15 --set due_time=14:30`
does the same; see the [command line](../reference/command-line.md).

## Follow-up schedules

A **schedule** is a follow-up cadence: a list of steps, each a number of days
and a task title, and optionally a message template. **Schedules** in the
sidebar lists them; any member can add one, edit its steps and archive it.
A pack can bring its own.

- **Starting one**: on a deal or contact, **Start schedule** above the Open
  tasks lists the active schedules. Pick one and it adds a task for each step,
  due that many days from today (day 0 is today). A deal's tasks go to the
  deal's owner, a contact's to you. They are ordinary tasks: they appear on the
  Tasks page, on Today and in your calendar feed, and you can tick,
  snooze or edit them like any other.
- **Starting by itself**: a schedule set to start when a deal is won (or lost)
  also starts when you mark a deal won (or lost), from the app, the command
  line or the MCP server. It does not start twice on a deal while it still has
  open tasks there, and a deal imported already won or lost starts nothing.
- **Templates**: a task whose step names a template shows it beside the title.
  Click it to open the template filled in for the record, ready to copy.
- **Stopping one**: a running schedule shows above the record's tasks with a
  **Stop** button, for an opt-out or a customer who went elsewhere. Stopping
  removes its open tasks and keeps the ones already done; the record's
  timeline notes both the start and the stop.

Editing a schedule changes the tasks of schedules started from then on, not
the tasks already added. Archiving a schedule stops it from being started;
records it is already running on keep their tasks.

## Your tasks in a calendar app

At the bottom of the Tasks page, **Calendar feed (.ics)** holds a private
link to your open tasks. Tasks without a time appear as all-day events on
their due dates; tasks with a time appear as timed events in the workspace's
time zone, with any task notes in the event description. **Copy URL** and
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

**Today**, at the top of the sidebar (++g++ then ++a++), is the page you
land on after signing in. It opens on your own work; **Team** shows everyone's.
Its count in the sidebar adds up your overdue and due-today tasks and your
rotting deals. The page shows:

- **Four tiles** (a single summary line on phones): the open pipeline (deals
  and value), deals won this month, tasks overdue or due today, and rotting
  deals (tinted when there are any).
- **Get started**: on a new install, a checklist that ticks off as you add or
  import contacts, add a deal, add a teammate (owners only), and connect an
  agent or the command line. Dismiss it any time.
- **Overdue and due today**: tasks, with the same complete,
  **Tomorrow** and **Next week** buttons as the Tasks page. Ticked one by
  mistake? **Undo** appears at the top.
- **Coming up**: open tasks due in the next seven days, grouped by day.
- **Rotting deals**: open deals that have gone longer than their stage's
  rotting limit with no activity, oldest first, with the stage, the days idle,
  the value and the owner. It appears only when a deal is rotting; see
  [Deals that have gone quiet](deals.md#deals-that-have-gone-quiet).
- **Deals with no next task**: open deals that have no open task about them.
  Add a task on the deal to take it off this list. It stops at ten, with a
  link to the rest.
- **Recent team activity**: the last ten calls, notes, meetings and messages
  logged by anyone, with who, when and on which record.

When you have contacts or deals and there are no due tasks, no rotting deals
and no deals without a next task, the page says **You are caught up.**

## Exporting tasks

**Export** on the Tasks page downloads the tab you are on as CSV. See
[Import and export](import-export.md).
