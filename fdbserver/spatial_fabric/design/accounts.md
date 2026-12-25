# Accounts

The map host signs people in. There's no second service beside it: what the Godot backend (Uro) did for
accounts is served by the listener that serves the map's files and its Socket.IO session, and its state is
rows in the same cluster, under the map's prefix.

Uro's Elixir source is the specification: `V-Sekai-fire/contract-zone-backend` at `f3c1e2f` (MIT). Nothing
of it runs here, and no code of it is copied. Its route names, its JSON bodies and its refusals are kept, so
a client written for Uro signs in without change.

> Note: A bot signs in by the same routes as a person and gets the same kind of session. No route, field or
> branch here tells the two apart.

> Parked on 25 December 2026, and not on `main`. The suites below haven't all passed: see [Where it was
> parked](#where-it-was-parked).

## What's served

Every route is under `/api/v1` unless it says otherwise. A hub serves them only when its accounts are
switched on; with them off, every path is a file of the map, as before.

| Route                        | Does                                                        | Status  |
| ---------------------------- | ----------------------------------------------------------- | ------- |
| `POST /session`              | Sign in with a name and a password                          | Landed  |
| `GET /session`               | Read the session a token names                              | Landed  |
| `POST /session/renew`        | Exchange a token for a new one                              | Landed  |
| `DELETE /session`            | Sign out                                                    | Landed  |
| `OPTIONS` on any route       | Answer a browser's preflight                                | Landed  |
| Socket.IO `login`            | Make the map session act as the token's account             | Landed  |
| `POST /device/code`          | Start a device grant (RFC 8628)                             | Landed  |
| `POST /device/token`         | Poll for the device's session                               | Landed  |
| `GET /device?user_code=`     | Say which client a user code belongs to                     | Landed  |
| `POST /device/approve`       | Approve a user code as the signed-in account                | Landed  |
| `POST /device/deny`          | Refuse a user code                                          | Landed  |
| `GET /device` (no `/api/v1`) | The page a phone opens: it takes the code and approves it   | Landed  |
| `GET /login/<provider>`      | Start a provider's authorisation-code flow, in a browser    | Landed, against a scripted provider |
| `GET /login/<provider>/callback` | Finish it                                               | Landed, against a scripted provider |
| `GET /login/native/<provider>` | Start it for a client that opens a browser                | Landed, against a scripted provider |
| `GET /login/native/<provider>/callback` | Finish it, with a one-time code to the client    | Landed, against a scripted provider |
| `POST /login/native/token`   | Exchange the one-time code for a session                    | Landed, against a scripted provider |

A route is "Landed" when the `accounts` gate judges it. The table is changed in the commit after the one that
lands a route.

A request body is JSON or a form (`application/x-www-form-urlencoded`); a form names a nested field as
`user[username]`. A field may also be in the query. The body wins over the query. Every JSON answer is
written as JavaScript would write it (`canonical_json.h`), like every other JSON text the map sends.

## The token

A session token is `fabric_session_` and then 32 random bytes, written in base64url without padding (58 characters in
all). The mark tells the host that a text is one of its tokens even after the token has ended. The cluster holds
only its digest. A request carries the token in one of three places, looked for in this order:

1. `Authorization: Bearer <token>`
2. `Authorization: <token>`
3. The cookie `session`

A sign-in also sets the cookie: `session=<token>; Path=/; Max-Age=604800; HttpOnly; SameSite=Lax`, with
`Secure` when the host's public address is `https`.

A token lives 168 hours from the moment it's made. Time is the cluster process's Flow clock, read once for
each request and handed to the machine in the event. In the simulator that's simulated time.

Four things are each behind one function, so each can change in one place (`account_secret.h`):

| Function                 | Today                                              | Why it may change                         |
| ------------------------ | -------------------------------------------------- | ----------------------------------------- |
| `account_token_digest`   | BLAKE3 (`contrib/blake3`), lowercase hexadecimal   | It was SHA-256 until the tree had BLAKE3. A session made before the change is signed in again |
| `account_code_challenge` | SHA-256 in base64url, without padding              | Never: RFC 7636 fixes it                  |
| `account_random_bytes`   | OpenSSL's generator; in the simulator, the seeded one | Never, but a test must be able to seed it |
| `derive_password_key`    | PBKDF2-HMAC-SHA256, the iteration count in the row | A stronger function, row by row           |

A password is checked on the run loop in slices of a thousand iterations, one check at a time. The checks wait
in the mailbox of one actor (`PasswordDesk`), so a burst of sign-ins can't hold the loop.

## The session machine

One machine for each token. Its state is the token's row, and nothing else: the machine is made from the row
inside a transaction, given one event, and its actions are carried out in that transaction. Two events on one
token conflict on its row, so the cluster puts them in one order, whichever hubs they arrived at.

| State     | Event                         | Next      | Actions                                                       |
| --------- | ----------------------------- | --------- | ------------------------------------------------------------- |
| `none`    | `sign_in`                     | `live`    | Write the row, expiring in 168 hours                          |
| `none`    | `read`, `renew`, `sign_out`   | `none`    | Refuse                                                        |
| `live`    | `read`                        | `live`    | Answer                                                        |
| `live`    | `renew`                       | `renewed` | Write the successor's row as `live`; this row expires in 60 s |
| `live`    | `sign_out`                    | `none`    | Clear the row                                                 |
| `renewed` | `read`                        | `renewed` | Answer                                                        |
| `renewed` | `renew`                       | `renewed` | Refuse: a token is renewed once                               |
| `renewed` | `sign_out`                    | `none`    | Clear the row                                                 |
| any       | any, at or past the expiry    | `none`    | Refuse. The row is left for the next sign-in to sweep         |

> Important: A request that's refused commits nothing. A read commits nothing either.

The 60 seconds are for a client whose renewal was committed and whose answer was lost: its old token still
reads for that long, and then the client signs in again. It doesn't renew again. Of two renewals of one
token at the same moment, at one hub or at two, the cluster commits one; the other is tried again, finds the
token renewed, and is refused. So a token has one successor.

A sign-in also clears the account's rows that have expired, up to a hundred of them.

## The session routes

`<user>` is the account as its owner sees it: `id`, `username`, `display_name`, `icon`, `banner`,
`biography`, `status`, `status_message`, `email`, `email_confirmed_at`, `email_notifications`,
`user_privilege_ruleset`, `created_at`. `<ruleset>` is `is_admin`, `can_upload_avatars`, `can_upload_maps`,
`can_upload_props`.

| Request                                                                        | Answer                                                                                              |
| ------------------------------------------------------------------------------ | --------------------------------------------------------------------------------------------------- |
| `POST /session` `{"user":{"username"｜"email"｜"username_or_email","password"}}` | 200 `{"data":{"access_token","renewal_token","user":<user>,"user_privilege_ruleset":<ruleset>}}`     |
| `GET /session`                                                                 | 200 `{"user":<user>,"access_token","token_type":"Bearer","expires_in":<milliseconds left>}`          |
| `POST /session/renew`                                                          | 200, the shape of `POST /session`, with a new token                                                  |
| `DELETE /session`                                                              | 200 `{"data":{}}`, and the cookie is cleared                                                        |

`renewal_token` is the same text as `access_token`, as in Uro.

Refusals:

| When                                                     | Status | Body                                                         |
| -------------------------------------------------------- | ------ | ------------------------------------------------------------ |
| Wrong name or password                                   | 401    | `{"message":"Invalid credentials","code":"unauthorized"}`    |
| The account is locked                                    | 423    | `{"message":"Account unavailable","code":"locked"}`          |
| `POST /session` with no `user` object                    | 400    | `{"message":"Bad Request","code":"bad_request"}`             |
| A body that's neither JSON nor a form, or isn't an object | 400    | The same                                                     |
| `GET` or `DELETE /session` with no token                 | 401    | `{"message":"Invalid credentials","code":"unauthorized"}`    |
| The same with an `Authorization` header and a bad token  | 403    | The text `Unauthorized 403`, as `text/plain`                 |
| The same with a cookie and a bad token                   | 401    | `{"message":"Invalid credentials","code":"unauthorized"}`    |
| `POST /session/renew` with no token or a bad one         | 401    | `{"error":{"status":401,"message":"Invalid token"}}`         |
| A path under `/api/v1` that no route has, by any method  | 404    | `{"message":"Not Found","code":"not_found"}`                 |
| Too many wrong passwords, or four checks of one address waiting | 429 | `{"message":"Too Many Requests","code":"too_many_requests"}`, with `Retry-After` |
| A body over 65,536 bytes, on any route                   | 413    | `{"message":"Content Too Large","code":"content_too_large"}` |
| A form that a page of another site sent, on any route    | 403    | `{"message":"Forbidden","code":"forbidden"}`                 |
| The cluster refused the request, on any route            | 500    | `{"message":"Internal Server Error","code":"internal_server_error"}` |

A session of a locked account is nobody's, on every route.

A password attempt is counted in the cluster before the password is looked at: in a window of 15 minutes, 10 for one name
from one address and 100 from one address for any name. A sign-in that succeeds isn't counted. An IPv6 address counts
as its network of 64 bits. The checks of different addresses take turns, so one address can't keep the others waiting.
Behind a proxy every request comes from the proxy's address, so the operator must name the header the proxy writes the
address in (`addressHeader`). There's no limit for one name over all addresses, because anybody could then keep its owner out.

The shapes differ from one route to the next because Uro's do, and a client may depend on each.

## The Socket.IO `login` action

`login` takes one field, `acToken64U_RP1`, as the stock service does. The hub reads it two ways:

- It's the host's key: the session becomes persona 1, the administrator. This is the stock placeholder, and
  the gates that use it are unchanged.
- It's a session token that's `live` or `renewed`: the session becomes the account's persona.

Either way the answer is `{"nResult":0,"sSessionToken":<the token>}`, and anything else is `{"nResult":-1}`.
There's no second action and no second field, so a client and a bot log in the same way.

An account's persona is a number given when the account is made, from 2 upward. Persona 1 stays the key's.
An account whose ruleset has `is_admin` is given the fact `msf_admin(<persona>, "yes")` in the transaction
that writes its row, which is what lets a persona write the map.

The hub reads the session's row again with every action, in the action's own transaction. When the token has ended or run
out, or its account is locked, the open socket is nobody. A client that renewed its token logs in again with the new one.

Over an upstream origin, a login that this map takes isn't forwarded, and neither is anything that holds one of its session
tokens, even one that has ended. Any other login is. A file that comes from the upstream carries `nosniff`, and while accounts are on also
`Content-Security-Policy: sandbox allow-scripts`: its scripts run in an origin of their own, with no storage and without this
host's cookie. That doesn't cover a script of the upstream's that a page of this map itself includes.

`logout` makes the session nobody again. It doesn't end the token: `DELETE /session` does that.

## The device grant

A headset can't type a password. It asks for a code, shows it, and polls; a person who's signed in on a
phone approves the code; the next poll is the headset's session. This host is the RFC 8628 authorisation
server. No provider's device endpoint is called.

1. The device: `POST /device/code` `{"client_id"}`. The answer is `{"device_code","user_code":"XXXX-XXXX",
   "verification_uri","verification_uri_complete","expires_in":600,"interval":5}`.
2. The device polls `POST /device/token`
   `{"grant_type":"urn:ietf:params:oauth:grant-type:device_code","device_code"[,"client_id"]}`.
3. The person opens `verification_uri_complete`, signs in, and approves or denies.
4. The next poll answers 200 in the shape of `POST /session`.

The device code is 32 random bytes in base64url; only its digest is kept. The user code is eight letters of
`BCDFGHJKLMNPQRSTVWXZ`, kept as it is, and unique among the grants that are waiting. A person may type it in
either case, with or without the dash. `verification_uri` is the host's public address and `/device`.

One machine for each grant, kept in the grant's row as the session machine is kept in its row:

| State      | Event                                  | Next       | Actions                                                    |
| ---------- | -------------------------------------- | ---------- | ---------------------------------------------------------- |
| `none`     | `start`                                | `pending`  | Write the row and the user code's row, expiring in 600 s   |
| `pending`  | `poll`                                 | `pending`  | Note the time; answer `authorization_pending`              |
| `pending`  | `approve` by an account                | `approved` | Write the account in the row                               |
| `pending`  | `deny`                                 | `denied`   | Write the row                                              |
| `approved` | `poll`                                 | `none`     | Clear the rows; write a session's row; answer the session  |
| `approved` | `poll`, and the account is locked      | `none`     | Clear the rows; answer `access_denied`                     |
| `denied`   | `poll`                                 | `none`     | Clear the rows; answer `access_denied`                     |
| any        | `poll` sooner than the interval allows | the same   | Add 5 s to the interval; note the time; answer `slow_down` |
| any        | any, at or past the expiry             | the same   | Refuse. The rows are left for the next `start` to sweep    |
| `approved`, `denied` | `approve`, `deny`, `look`    | the same   | Refuse: a code is decided once                             |

A poll's refusals are 400 `{"error":"<code>"}`, checked in this order, which is Uro's:

| Order | Code                     | When                                                          |
| ----- | ------------------------ | ------------------------------------------------------------- |
| 1     | `unsupported_grant_type` | `grant_type` isn't the device grant's                         |
| 2     | `invalid_request`        | No `device_code`                                              |
| 3     | `invalid_grant`          | No grant has that code: never made, redeemed, or spent        |
| 4     | `invalid_client`         | A `client_id` is given and isn't the grant's                  |
| 5     | `expired_token`          | 600 s have passed                                             |
| 6     | `slow_down`              | The last poll was less than the interval ago                  |
| 7     | `access_denied`          | The code was denied, or approved by an account that's locked  |
| 8     | `authorization_pending`  | Nobody has decided yet                                        |

Other refusals:

| When                                                                  | Status | Body                                                        |
| --------------------------------------------------------------------- | ------ | ----------------------------------------------------------- |
| `POST /device/code` with no `client_id`                               | 400    | `{"message":"A client_id is required","code":"bad_request"}` |
| `GET /device`, `approve` or `deny` on a code that's unknown, expired or decided | 404 | `{"message":"Not Found","code":"not_found"}`             |
| The same three without a session                                      | 401, 403 | As `GET /session`                                         |

`GET /api/v1/device?user_code=` answers `{"data":{"client_id","expires_at"}}`. `approve` and `deny` answer
`{"data":{}}`.

The page at `/device` is one HTML document with no outside reference. It asks for the code if the address
has none, asks for a name and a password if the browser has no session, shows which client is asking, and
sends `approve` or `deny`. It's sent with `X-Frame-Options: DENY` and `Cache-Control: no-store`.

A hub that stops in the middle of a grant loses nothing: the grant is its rows. Another hub answers the next
poll. An approval whose commit landed is in the row, and one that didn't is not; the code is approved once
or not at all.

## Signing in through a provider

GitHub is a browser's provider and VRoid Hub is a native client's. What differs between them is data
(`account_provider.h`): the addresses, the scope, the headers, and where the answer holds who the person is.
Both take the same flow, RFC 6749's authorisation code with a verifier (RFC 7636).

> Important: No real provider has been asked. The gate plays both with a script. The listening workload has no
> option for a provider's client id and secret, so a running host names no provider and answers these routes
> with 400. The addresses and the fields of the answers are written from the providers' documents and from
> Uro's source, and were not tried.

In a browser:

1. `GET /login/github` answers `{"url","state","callback_url"}` and sets the cookie `login`, which only these
   routes are sent.
2. The person opens `url` and says yes. The provider sends the browser to the callback with a code.
3. The host exchanges the code, asks who the person is, and sends the browser to `/login?provider=github` with
   the session's cookie. If it failed, the address has `error`, and no session's cookie is set.
   There's no page at `/login` yet: it comes with the front door.

In a native client:

1. The client listens on a port of the person's machine, makes a verifier, and asks
   `GET /login/native/vroid?port=&code_challenge=`. The answer is the same three fields.
2. It opens `url` in a browser. The callback sends that browser to `http://127.0.0.1:<port>/?code=`, or to the
   same address with `error`.
3. The client posts `{"code","code_verifier"}` to `/login/native/token` and is answered as `POST /session` is.
   A code that is unknown, redeemed, older than 60 seconds, or shown without its verifier is 400
   `{"error":"invalid_grant"}`.

The code is this host's own. The provider's code and token are in one call of one hub, and in no row and no
address.

One machine for each sign-in, kept in its row (`login_machine.h`):

| State     | Event                                        | Next      | Actions                                                |
| --------- | -------------------------------------------- | --------- | ------------------------------------------------------ |
| `none`    | `start`                                      | `waiting` | Write the row, expiring in 600 s                       |
| `waiting` | `callback`, from the browser that asked       | `claimed` | Write the row; this request asks the provider          |
| `waiting` | `callback`, from another browser or for another provider | `waiting` | Refuse                                      |
| `claimed` | `callback`                                   | `claimed` | Refuse: a callback is taken once                       |
| `claimed` | `settle`, in a browser                       | `none`    | Clear the row; link or make the account; write a session |
| `claimed` | `settle`, for a native client                | `handed`  | Link or make the account; write the one-time code      |
| `claimed` | `abandon`: the provider named nobody         | `none`    | Clear the row                                          |
| `handed`  | `redeem` with the verifier                   | `none`    | Clear the rows; write a session                        |
| any       | any, at or past the expiry                   | the same  | Refuse. The rows are left for the next `start` to sweep |

The provider is asked between two transactions, because it takes a code once and may be slow. If a hub is lost
between them, nobody can finish that sign-in: it runs out, and the person asks again. No account and no session
is made twice.

Which account a sign-in ends on:

| The identity is held by | Somebody was signed in when it was asked for | It ends on                                      |
| ----------------------- | -------------------------------------------- | ----------------------------------------------- |
| An account              | No, or the same account                      | That account                                    |
| Nobody                  | Yes                                          | Their account, which now holds this one too     |
| Nobody                  | No                                           | A new account                                   |
| An account              | Yes, another account                         | Neither: `identity_taken`                       |

So a second provider is added by signing in to it while signed in, and two accounts are never merged. An
address is no proof here of who somebody is: a person whose provider gives an address that another account has
is told `conflict`, and signs in to that account first. A provider that gives no address leaves `email` null.
An account made this way has no password, and no password signs in to it.

The words in `error`: `invalid_state` (unknown, expired, taken, or another browser's), `invalid_code` (the
provider refused, failed, or didn't answer in ten seconds), `access_denied`, `identity_taken`, `conflict`,
`locked`.

## Several hubs

Any number of hubs, in any number of processes, serve the same accounts, as they serve the same map. A hub
keeps nothing of a session or a grant in memory: every request reads the rows it needs in its own
transaction. So:

- A session made through one hub is every hub's at once.
- A session ended through one hub is refused by every other at its next request.
- A grant may be started at one hub, approved at a second and redeemed at a third, or at the first.
- Two requests that can't both happen (two renewals of one token, two approvals of one code, a redemption
  and another redemption) conflict on the row. The cluster commits one, and the other is refused.
- A hub that stops in the middle of a request loses nothing that it acknowledged, and what it didn't
  acknowledge either landed whole or didn't land.

The one thing a hub holds in memory is the queue of password checks waiting at its `PasswordDesk`. A check
that's lost with its hub was never answered, so the client asks again.

## As a role

A hub runs today inside a tester workload. Nothing in it assumes there's one hub, or that it shares a process
with anything, so recruiting it is a matter of where it's started.

- **Which role.** `WebOrigin`: the role that owns the listener for files and the WebSocket carrier. The
  routes here arrive on that listener, so they're that role's. An `Edge` needs no part of this but the check
  of a token, below.
- **What a recruit needs.** The database, the map's prefix, and the address people reach the host at. It has
  no state to hand over when it's replaced.
- **How another role checks a token.** There are two ways, and both exist.

| Way | What | When it's right |
| --- | ---- | --------------- |
| Read the rows | `read_session_of_digest` (`account_service.h`), called inside the asker's own transaction with the token's digest and the time: it reads `("account","session",<digest>)` and the account's row | The asker is about to commit on the strength of the token |
| Ask over Flow | `SessionVerifyRequest` with the token's digest; the reply is `SessionVerifyReply` with `found`, `account`, `persona`, `expires_at` and the `read_version` it's true as of (`account_role.h`) | The asker has no transaction of its own, or only admits a connection |

Reading the rows is the one to use where strict serializability matters. The check is then part of the same
transaction as the action it allows: a session that was ended before that transaction commits makes it
conflict or read the session gone. An answer over Flow is true only as of its read version, and is stale by
the time it's used. That's good enough to admit a connection, and not good enough to commit by.

An island authority has a tick of 15.6 ms and can't read two rows for each tick. It reads them once in the
transaction that admits the participant, keeps a watch on the session's row, and drops the participant when
the watch fires and the row is gone or its time is up. The token goes no further than the process its client
gave it to: what crosses to another process is its digest.

## A request that's repeated

The simulator makes a commit's outcome unknown, and a real cluster does it too. A request that writes
therefore draws what it needs (a token, a code, a name for the request) before its first attempt, and writes
the request's outcome under its name in the transaction that does the work. An attempt after the first
looks there before it does anything. So a sign-in makes one session, a redeemed grant makes one session, and
a poll that was told `slow_down` adds its five seconds once.

The outcome row holds a word such as `ok` or `slow_down`, or an inventory's entry, never a token. Each writing transaction clears
the outcome rows older than ten minutes.

## Rows

Keys are tuples under the hub's prefix, like the map's own. A time is milliseconds of the Flow clock, and in
a key it's twenty decimal digits. A value is JSON, written canonically, unless it says otherwise.

| Key                                                  | Value                                                                    |
| ---------------------------------------------------- | ------------------------------------------------------------------------ |
| `("account","row",<account id>)`                     | The account: see below                                                   |
| `("account","by_username",<username>)`               | The account id, as text                                                  |
| `("account","by_email",<email, lowercase>)`          | The account id, as text                                                  |
| `("account","persona_counter")`                      | The last persona given, as decimal text                                  |
| `("account","session",<token digest>)`               | `{"account","state","expires_at","created_at"}`                          |
| `("account","session_by_account",<account id>,<expiry>,<token digest>)` | The token digest                                      |
| `("account","password_attempt",<window>,<digest of who and for what>)` | How many passwords were tried, as decimal text         |
| `("account","device",<device code digest>)`          | `{"user_code","client_id","state","account","interval","polled_at","expires_at"}` |
| `("account","device_by_user_code",<user code>)`      | The device code's digest                                                 |
| `("account","device_by_expiry",<expiry>,<device code digest>)` | The device code digest, then the user code                     |
| `("account","identity",<provider>,<provider's id>)`  | The id of the account that holds it, as text                             |
| `("account","identity_by_account",<account id>,<provider>,<provider's id>)` | Empty                                             |
| `("account","login_state",<state digest>)`           | `{"provider","state","native","proof","asker","account","claim","verifier","port","expires_at"}` |
| `("account","login_by_code",<code digest>)`          | The sign-in's state digest                                               |
| `("account","login_by_expiry",<expiry>,<state digest>)` | The state digest, then the one-time code's digest if there is one     |
| `("account","inventory",<account id>,<entry id>)`   | An entry of the person's inventory (`inventory_service.h`)               |
| `("account","outcome",<time>,<request name>)`        | The outcome's word, or the entry an inventory request added or took     |

The account's row: `id` (a version 4 UUID as text), `username`, `email`, `display_name`, `persona`,
`password` (`scheme`, `iterations`, `salt` and `key`, the last two in base64url), `locked_at`,
`email_confirmed_at`, `email_notifications`, `created_at`, and `privileges` (`is_admin`,
`can_upload_avatars`, `can_upload_maps`, `can_upload_props`, `can_upload_shared_files`). The row has no
`icon`, `banner`, `biography` or `status_message` yet: an answer sends them as `null`, and `status` as
`offline`.

No row holds a password, a session token, a device code, or anything that a provider gave but who the person is.

## Seeding

There's no registration yet. An account is made by a first sign-in through a provider, or by the host's operator: `seed_account` writes one account if
its username isn't taken and leaves an account that exists as it is, as Uro's seeds do. The listening
workload serves the routes when its option `publicBase` gives the address people reach it at, and makes one
account from its options `accountUsername`, `accountEmail`, `accountPasswordFile` and `accountIsAdmin`. The password is the first line of that file,
because the tester writes every option in its trace.

## What differs from Uro, and why

The rule is the map's own: where the source plainly didn't mean what it does, the host does what was meant,
and each such place is listed. Where Uro is merely unusual, the host does the same.

Done as meant:

| Uro                                                                              | Here                                                                  |
| -------------------------------------------------------------------------------- | --------------------------------------------------------------------- |
| The cookie's `Max-Age` is the lifetime in milliseconds, about nineteen years      | Seconds                                                               |
| A locked account still signs in with its password                                 | Refused with the body Uro already has for it                          |
| Any request made with a token over an hour old mints another token, and the old one lives out its week | Only `POST /session/renew` mints one, and the old one ends in 60 s |
| `POST /session` without `user` raises, and the answer is the framework's error page | 400 in the shape of every other refusal                              |
| Two grants may be given the same user code                                        | A code that's waiting isn't given again                               |
| `verification_uri` names a page the frontend doesn't have                          | The listener serves the page                                          |
| Sessions are a file on one node                                                   | Rows in the cluster, so any hub answers for any session               |
| An expired grant is deleted when someone next starts one                          | The same, through an index by expiry, a hundred at a time             |

Kept, though unusual:

- `POST /session` and `GET /session` answer in different shapes, and `POST /session/renew` refuses in a
  third.
- A bad token is 403 as plain text when it came in `Authorization`, and 401 as JSON when it came in the
  cookie.
- `renewal_token` repeats `access_token`.
- A poll that comes too soon adds five seconds for the rest of the grant's life.
- A route's wrong method is 404, not 405.

Different by design:

- The token isn't a signed UUID. It's random, and the cluster holds its digest, so a copy of the database
  can't be used to sign in and there's no signing key to keep.
- The password's key is PBKDF2, because the tree's OpenSSL has no bcrypt. **A hash carried over from Uro
  can't be checked here.** The rule for a migration: an account that's brought over keeps `scheme` as
  `bcrypt` and Uro's string as `key`; such an account can't sign in with a password until the tree has a
  bcrypt check, and when it has one, a successful sign-in rewrites the row as PBKDF2. Until then the account
  signs in through a provider or its password is set again.
- A member's order inside a JSON object is fixed here (`message`, then `code`). Uro's depends on its
  runtime.
- The second factor (`totp_code`, `backup_code`) isn't checked, because no account here has one yet.

## The rest of Uro's surface

| Uro's routes                                             | Status  | Reason, or what it becomes                                         |
| -------------------------------------------------------- | ------- | ------------------------------------------------------------------ |
| `POST`, `GET`, `DELETE /session`, `POST /session/renew`  | Ported  | Above                                                              |
| `/device/code`, `/device/token`, `/device`, `approve`, `deny` | Ported | Above                                                           |
| `POST /login`, `GET`/`DELETE /dashboard` aliases         | Planned | The browser's sign-in, with the user portal                        |
| `GET /login/github`, its callback                        | Ported  | `state` is bound to the browser and checked. Not tried with GitHub itself |
| `GET /login/native/vroid`, its callback                  | Ported  | The client gets a one-time code, never the provider's token. Not tried with VRoid Hub itself |
| Several providers on one account                         | Ported  | `identity` rows; linking decided in the callback's transaction     |
| `POST /registration`, `POST /users`                      | Planned | With the user portal. Until then accounts are seeded               |
| `GET /profile`, `GET`/`PATCH /users/:id`, e-mail confirm | Planned | With the user portal                                               |
| TOTP and backup codes                                    | Planned | After sign-in by a provider works                                  |
| Passkeys                                                 | Planned | After sign-in by a provider works                                  |
| Identity proofs                                          | Planned | After sign-in by a provider works                                  |
| Friends                                                  | Planned | Facts between personas, read by the rules                          |
| `/shards` (the zone registry)                            | Replaced | A map object that names an authority zone, and a row for its heartbeat: `GET /directory/<class>/<index>` |
| `/avatars`, `/maps`, `/props` and their dashboard routes | Planned | Map objects whose resource is a content address                    |
| `/storage`, `/chunks/*`                                  | Planned | The content store                                                  |
| `/admin`                                                 | Planned | Actions of the staff portal                                        |
| `/loop/commit`                                           | Dropped | It drives a training loop that isn't part of the host              |
| `/openapi`, `/docs`                                      | Dropped | `asyncapi.yaml` is the contract, and it's a file of the tree       |
| `/health`, `/lobby/servers`                              | Planned | With the zone registry                                             |

## The gate

`accounts`, `accounts_hubs`, `account_guards` and `providers` run in the simulator on two seeds, twice each, and each seed's two runs must
end on one `Unseed`. What `accounts` judges with one hub, and the defect planted to prove it can see:

| Claim                                                                   | Planted control                                                   |
| ----------------------------------------------------------------------- | ----------------------------------------------------------------- |
| A wrong password is refused with the exact 401 body                     | `session_any_password`: any password signs in                     |
| After `DELETE /session` the token no longer reads                       | `logout_keeps_session`: the row stays                             |
| A request with no valid token is refused and no row changes             | A forged token, in the suite                                      |
| A session token logs the Socket.IO session in as the account's persona  | `login_any_token`: any text logs in as persona 2                  |
| A device code expires after 600 simulated seconds                       | `device_clock_held`: the grant's clock never moves                |
| A poll that comes too soon is told `slow_down`, and the interval grows  | `device_no_slow_down`: the interval isn't checked                 |
| A grant survives its hub: approved once, redeemed once                  | `device_redeem_twice`: a redeemed grant's rows stay               |

What `accounts_hubs` judges with three hubs, each on a simulated process of its own, while the simulator clogs
connections and stops and restarts the cluster's machines:

| Claim                                                                              | Planted control                                           |
| ---------------------------------------------------------------------------------- | --------------------------------------------------------- |
| A session made at one hub reads at the other two at once                           |                                                           |
| A session ended at one hub is refused at the others, and to a process asked over Flow | `session_cached`: a hub goes on believing what it once read |
| Two hubs renew one token at one moment while the third reads it: one new token     | `renew_mints_twice`: a renewed token renews again          |
| Two hubs approve one code at one moment: one approval, one redemption, one session | `device_approve_twice`: an approved code is approved again |
| Three hubs sign one account in at one moment: three sessions                       |                                                           |
| A hub stopped mid-renewal: the token has one successor, and what was acknowledged still reads |                                                 |
| A hub stopped mid-redemption: the grant makes one session, not two and not none    |                                                           |
| A token one hub gave logs a map session in at another                              |                                                           |

What `account_guards` judges, with a map laid over another:

| Claim                                                                                   | Planted control                                                |
| --------------------------------------------------------------------------------------- | -------------------------------------------------------------- |
| No session token and no key of this map's is sent to the upstream, good or ended        | `forward_own_key`: a login goes to both                      |
| A page of the upstream's can't act as the person signed in here                         | `upstream_unsandboxed`: it's served as this map's own          |
| An open socket writes nothing once its token has ended or its account is locked         | `socket_outlives_session`: it stays who it was                 |
| A locked account's session neither reads nor renews                                     | `locked_session_reads`: it does                                |
| Forty wrong passwords at once: ten are looked at, and another address signs in          | `burst_passes`: all forty are looked at                        |
| A body too large for a row is answered                                                  | `body_unbounded`: the connection is never answered             |
| Another site's form doesn't sign the browser in                                         | `cross_site_form`: it does                                     |

What `providers` judges, with GitHub and VRoid Hub each played by a script that checks what it's sent:

| Claim                                                                              | Planted control                                           |
| ---------------------------------------------------------------------------------- | --------------------------------------------------------- |
| Two providers end on one account, and no second account is made                    | `login_forgets_asker`: who asked is forgotten, so a second account is made |
| A sign-in that one browser started isn't finished by another                       | `login_unbound`: any browser's callback is taken          |
| A forged state changes no row, and the provider isn't asked                         | A forged state, in the suite                              |
| A sign-in expires after 600 simulated seconds, and a one-time code after 60        | `login_clock_held`: the sign-in's clock never moves       |
| One new person at two hubs at one moment is one account                            |                                                           |
| A hub lost in the middle of a sign-in: the person asks again, and has one account  |                                                           |
| No row holds a provider's code or token, or a client's secret                       |                                                           |

In `accounts_hubs`, the driver's own hub is the one that's stopped. The other two are reached over Flow, so their requests cross
the simulator's network; a request sent again after a failed connection carries the same identifier and is
run once.

> Warning: These gates leave the Redwood storage engine out. Redwood's page split compares keys through
> `commonPrefixLength` in `flow/Arena.h`, which reads words from unaligned bytes; this tree's compiler turns
> that into aligned vector loads, and keys with a long shared prefix, as a session's are, end the storage
> server with a segmentation fault. That's a defect of the tree, not of these rows, and it must be mended
> before a cluster on Redwood holds accounts.

## Where it was parked

The branch is `accounts-on-map-host`, on `map-host-repairs` at `d08cb820`. The simulator server was built once from it, in a
cached build and not in the hermetic gates. After that build, only suites changed, with one code change: the length of the
window for password attempts became a field of `AccountService`.

| Suite            | On that server                                                                                              |
| ---------------- | ----------------------------------------------------------------------------------------------------------- |
| `directory`      | Passed: two seeds, twice each, one `Unseed` a seed, and both controls caught                                |
| `providers`      | Passed the same way, with its three controls caught                                                         |
| `hub`            | Passed the same way, with its three controls caught                                                         |
| `account_guards` | Passed on two seeds, twice each. One of its seven controls ran and was caught: `body_unbounded`. The rest never ran |
| `inventory`      | Failed one check of 16: the suite expected a token of the old length. Both controls failed on the ownership and restart checks. The suite is corrected and hasn't run since |
| `accounts`       | Failed one check of 77: the suite counted the rows of password attempts as a change. Stopped before its controls. The suite is corrected and hasn't run since |
| `accounts_hubs`  | Stopped before a result. It passed with its controls before the account guards were written                 |
| `web_socket`, `overlay` | Not run on this server. They passed with their controls before the directory, the inventory and the guards |
| `rules`, `guest` | Not run whole. `rules` passed one seed with the directory's rule, and none with the inventory's. `guest` passed two seeds before the directory's reads were wired in |

Never run: the gates `accounts`, `directory`, `inventory`, and `spatial_fabric_model` through `nix run .#gates`; the codec
test with the chunked responses; and any sign-in through a real provider.

Next:

1. Rebase on `map-host-repairs` when it's complete. Two files conflict, `map_dispatch.h` and `flake.nix`, and both sides are kept
   in each. The object rows then have a layout byte, and the guest lists children another way; the directory's
   reads compiled against both.
2. Build once, and run every suite in the table with its controls.
3. Run the gates, `clang-format` and `documentation` among them.
4. Give a host its providers' identifiers and secrets by file, and build the page at `/login`.
