# Link v1

Link v1 is the small HTTP and JSON protocol two independently installed
Lipford-Dutch apps use to pair, show previews of each other's records and
push signed events. Its specification, JSON Schemas, fixtures and Standard
Webhooks test vectors live in the `link-protocol` repository; rapport follows
its `SPEC.md` and implements the core plus the **rapport <-> cairn** profile.
For what an owner and a member do, see [Connected apps](../guide/connected-apps.md).

## Endpoints rapport serves

| Route | Auth | What |
|---|---|---|
| `GET /.well-known/lipford-dutch.json` | none | Discovery: `protocol`, `app`, `version`, `instance_id`, `endpoints`. No names, counts or emails. |
| `POST /api/link/v1/pair` | the one-use code | Pairing as the issuer. At most 10 attempts a minute per address; every code failure is the same `400 pairing_code_invalid`; a code is void after 5 wrong attempts. |
| `GET /api/link/v1/connection` | bearer | The connection document. Works while paused. |
| `DELETE /api/link/v1/connection` | bearer | Revoke, idempotently (`status_reason: peer_revoked`). |
| `POST /api/link/v1/previews` | `previews:read` | Previews of 1 to 25 deals or companies with an **accepted link to this connection**; anything else — including pending peer-initiated links and contacts — is `null`. Title, status, company name and time only: never value, notes, emails, phones or people. |
| `GET /api/link/v1/events` | `events:read` | The pull feed of what rapport sends this peer, oldest first, `limit` 1 to 100, kept 14 days (`410 cursor_expired` after). |
| `POST /api/link/v1/events` | `events:write` | One pushed event, Standard Webhooks signed. |

Every non-2xx answer is an `error.schema.json` document. Bodies over 1 MiB
answer `413`. Bearer tokens are `ldlink_` tokens issued at pairing; API
tokens, agent tokens and sessions never work here, and a connection token
never works on `/api/v1` or `/mcp`.

## Security

- **Credentials.** The token a peer presents is stored only as its SHA-256
  digest. The peer's token and both signing secrets rapport must use are
  encrypted at rest with a key derived from `SECRET_KEY_BASE`; restoring onto
  an install with another `SECRET_KEY_BASE` means pairing again.
- **Origins.** Peers are identified by origin only (`https://host[:port]`,
  `http://` only for `localhost`, `127.0.0.1`, `[::1]`). A preview, link or
  timeline URL on any other origin is discarded.
- **Outbound calls** go through `Rapport::Webhooks::Address`: the host is
  resolved and every address checked (loopback, RFC 1918 and RFC 4193 private,
  link-local and `169.254.169.254`, CGNAT and Tailscale `100.64.0.0/10`,
  multicast, unspecified), unless the owner allowed private addresses on that
  connection. Link-local and cloud metadata addresses, and IPv6 ranges that
  tunnel to IPv4, are refused even then. The socket is pinned to the checked IP, proxy variables are
  ignored, redirects are never followed, responses are capped at 1 MiB, and
  timeouts are 3 s for previews and 10 s otherwise.
- **Pushed events** are checked in the specification's order: token,
  `webhook-timestamp` within ±300 s (`401 timestamp_out_of_window`), then each
  `v1,` entry of `webhook-signature` compared in constant time with
  HMAC-SHA256 over the raw body bytes as received (`401 signature_invalid`),
  then the envelope and profile schemas and `id = webhook-id`
  (`400 invalid_request`). A `webhook-id` seen before is acknowledged and
  ignored. Events are applied after the reply.
- **Pause and revoke.** A paused connection answers `423 connection_paused`
  to everything but `GET`/`DELETE /connection` and sends nothing; a revoked
  one answers `401 connection_revoked`.

## rapport <-> cairn

| Direction | Events |
|---|---|
| Cairn to rapport | `project.created`, `todo_list.completed`, `hill_chart.milestone`, `project.archived`, `project.restored` become one system timeline note per deal or company with an accepted link (`system_entry: true`, `agent_name: "Cairn"`, at most one per event and record, never touching `last_activity_at`); `link.created` and `project.created` auto-accept only for records this install already linked to that connection and otherwise wait as pending links for a member's approval; `link.deleted` removes links. An event whose `cause` is one of rapport's own is ignored. |
| rapport to Cairn | `deal.won` (value only with `share_deal_value`), `deal.lost`, `deal.reopened`, `deal.stage_changed` for deals with an accepted link to a Cairn project or card; `link.created`, `link.deleted` when a member links, declines or unlinks here. |

Pushes retry after 1 m, 5 m, 30 m, 2 h, 6 h and 12 h, honour `Retry-After`
on `429` and `503`, stop on `400`, `401` and `403`, and pause the connection
(`delivery_failures`) after three dead deliveries in a row. Every event stays
on the pull feed.

**Start project** sends `POST {cairn}/api/projects` with the connection's
token, an `Idempotency-Key` scoped to the win (`rapport:deal:<id>:won:<closed_at>`
in UTC so each win can start one project while a double-click replays safely)
and the closed body of `rapport-cairn-project-create-request.schema.json`, and
links the deal to the project in the reply.

## Contract tests

The schemas are copied unchanged into `lib/rapport/link/schemas/` and the
fixtures and signing vectors into `test/fixtures/files/link_v1/`, both pinned
to the `link-protocol` commit in `PINNED`. rapport checks every document it
receives against them at runtime, and `test/lib/link/contract_test.rb` checks
that every valid fixture passes, every invalid one fails, every signing vector
gives its signature and verdict, and every payload rapport sends conforms. CI
needs no other checkout. With one, run the extended checks too:

```sh
LINK_PROTOCOL_DIR=../link-protocol bin/rails test test/lib/link/contract_test.rb
```

To move to a newer specification, copy `schemas/` and `fixtures/` again, write
the new commit to both `PINNED` files and run the tests.
