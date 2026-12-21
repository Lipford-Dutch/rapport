# Auto-dealer pack

This pack turns rapport into a sales CRM for a car dealership. **It was built
from published sources, not from a dealership, and no dealership has used it
yet.** The sources are sales-training and CRM vendor articles, the ADF 1.0 lead
format, and the FTC and FCC rule text; every one is listed in
[`SOURCES.md`](SOURCES.md) with the date it was read, what was taken from it and
what it could not confirm. If you sell cars and something here is wrong, the
maintainers want to hear it.

It adds:

- its own ten-stage pipeline, "Road to the sale" (`road_to_the_sale`), from lead to delivery;
- 38 custom fields in nine groups, named after the ADF lead format where ADF has a name;
- 16 saved views for salespeople and managers;
- 19 message templates: first response, appointment confirmation and
  reminder, missed appointment, and unsold and sold follow-ups by day;
- 2 follow-up task schedules built on those templates: unsold (started by
  hand) and sold (starts when a deal is won);
- optional sample data for an invented store, Larkspur Motors in the invented
  town of Fernhollow.

## Install

```bash
bin/rapport pack validate packs/auto-dealer
bin/rapport pack install packs/auto-dealer --primary            # pipeline, fields, views, templates
bin/rapport pack install packs/auto-dealer --sample --primary   # the same, plus the sample store
```

`--primary` makes Road to the sale the main pipeline: the one the board and new
deals open on. Without it the pipeline is added after the ones already there,
one tab away.

The simplest start is to pick this pack on the first-run setup screen: it
becomes the main pipeline, and the general pack's pipeline (installed by
`bin/setup`, with no deals in it) is archived, so the board shows only the ten
stages below. Later, an owner can install it from **Packs**, where "Make this
the main pipeline" is ticked by default and "Load sample data" adds the sample
store; the Pipelines list on the same page archives a pipeline you do not use
(refused while it still has open deals). Installing twice changes nothing, and
loading the sample twice makes no duplicates.

Installing is additive: nothing is deleted, and the pack never touches another
pack's pipeline.

## The pipeline

Won and lost are deal statuses in rapport, not stages. A deal is **won** when
the car is delivered and **lost** when the customer will not buy (mark it lost
and say why; the reason shows in the manager's lost view). The ten open stages:

| # | Stage | What it means | Move on when |
|---|---|---|---|
| 1 | Lead received | A lead arrived: web form, listing site, phone-up, walk-in, referral, service drive. | Someone has tried to reach the customer. |
| 2 | Contact attempted | Calls, texts or emails sent, no reply yet. An attempt without a reply is not a conversation. | The customer replies. |
| 3 | Conversation | Two-way contact. Find the car, the timing and the trade-in. | An appointment has a date and time. |
| 4 | Appointment set | Booked; confirm it and remind the day before. A no-show stays here with appointment status "Missed". | The customer arrives. |
| 5 | Appointment shown | The customer is at the store: needs assessment, choosing a car, the walkaround. | They drive a car. |
| 6 | Demo drive | They have driven the car they are considering. | The trade-in is appraised and the deal is written up. |
| 7 | Write-up | The deal is written up and the first worksheet is back from the desk. | Numbers are presented. |
| 8 | Negotiation | Structure presented, customer responds, desk answers. | The customer agrees. |
| 9 | Finance office | Contracts, disclosures, optional products, payment. Financing paperwork stays in the finance office's own systems, never here. | Paperwork is signed. |
| 10 | Pending delivery | Sold, not yet handed over: detail, fuel, phone pairing, walkthrough. | Delivered: mark the deal won and set "Delivered on". |

Stages 1 to 5 follow a published BDC funnel; stages 5 to 10 follow the "road
to the sale" the floor uses. Walk-in customers start at stage 5. See
`SOURCES.md` entries 1 and 3.

Each stage starts with a probability (5% at Lead received to 95% at Pending
delivery), which weighs the forecast on Reports, and a rotting limit of 3 to 14
days. **These numbers are starting guesses, not from the sources**; an owner
changes them, and the stages themselves, under **Pipelines**, and installing
the pack again keeps what was changed.

## The fields

Contacts:

- **Reaching the customer**: preferred contact (call, text, email), best time
  to reach (ADF's morning, afternoon, evening, no preference), referred by.
- **Consent**: consent to call and consent to text, each `yes`, `no` or
  `unknown`, each with the date it was captured and where it came from (for
  example "web form checkbox", "said yes on the phone"); and whether the
  customer asked for no marketing email.

Companies:

- **Profile**: relationship (fleet customer, lender, body shop, vendor, other).

Deals:

- **Lead**: lead source, lead provider (the name of the site or service that
  sent it), lead received on, interest (buy, lease, sell, undecided).
- **Vehicle of interest**: new or used, year, make, model, trim, stock number,
  VIN, listed price.
- **Trade-in**: has a trade-in, year, make, model, mileage, condition (ADF's
  excellent, good, fair, poor, unknown).
- **Buying plans**: budget and whether it is a total or a monthly payment,
  timeframe, financing status.
- **Appointment and follow-up**: appointment on, appointment status (set,
  confirmed, shown, missed, rescheduled), next follow-up on, follow-up step.
- **Outcome**: delivered on. (Why a deal was lost is rapport's own lost reason,
  asked for when you mark it lost.)

The consent fields record what the customer said, when and how. **They are not
legal advice** and do not by themselves make a call or text lawful; whoever
runs the store is responsible for the consent rules that apply to it.

## What it will never hold, and why

No credit application, Social Security number, driver's licence or ID number or
scan, date of birth, or bank or account details. Financing is one field with a
status (not discussed, cash, outside lender, submitted elsewhere, approved,
declined), nothing more.

A dealership that arranges financing or leases cars for more than 90 days is a
financial institution under the FTC Safeguards Rule (16 CFR Part 314), and the
information a customer gives to get credit has to be protected under a written
security program. Keeping applications out of the CRM keeps the most sensitive
data where the finance office already protects it. Even so, the rule counts
"the fact that an individual is or has been one of your customers" as customer
information, so treat any rapport install that holds real customers as in
scope: HTTPS, strong passwords, backups kept safe, accounts only for people who
need them. A test in this repository fails if a field with one of those names
is ever added to the pack.

## The views

For a salesperson:

- **My open deals**: open deals you own (the view's owner is `@me`, whoever opens it).
- **Appointments today**: open deals whose appointment date is today.
- **Follow-up due today** and **Follow-up overdue**: open deals whose next
  follow-up date is today, or before today.
- **Missed appointments**: open deals whose appointment status is Missed.
- **All appointments**: open deals with an appointment date, soonest first.
- **OK to text** and **Do not call** (contacts): who has said yes to texts, and
  who has said no to calls.

For a manager:

- **Open by stage** and **By lead source**: open deals grouped by stage or
  by lead source, with a count and a total value per group.
- **Stale deals**: open deals by last logged activity (a call, note, meeting
  or message), deals with none first, then the longest untouched.
- **Lost, with reasons** (the lost reason and closing date, latest first),
  **Sold: follow-up due**.
- **Text consent not recorded** (contacts), **Fleet customers** and **Lenders**
  (companies).

A view can now say "no activity in 3 days" with the filter
`last_activity_at lt "@today-3"`. It leaves out deals with no logged activity
at all, which is why **Stale deals** sorts by last activity instead of
filtering on it.

## Follow-up schedules

`schedules.yml` holds two schedules, and the templates are named by day.
On a deal (or a contact), **Start schedule** > **Unsold follow-up** adds a
task for each unsold day below, due that many days from today, each linked to
its template. **Sold follow-up** starts by itself when the deal is marked won
and adds the sold days. The tasks are ordinary tasks, so they show in Needs
attention, the Tasks page and the calendar feed.

"Follow-up step" and "Next follow-up on" are still there for stores that
track the cadence by hand, and the follow-up views list who is due today and
who is overdue.

| Unsold (from the visit or the lead) | Kind | Sold (from delivery) | Kind |
|---|---|---|---|
| `unsold-day-1` thank you and summary | email | `sold-day-1` thank you | text |
| `unsold-day-2` one question | text | `sold-day-3` settling in | call |
| `unsold-day-3` check-in | call | `sold-day-7` three-question survey | email |
| `unsold-day-7` something new | text | `sold-day-30` first service | text |
| `unsold-day-14` options | email | `sold-day-60` check-in | call |
| `unsold-day-30` still looking? | text | `sold-day-90` handover to service | email |
| `unsold-day-60` market update | email | | |
| `unsold-day-90` last regular check-in | text | | |

Most sales happen in the first three days after a lead, so the unsold schedule
is front-loaded and then thins out (see `SOURCES.md` entries 9, 10 and 12). Stop
on an opt-out or a "bought elsewhere": press **Stop** on the running schedule
(its open tasks go, the done ones stay) and set the follow-up step to Stopped.

Every template meant as a text names the store and the person and ends with
"Reply STOP to opt out." None uses pressure tactics. The templates fill in
from the deal and the person sending: the customer's first name, the vehicle
from the deal's Year, Make and Model, the stock number and appointment date,
your name, and the store's name and phone from **Settings**, **General**
(set them there first). What only you know at send time is in square brackets,
like `[appointment time]` or `[what changed]`, and the preview lists each one
before you send; rapport does not send messages.

## Sample data

Larkspur Motors, Fernhollow, is invented, and so is everyone in it: 11
companies (fleet customers, a body shop, lenders, a detailer), 64 contacts and
60 deals: 48 open across all ten stages, 6 delivered (won) and 6 lost, each
with a reason, closed in November 2026. Names are deliberately fanciful,
emails use `example.com`, phones are `555-01xx`, makes and models (Halden,
Corvane, Marlowe, Stratton, Veloria) are made up, stock numbers start with
`LM-`, and the VIN field is left empty. Appointment and follow-up dates are
fixed in early December 2026, so the "today" views fill only around then.

## Changing it

Copy the folder, edit the YAML, run `bin/rapport pack validate`, and install.
`docs/PACKS.md` describes every key. Ideas that plain files cannot express yet
are in [`PROPOSALS.md`](PROPOSALS.md).
