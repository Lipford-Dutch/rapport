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

## Tasks added for you

A [schedule](schedules.md) adds a set of follow-up tasks to a deal or contact in
one go. Everything due today, and what is late, is also on [Today](today.md).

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

## Exporting tasks

**Export** on the Tasks page downloads the tab you are on as CSV. See
[Import and export](import-export.md).
