# Accounts

The map host signs people in. There's no second service beside it: what the Godot backend (Uro) did for
accounts is served by the listener that serves the map's files and its Socket.IO session, and its state is
rows in the same cluster, under the map's prefix.

Uro's Elixir source is the specification: `V-Sekai-fire/contract-zone-backend` at `f3c1e2f` (MIT). Nothing
of it runs here, and no code of it is copied. Its route names, its JSON bodies and its refusals are kept, so
a client written for Uro signs in without change.

> Note: A bot signs in by the same routes as a person and gets the same kind of session. No route, field or
> branch here tells the two apart.

## What's served

Every route is under `/api/v1` unless it says otherwise. A hub serves them only when its accounts are
switched on; with them off, every path is a file of the map, as before.

| Route                        | Does                                                        | Status  |
| ---------------------------- | ----------------------------------------------------------- | ------- |
| `POST /session`              | Sign in with a name and a password                          | Planned |
| `GET /session`               | Read the session a token names                              | Planned |
| `POST /session/renew`        | Exchange a token for a new one                              | Planned |
| `DELETE /session`            | Sign out                                                    | Planned |
| `OPTIONS` on any route       | Answer a browser's preflight                                | Planned |
| Socket.IO `login`            | Make the map session act as the token's account             | Planned |
| `POST /device/code`          | Start a device grant (RFC 8628)                             | Planned |
| `POST /device/token`         | Poll for the device's session                               | Planned |
| `GET /device?user_code=`     | Say which client a user code belongs to                     | Planned |
| `POST /device/approve`       | Approve a user code as the signed-in account                | Planned |
| `POST /device/deny`          | Refuse a user code                                          | Planned |
| `GET /device` (no `/api/v1`) | The page a phone opens: it takes the code and approves it   | Planned |
| `GET /login/github`          | Start GitHub's authorisation-code flow                      | Planned |
| `GET /login/github/callback` | Finish it                                                   | Planned |

A route is "Landed" when the `accounts` gate judges it. The table is changed in the commit after the one that lands a route.

A request body is JSON or a form (`application/x-www-form-urlencoded`); a form names a nested field as
`user[username]`. A field may also be in the query. The body wins over the query. Every JSON answer is
written as JavaScript would write it (`canonical_json.h`), like every other JSON text the map sends.

## The token

A session token is 32 random bytes, written in base64url without padding (43 characters). The cluster holds
only its digest. A request carries the token in one of three places, looked for in this order:

1. `Authorization: Bearer <token>`
2. `Authorization: <token>`
3. The cookie `session`

A sign-in also sets the cookie: `session=<token>; Path=/; Max-Age=604800; HttpOnly; SameSite=Lax`, with
`Secure` when the host's public address is `https`.

A token lives 168 hours from the moment it's made. Time is the cluster process's Flow clock, read once for
each request and handed to the machine in the event. In the simulator that's simulated time.

Three things are each behind one function, so each can change in one place (`account_secret.h`):

| Function                 | Today                                              | Why it may change                         |
| ------------------------ | -------------------------------------------------- | ----------------------------------------- |
| `account_token_digest`   | SHA-256, lowercase hexadecimal                     | BLAKE3, when the tree has it              |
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
| `renewed` | `renew`                       | `renewed` | Write another successor's row as `live`                       |
| `renewed` | `sign_out`                    | `none`    | Clear the row                                                 |
| any       | any, at or past the expiry    | `none`    | Refuse. The row is left for the next sign-in to sweep         |

> Important: A request that's refused commits nothing. A read commits nothing either.

The 60 seconds are for a client whose renewal was committed and whose answer was lost: its old token still
reads, and renews again.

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
| Too many password checks are waiting                     | 503    | `{"message":"Service Unavailable","code":"service_unavailable"}` |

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

## A request that's repeated

The simulator makes a commit's outcome unknown, and a real cluster does it too. A request that writes
therefore draws what it needs (a token, a code, a name for the request) before its first attempt, and writes
the request's outcome under its name in the transaction that does the work. An attempt after the first
looks there before it does anything. So a sign-in makes one session, a redeemed grant makes one session, and
a poll that was told `slow_down` adds its five seconds once.

The outcome row holds a word such as `ok` or `slow_down`, never a token. Each writing transaction clears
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
| `("account","session_by_account",<account id>,<token digest>)` | The expiry, as decimal text                                    |
| `("account","device",<device code digest>)`          | `{"user_code","client_id","state","account","interval","polled_at","expires_at"}` |
| `("account","device_by_user_code",<user code>)`      | The device code's digest                                                 |
| `("account","device_by_expiry",<expiry>,<device code digest>)` | The user code                                                  |
| `("account","outcome",<time>,<request name>)`        | The outcome's word                                                       |

The account's row: `id` (a version 4 UUID as text), `username`, `email`, `display_name`, `persona`,
`password` (`scheme`, `iterations`, `salt` and `key`, the last two in base64url), `locked_at`,
`email_confirmed_at`, `email_notifications`, `created_at`, `icon`, `banner`, `biography`, `status`,
`status_message`, and `privileges` (`is_admin`, `can_upload_avatars`, `can_upload_maps`,
`can_upload_props`, `can_upload_shared_files`).

No row holds a password, a session token or a device code.

Rows to come, named now so that they don't collide: `("account","identity",<provider>,<provider's id>)`,
`("account","identity_by_account",…)`, `("account","login_state",<state digest>)`.

## Seeding

There's no registration yet. An account is made by the host's operator: `seed_account` writes one account if
its username isn't taken and leaves an account that exists as it is, as Uro's seeds do. The listening
workload makes one from its options `accountUsername`, `accountEmail`, `accountPassword` and
`accountIsAdmin`.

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
| `GET /login/github`, its callback                        | Planned | Next: an outbound HTTPS call, then the flow, with `state` bound to the browser and checked |
| `GET /login/native/vroid`, its callback                  | Planned | After GitHub. The client gets a one-time code, never the provider's token |
| Several providers on one account                         | Planned | `identity` rows; linking decided in the callback's transaction     |
| `POST /registration`, `POST /users`                      | Planned | With the user portal. Until then accounts are seeded               |
| `GET /profile`, `GET`/`PATCH /users/:id`, e-mail confirm | Planned | With the user portal                                               |
| TOTP and backup codes                                    | Planned | After sign-in by a provider works                                  |
| Passkeys                                                 | Planned | After sign-in by a provider works                                  |
| Identity proofs                                          | Planned | After sign-in by a provider works                                  |
| Friends                                                  | Planned | Facts between personas, read by the rules                          |
| `/shards` (the zone registry)                            | Planned | A map object that names an authority zone, and a row for its heartbeat |
| `/avatars`, `/maps`, `/props` and their dashboard routes | Planned | Map objects whose resource is a content address                    |
| `/storage`, `/chunks/*`                                  | Planned | The content store                                                  |
| `/admin`                                                 | Planned | Actions of the staff portal                                        |
| `/loop/commit`                                           | Dropped | It drives a training loop that isn't part of the host              |
| `/openapi`, `/docs`                                      | Dropped | `asyncapi.yaml` is the contract, and it's a file of the tree       |
| `/health`, `/lobby/servers`                              | Planned | With the zone registry                                             |

## The gate

`accounts` runs in the simulator on two seeds, twice each, and each seed's two runs must end on one
`Unseed`. What it judges, and the defect planted to prove it can see:

| Claim                                                                   | Planted control                                                   |
| ----------------------------------------------------------------------- | ----------------------------------------------------------------- |
| A wrong password is refused with the exact 401 body                     | `session_any_password`: any password signs in                     |
| After `DELETE /session` the token no longer reads                       | `logout_keeps_session`: the row stays                             |
| A request with no valid token is refused and no row changes             | A forged token, in the suite                                      |
| A session token logs the Socket.IO session in as the account's persona  | `login_any_token`: any text logs in as persona 2                  |
| A device code expires after 600 simulated seconds                       | `device_clock_held`: the grant's clock never moves                |
| A poll that comes too soon is told `slow_down`, and the interval grows  | `device_no_slow_down`: the interval isn't checked                 |
| A grant survives its hub: approved once, redeemed once                  | `device_redeem_twice`: a redeemed grant's rows stay               |
