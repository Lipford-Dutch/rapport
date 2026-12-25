# Webhooks

Webhooks connect rapport to other services without a script of your own.
**Outbound** webhooks send a signed message to another service each time
something changes in rapport. **Inbound** webhooks give a website form or
another service an address to send leads to. Owners manage both under
**Settings**, **Webhooks**, on two tabs. The fields, headers and payloads are
in the [REST API reference](../API.md#outbound-webhooks-webhooks).

## Outbound: sending changes out

Press **Add a webhook** and give it a **Name**, an **Endpoint URL** and the
**Event types** to send, comma-separated: `deal.won`, a prefix such as
`deal.*`, or `*` for everything. **Create webhook** shows its signing secret
once; copy it into the receiving service, which uses it to check that a
message came from rapport.

The endpoint must be a public `http://` or `https://` address: rapport
refuses to call a private, loopback or cloud-metadata address.

Open a webhook from the list for its **Settings** and **Delivery history**:

- **Test ping** sends a sample event, to check the receiving end.
- Each delivery shows its event, status, attempts, HTTP code and how long it
  took. A failed one is tried again by itself; **Replay** sends one again now.
- Set it to **Paused** to stop sending for a while. Events raised while it is
  paused wait, and are sent in order when you set it back to **Active**; the
  list and the webhook's page say how many are waiting. Any older than the
  event retention (30 days unless
  [`RAPPORT_EVENT_RETENTION_DAYS`](../reference/settings.md#the-api-webhooks-and-events)
  says otherwise) are dropped. After a restore, outbound webhooks start
  paused.
- **Delete** removes the webhook and its history.

Delivery logs are pruned on the same schedule as the event feed.

## Inbound: taking leads in

Press **Add an inbound webhook** and fill in:

| Setting | What it does |
|---|---|
| **Name** | How the webhook is listed. |
| **Default owner** | The member who owns each deal a lead creates. When a member is chosen, they also own a new contact or company, and one already here that has no owner. Left on **Workspace owner**, deals go to the workspace owner and contacts and companies have no owner. |
| **Default pipeline (for deals)** | Where a lead's deal goes. |
| **Default tags** | Tags given to a lead's contact, beside any the lead sends. |
| **When the contact already exists** | **Fill blank fields only** (the default): empty fields are filled and new tags added; nothing already on the contact is replaced. **Leave the contact as it is**: nothing on it changes. **Replace with what was sent**: every field sent replaces the one on the contact, notes included. |
| **Also create a deal for each lead** | Opens a deal in the default pipeline for a lead, unless its contact already has an open deal this webhook opened. |
| **Log incoming message/notes as an activity** | Puts a new lead's message on the timeline of the deal it opened, or of the contact when no deal was opened. |
| **Require HMAC-SHA256 signature verification** | For a service that signs its requests. A website form cannot sign, so leave it off for one. |

**Create inbound webhook** shows the address to send leads to. A lead matches
an existing contact by email (and a company by website or name), never by an
`external_id` in what was sent. When a lead matches, whatever you choose
above, the message and any value that was not saved go on the contact's
timeline as a note, so nothing sent is lost.

With **Also create a deal for each lead** on, a contact has one open deal from
a webhook at a time. The same lead sent twice, or a second inquiry while that
deal is open, opens no other deal: the message, and any deal value sent that
differs from the open deal, go on the contact's timeline. Once the deal is won
or lost, the contact's next lead opens a new one. An archived deal that was
neither won nor lost still counts as open. Deals added by hand, opened by
another webhook, or opened before rapport recorded which webhook a deal came
from, do not count.

The list says under **Automatic deals** whether each webhook opens deals.
Each webhook opens to change its default owner, its default pipeline, **When
the contact already exists** and **Also create a deal for each lead**, then
**Save settings**. Its default tags and whether it logs messages are fixed
when it is created. A webhook without a signing
secret also offers **A form for your website**: an HTML form (name, email,
phone, message) to paste into a page of your site, with **Copy**. After
sending it, the visitor sees rapport's one-line reply; to keep them on your
site, send the form from a script and show your own thank-you message.

A signed webhook requires a timestamp no more than five minutes old, so a
captured request cannot be sent again. One made before this rule existed has
**Accept legacy signatures** ticked, so its sender keeps working; untick it
once the sender signs the new way. See
[Signing inbound requests](../API.md#signing-inbound-requests).
