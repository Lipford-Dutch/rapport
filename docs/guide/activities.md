# Activities and the timeline

An **activity** is something that happened: a call you made, a meeting, a
message you sent, or a note to yourself. You log it on a contact, a company
or a deal, and it joins that record's **timeline**.

## Logging one

At the top of the right-hand column of every contact, company and deal page
is the activity box:

1. Pick the kind: **Note**, **Call**, **Meeting** or **Message**.
2. Write what happened in the box ("What happened?").
3. Leave **When** blank for now, or set the date and time it happened.
4. Optionally, set **Remind me** to a date: a follow-up task about the record
   is added for you in the same step (see [Tasks](tasks.md)).
5. Press **Log activity**.

It appears at the top of the timeline, the **Activity** section further down
the page, straight away, with your name, the kind and the time.

## Reading the timeline

The timeline lists the record's activities, newest first. Each entry shows who
logged it, its kind, when, and the text.

![A contact's page scrolled down: open tasks, deals, and the Activity timeline with a note an agent logged for a member (Claude Code · Sam Rivera) above a note the member logged](../assets/screens/contact-timeline.png)

Some entries are written for you:

- On a deal, every stage move ("Moved from Proposal to Negotiation"), win,
  loss (with its reason) and reopening, marked **Update**.
- An entry made by an agent through the [command line](../reference/command-line.md)
  or the [MCP server](../MCP.md) shows the agent's name and the member it
  acted for, such as "Claude Code · Sam Rivera", with a robot icon.

A contact's or deal's timeline holds what was logged on that record only: a
call logged on a contact does not also show on the contact's deals.

A **company**'s timeline rolls up by default: it shows the company's own
entries together with those logged on its contacts and its deals, each of the
latter marked with a quiet "on Clara Benson" or "on Annual retainer" link to
where it was logged. Switch between **Include related** and **This company
only** at the top of the section.

## Editing, deleting and pinning

Hover an entry (or tap it on a phone) for the **⋯** menu:

- **Edit** opens the entry in place, to change its kind or text. Only the
  member who logged it can edit it; an entry an agent logged on your behalf
  counts as yours.
- **Delete** removes it. You can delete your own entries; an owner can delete
  anyone's.
- **Pin to top** puts the entry in a **Pinned** list above the timeline, for
  the gate code, the preferred contact hours or the one thing everyone should
  read first. A record holds up to three pinned entries; **Unpin** one to make
  room. Any member can pin or unpin.

Entries rapport writes itself (stage moves, wins and losses) cannot be
edited, deleted or pinned. Deleting or editing an entry keeps the record's
**Last activity** date right.

## Message templates

**Templates** in the sidebar lists your message templates: first emails, call
notes, follow-ups, one row each with its name, kind, pack and first line.
Type in **Search templates** or pick a kind (**Call**, **Email**, **Message**,
**Note**) to narrow the list, and click a row to open its full text with
**Copy**, **Edit** and **Archive**. Some templates come with your packs;
**Add a template** writes your own. Each template has a name, a kind (email, message, call or note), an
optional subject for email, and the message itself. **Edit** changes any
template, including one a pack brought; reinstalling the pack leaves your
changes alone. **Archive** takes a template out of the composer without
deleting it; the **Archived** tab lists them, with **Restore** to bring one
back. **Copy** puts a template's text on your clipboard.

### Merge variables

Put a variable in double braces and it fills in from the record you use the
template on. The template form lists every variable under the message, by
record, with your own custom fields; click one to put it where the cursor is,
in the subject or the message.

| Variable | Fills in |
|---|---|
| `{{contact.first_name}}`, `{{contact.last_name}}`, `{{contact.full_name}}` | The contact's name |
| `{{contact.email}}`, `{{contact.phone}}`, `{{contact.title}}` | The contact's email, phone and title |
| `{{company.name}}`, `{{company.website}}`, `{{company.phone}}` | The company's name, website and phone |
| `{{deal.name}}`, `{{deal.value}}`, `{{deal.stage}}` | The deal's name, value and current stage |
| `{{contact.custom.<key>}}`, `{{company.custom.<key>}}`, `{{deal.custom.<key>}}` | A custom field, by its key (Custom fields lists the keys) |
| `{{user.name}}`, `{{user.first_name}}`, `{{user.email}}` | You, the member using the template |
| `{{business.name}}`, `{{business.phone}}` | Your business, as an owner set it in **Settings**, **General** |

Values are written as the record page shows them: an amount in the
workspace currency, a date as "Mar 1, 2027", a checkbox as Yes or No, a
multi-select as a list. On a deal, the contact and company are the deal's; on
a contact, the company is the contact's own. A variable with nothing to fill
(a contact with no phone, a deal variable used on a contact, a business name
nobody set) is left blank. Anything else in double braces, such as
`{{appointment_time}}` or the key of a retired field, stays as written. For
something only you can write at send time, put lowercase words in square
brackets, such as `[appointment time]`. `{{contact_name}}` and
`{{user_name}}`, used by older templates, mean the contact's first name and
your name. Templates are plain text: nothing in one is ever run as code.

### Using a template on a record

On a contact, company or deal page, **Use template** at the top right of the
activity composer lists the active templates: first those of the kind picked
in the composer (Message for email and message templates), then the rest
under **Other templates**. With more than eight, a search box at the top
narrows them by name. On a deal, templates a pack ships for another pipeline
are left out. Pick one to see it filled in for that record, then:

- **Insert into composer** puts the text in the composer and picks the
  matching kind (Message for an email or message template), so you can edit
  it and press **Log activity**.
- **Copy** puts the filled-in text on your clipboard.
- **Open in Mail** opens your mail app with the address, subject and text
  filled in, when the contact has an email address.
- **Open in SMS** opens your messaging app with the number and text filled
  in, when the contact has a phone number.

When the filled-in text still has a blank in it (a variable with no value, a
`{{…}}` rapport does not know, or a `[fill-in]`), a note above these buttons
lists each one before anything leaves. Insert the text into the composer to
fill them in.

After **Open in Mail** or **Open in SMS**, **Log this message** appears: one
click logs the text you sent as a Message on the timeline. Nothing is logged
unless you click it.

rapport does not send email or text messages itself.
