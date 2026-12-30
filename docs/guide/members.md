# Members and roles

Everyone who uses rapport signs in with their own email address and password.
Each account has one of two roles.

| Role | Can |
|---|---|
| **Owner** | Everything a member can, plus permanently erasing contacts, companies or deals (with typed `DELETE <name>` confirmation), managing all team views, and managing **General**, **Users**, **Custom fields**, **Pipelines**, **Packs**, **Webhooks** and **Connected apps** under **Settings** in the sidebar. |
| **Member** | Work every record: add, change and archive contacts, companies, deals, tasks and activities; import and export; create private or team views and manage their own views; use templates and search; make their own API tokens under **Settings**, **API & Agents**. |

A member who opens a page only owners may use (from an old link, say) gets a
page that says **Only owners can open this**, names the owners to ask, and
links back to Today.

The first account, made at [first run](../getting-started/first-run.md), is
an owner.

## Adding a member

Owners open **Settings**, **Users**, press **Add a member** and fill in the
form: **Name**, **Email address**, a **Password** of at least 8 characters,
**Confirm password**, and a **Role**: **Member** (the default) or **Owner**.
Press **Add member**, then give the person their email and password.

**Make owner** beside a name promotes a member, and **Make member** turns an
owner back into a member; the last active owner can be neither demoted nor
deactivated. An owner can also be added from the command line on the computer
rapport runs on:

```sh
bin/rapport user add --name "Pat Lee" --email pat@example.com --role owner
```

It asks for the password; passwords are never typed as part of the command.
`bin/rapport user list` lists every account, and `bin/rapport user role
<email> owner|member`, `user deactivate <email>` and `user reactivate <email>`
do what the buttons on the **Users** page do, with the same rules.

## Passwords

Change your own by clicking your name at the bottom of the sidebar: type the
current password, then the new one twice. It signs you out everywhere else.
The same page has the **Theme** switch: **Light**, **Dark** or **System**,
kept in that browser.

There is no "forgot password" email. An owner resets someone else's password on
the **Users** page: **Reset password**, type the new one twice, **Save
password**. It signs them out everywhere; their API tokens keep working. From
the command line, `bin/rapport user passwd <email>` does the same, for any
account.

## Deactivating

**Deactivate** on the **Users** page stops someone signing in and signs them
out everywhere at once. Their records, tasks and timeline entries stay, under
their name. You cannot deactivate your own account.

It also revokes their [API tokens](api-tokens.md) for good, so scripts and
agents that work as them stop. **Reactivate** lets the person sign in again but
does not bring the tokens back: they make new ones.

## Signing in

The sign-in page asks for the email address and password. Attempts are limited
to ten within three minutes per IP address and ten within three minutes per
account email; past either limit it says "Too many sign-in attempts" (HTTP 429)
until the window clears. Limiting per account stops password guessing across
changing addresses, with the trade-off that anyone who knows a member's email
address can temporarily lock that account out for three minutes by sending ten
wrong passwords.

A browser stays signed in until it has gone 30 days unused. **Your account**
(your name in the sidebar) lists the browsers you are signed in on;
**Sign out other sessions** leaves only the one you are using.

## Agents

Scripts and AI agents do not use the sign-in page. On the computer rapport
runs on they work through the [command line](../reference/command-line.md)
and the [MCP server](../MCP.md), acting for a named member (`--as`). From
anywhere else they use an [API token](api-tokens.md) a member makes under **Settings**,
**API & Agents**, for the [REST API](../API.md), the remote MCP endpoint or
the command line after `bin/rapport login`, and act as that member. Whatever
they write is recorded under the member, with the agent's name beside it.
