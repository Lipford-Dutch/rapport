# API tokens

An API token lets a script or an AI agent work in rapport as you, without your
password. What it writes is recorded under your name, with the agent's name
beside it if you gave one. Every member can make their own.

## Make a token

1. Open **Settings**, **API & Agents**, and press **Create a token**.
2. Give it a **Token name** that says where you will use it, such as
   `Claude Code (laptop)`.
3. **Agent label** is the name shown beside yours on timeline entries. You can
   leave it empty.
4. For **Access level** choose **Read-only** if it only needs to look things up,
   or **Read & write**.
5. For **Expiration** choose **30 days**, **90 days**, **1 year** or **Never**.
6. Press **Generate token**, then **Copy token**. rapport shows the token only
   this once. If you lose it, make a new one and revoke the old one.

Under the form, **Quick connect snippets** has ready commands for Claude Code,
Codex and others. Right after you make a token they already contain it.

Keep a token as private as a password. Whoever has it can do what you can do
through the [REST API](../API.md) and the [MCP server](../MCP.md), or only read
if it is read-only.

## See and revoke tokens

**Your tokens** lists each one with its access, when it was last used, and
whether it is **Active**, **Expired** or **Revoked**.

Press **Revoke** beside one and then **OK**. Whatever uses it loses access at
once. A revoked token can't be brought back; make a new one instead.

Owners also see **Team tokens**, everyone else's, and can revoke them.

## What ends a token

| What happens | The member's tokens |
|---|---|
| The token's expiration passes | That token stops working |
| You or an owner press **Revoke** | That token stops working for good |
| An owner [deactivates the member](members.md#deactivating) | All of them are revoked for good. Reactivating the member does not bring them back |
| The member's password is changed or reset | They keep working |
| A backup is restored | Tokens that were active when the backup was made work again, even if you revoked them since. See [Restore](../getting-started/backup.md#restore) |

From the command line on the computer rapport runs on, use
[`bin/rapport token`](../reference/command-line.md#token).
