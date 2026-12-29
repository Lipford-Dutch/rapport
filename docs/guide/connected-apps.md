# Connected apps

rapport works on its own. **Connected apps** lets an owner pair it with
another self-hosted app that speaks Link v1, such as Cairn, the project
manager, so that each shows the other's records and sends it updates. Nothing
is shared, and nothing about another app appears anywhere in rapport, until an
owner pairs one.

Pairing is per install. The two apps never share a database, a login or a
secret: each issues its own credentials for the other, once.

## Before you pair

rapport tells the other app the address people use to open it. Set
[`RAPPORT_URL`](../reference/settings.md) to that `https://` address (for
example `https://crm.example.com`). Without it, rapport uses the address in
your browser, which works only when it is `https://` or `http://localhost`.

## Pairing

One app makes a code and the other one pastes it. Either side can go first.

Open **Settings**, **Connected apps**. Under **Connect an app** pick the side
you are on; each opens its own short form.

**Make a code for the other app** lets another app connect to rapport. Press
**Make a pairing code** and give the other app's owner the code and rapport's
address shown with it. The code works once and lasts 10 minutes.

**I have a code from the other app** connects rapport to another app whose
owner made a code there. Paste the app's address and the code and press
**Connect**.

Both forms ask the same things. The last two sit under **Advanced**, and most
installs leave them alone:

| Option | Meaning |
|---|---|
| **The other app may** | What the other app may do here: see previews of records linked to it, read updates about them, and send updates about its own records. Under **Advanced** the same permissions are named as the protocol's scopes (`previews:read`, `events:read`, `events:write`). |
| **The other app can reach this install to send updates** | Untick for an install on `localhost` or behind a firewall. The other app then reads rapport's updates from its feed, and rapport reads the other app's every 5 minutes. |
| **Allow private addresses** | Needed for an app on the same machine, a LAN, a Docker network or Tailscale. Otherwise rapport refuses to call any loopback or private address. Link-local and cloud metadata addresses are always refused. |
| **This install's server address** | Optional. Where the other app's server should call rapport, when that differs from the address people use, such as `http://rapport:3000` on a Docker network. |

## Linking records

Once paired with Cairn, a deal or company page has a **Connected apps** panel
on its rail:

- **Link a Cairn record**: paste the address of a Cairn project or card.
  rapport asks Cairn for it before linking, and tells Cairn about the link.
- **Start Cairn project**: on a won deal, when Cairn allowed rapport to start
  projects. Pick a name, an optional template id and the members; Cairn adds
  only people who have an active account there with the same email. Cairn
  receives the project name, the deal's title and address, the template and
  the members' emails, never the deal's value, notes or contacts. Pressing it
  twice starts one project; if the deal is later reopened and won again, you
  can start a new project for that win. Projects start only from this button:
  never from an import, the API or the act of winning a deal.
- **Approve or decline peer links**: if the other app links itself to a deal
  or company that rapport has not already linked to that connection, the link
  appears as **Pending approval** on the record's panel. Previews and updates
  stay closed until a member chooses **Approve** (or **Decline** to remove it).
- **Unlink** removes a link here and tells Cairn.

Each linked project shows a small card with its status and progress, for
example *12 of 18 done · as of 3 min ago*. The card loads after the page, so
a slow or unreachable Cairn never holds the deal page up. rapport keeps a
preview for 5 minutes. When Cairn cannot be reached, the card keeps the last
preview with its age; *No longer available* means Cairn no longer shares that
record. Everyone who can see the deal sees the card, even without an account
in Cairn.

## Updates on the timeline

When a linked Cairn project starts, completes a to-do list, crosses a hill
chart milestone, or is archived or restored, the deal's timeline gets one
entry written by **Cairn**, such as *Cairn: To-do list 'Launch checklist'
completed (12 of 18 done)*, with a link back to Cairn. These are system
entries: nobody edits them, and they do not count as contact with the
customer, so a deal can still go stale.

In the other direction rapport tells Cairn when a linked deal is won, lost,
reopened or moves stage. A won deal's value is sent only if the owner ticks
**Include the deal value when a linked deal is won** on the connection.

## Pausing, resuming and disconnecting

Each connection on the **Connected apps** page shows what each side may do,
whether updates are pushed or read from the feed, and the last problem.

- **Pause** stops everything rapport sends; updates wait in its outbox.
- **Resume** first asks the other app whether it still knows this connection
  and is the same install rapport paired with, then sends what waited.
- **Disconnect** ends the connection on both sides. rapport tells the other
  app (and keeps trying for 24 hours if it cannot be reached), then destroys
  the credentials. Links stay as plain addresses.
- **Forget on this install only** ends it here without telling the other app.
  Use it on a restored copy, such as a staging server, so the copy cannot cut
  off the live install.
- **Delete** removes a disconnected connection and its links.

## After a restore

[Restoring a backup](../getting-started/backup.md) pauses every connection
(and outbound webhooks) before rapport starts, so a restored copy can never
post as the live install. The page shows **Paused after a restore**; press
**Resume** on the live install. `bin/rapport restore --keep-connections`
skips the pause, for a real disaster recovery of the live install only.

## For developers

The protocol, its security rules and rapport's endpoints are in
[Link v1](../reference/link-v1.md).
