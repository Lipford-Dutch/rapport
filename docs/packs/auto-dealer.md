# The auto-dealer pack

The auto-dealer pack turns rapport into a sales CRM for a car dealership.

!!! warning "Built from published sources"
    This pack was built from published sources, not from a dealership, and
    no dealership has used it yet. The sources are sales-training and CRM
    vendor articles, the ADF 1.0 lead format, and FTC and FCC rule text, each
    listed in the pack's
    [SOURCES.md](https://github.com/Lipford-Dutch/rapport/blob/main/packs/auto-dealer/SOURCES.md)
    with the date it was read and what it could not confirm. If you sell cars
    and something here is wrong, the maintainers want to hear it.

![The deal board with the auto-dealer pack's invented sample store: the pipeline select on Road to the sale and the Owner filter, then columns from Lead received to Appointment set, each with five deals named for the customer, year and model](../assets/screens/auto-dealer-board.png)

## What it adds

- **A pipeline**, "Road to the sale", with ten stages: Lead received, Contact
  attempted, Conversation, Appointment set, Appointment shown, Demo drive,
  Write-up, Negotiation, Finance office, Pending delivery. A deal is won when
  the car is delivered and lost when the customer will not buy.
- **38 custom fields** in groups: how to reach the customer, consent to call
  and to text (with the date and where it came from), the lead, the vehicle
  of interest, the trade-in, buying plans, the appointment and follow-up,
  and the delivery date.
- **16 saved views**, such as My open deals, Appointments today, Follow-up
  due today, Missed appointments, Stale deals (by last logged activity),
  Open by stage and By lead source (grouped, with totals), Lost with
  reasons, OK to text and Do not call.
- **19 message templates**: a first response, appointment confirmation and
  reminder, a missed appointment, and follow-up schedules for unsold and sold
  customers, named by day (`unsold-day-1`, `sold-day-30`). They fill in from
  the deal (the customer, the vehicle's year, make and model, the stock
  number, the appointment date), from you, and from the store's name and
  phone; see [Before you send a template](#before-you-send-a-template).
- **2 follow-up schedules** built on those templates: **Unsold follow-up**
  (started by hand, days 1, 2, 3, 7, 14, 30, 60 and 90) and **Sold
  follow-up** (starts when a deal is won, days 1, 3, 7, 30, 60 and 90).
- **Sample data** for an invented store, Larkspur Motors: 11 companies, 64
  contacts and 60 deals, 48 open across every stage, 6 won and 6 lost, with
  open tasks, logged calls, notes and messages, and stage history, all dated
  from the day the sample is loaded.

## What it does not hold

No credit applications, Social Security numbers, driver's licence numbers or
ID scans, dates of birth, or bank details. Financing is one field with a
status, nothing more. A test in the repository fails if such a field is ever
added.

The consent fields record what the customer said, when and how. They are not
legal advice, and do not by themselves make a call or a text lawful.

## Before you send a template

Set the store's name and phone once, as an owner, in **Settings**,
**General**, under **Business**: the templates sign off with them. Use a
template from the deal rather than the contact, so the vehicle fills in.
Words in square brackets, such as `[appointment time]` or `[what changed]`,
are for you to write; the preview lists every one, and any field the deal
leaves empty, before **Open in Mail** or **Open in SMS**. See
[Message templates](../guide/activities.md#message-templates).

Pack version 1.5.0 rewrote the templates onto these variables. Installing
never changes a template that already exists, so an install from before keeps
its own copies, with words such as `{{store}}` that stay as written (the
preview lists them). To take the new text, edit each template on the
**Templates** page, copying from the pack's
[`templates/` folder](https://github.com/Lipford-Dutch/rapport/tree/main/packs/auto-dealer/templates).

## Installing it

Pick it on the first-run screen, or on the **Packs** page, or:

```sh
bin/rapport pack install packs/auto-dealer --sample --primary
```

See [Installing a pack](installing.md).

## More

The pack's own
[README](https://github.com/Lipford-Dutch/rapport/blob/main/packs/auto-dealer/README.md)
explains each stage, field and view in full, and
[PROPOSALS.md](https://github.com/Lipford-Dutch/rapport/blob/main/packs/auto-dealer/PROPOSALS.md)
lists what the pack format cannot express yet.
