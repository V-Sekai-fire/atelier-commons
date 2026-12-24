# C. Uro as the specification to port (condensed from the sub-study's report)

Read-only. czb = `V-Sekai-fire/contract-zone-backend` main at `f3c1e2f3adfe26d718d7d729f1b36028bed7ce58`. PR = `V-Sekai/uro`
#122 (open, unmerged, head `6e4632cb`). sf = `fdbserver/spatial_fabric/` at `spatial-fabric-version-003`. Pow 1.0.39 and
PowAssent 0.4.18 internals were NOT read (marked [lib]); Assent 0.2.13 was.

## 1. Routes (`lib/uro/router.ex`; all under `/api/v1`, pipeline `:api`, unless noted)

Pipelines: `:authenticated` → 401 `{"message":"Invalid credentials","code":"unauthorized"}`; `:authenticated_admin` → 403
plain text `Unauthorized 403`; `:authenticated_user` (`ChooseAuth`): with an `Authorization` header a bad token is 403
plain text, without one 401 JSON. Unknown route → 404 JSON `{"code":"not_found",…}`.

| Group | Routes | Controller (lib/uro/controllers/) |
|---|---|---|
| session | POST `/session` (login_client, authentication.ex:448); POST `/session/renew` (:511); GET, DELETE `/session` (:247, :485; authenticated_user); POST `/login` (:367); aliases GET, DELETE `/dashboard` | Authentication |
| login per provider | GET `/login/:provider` (:120); GET `/login/:provider/callback` (:161) | Authentication |
| device grant | POST `/device/code` (device_grant.ex:32); POST `/device/token` (:58); GET `/device?user_code=` (:89), POST `/device/approve` (:104), POST `/device/deny` (:119), the last three authenticated_user | DeviceGrant |
| native app (PR only) | GET `/login/native/:provider`, GET `/login/native/:provider/callback`; only `vroid` allowed, else 404 plain text `Provider not supported` | Authentication |
| registration | POST `/registration` (user.ex:212); POST `/users` (:158) | User |
| profile | GET `/profile` (user.ex:81); TOTP: POST `/profile/totp`, POST `/profile/totp/confirm`, DELETE `/profile/totp` (second_factor.ex:34, 61, 81) | User, SecondFactor |
| passkeys | GET `/profile/passkeys`, POST `/profile/passkeys/challenge`, POST `/profile/passkeys`, DELETE `/profile/passkeys/:id`; POST `/login/passkey/challenge`, POST `/login/passkey` (passkey.ex:76, 41, 64, 88, 100, 132) | Passkey |
| identity proofs | POST `/identity_proofs`, GET `/identity_proofs/:id` (identity_proof_controller.ex:9, 42) | IdentityProof |
| users, friends | GET `/users`, GET/PATCH `/users/:user_id`, e-mail confirm and update, GET/POST/DELETE `/users/:user_id/friend` | User, Friend |
| shards/zones | GET, POST `/shards`; PUT/PATCH, DELETE `/shards/:id` (zone.ex:261, 303, 348, 405); no router auth, checked in the action | Zone |
| avatars, maps, props | GET `/avatars`, `/avatars/:id`, `/maps`, `/maps/:id`; `/dashboard/{avatars,maps,props}` index/show/create/update/delete behind privilege plugs; no public prop index | Avatar, Map, Prop |
| storage | GET `/storage/tag/:tag`, GET `/storage/:id`, POST `/storage/:id/manifest`; GET, POST `/storage`, PUT, DELETE `/storage/:id`, POST `/storage/:id/bake` (authenticated_shared_file) | Storage |
| admin | GET `/admin`, POST `/admin/users/:id/confirm` (admin.ex:35, 52) | Admin |
| loop | POST `/loop/commit` (loop.ex:15) | Loop |
| chunks | forward `/chunks/*`, outside `/api/v1`, no pipeline, writeable | `AriaStorage.ChunkServerPlug` |
| other | GET `/`, `/health`, `/openapi`, `/docs`, `/lobby/servers` | |

czb main has no VRoid code at all (grep `vroid` in `lib`, `config`: nothing): flow (c) is the PR.

## 2. Flows

### a. Session for a fixed account

Tables: `users` (`id` uuid, `email`, `password_hash` bcrypt, `username` 3–16 `^[a-z0-9_]+$`, `display_name`, `locked_at`,
`email_confirmed_at`, …); `user_privilege_rulesets` (`is_admin`, `can_upload_avatars/maps/props/shared_files`). Seeded
test accounts `user@example.com`/`regularuser`, `admin@example.com`/`adminuser` (priv/repo/test_seeds.exs:19-25).

Token: `Pow.UUID.generate()`, handed out signed (salt `"Elixir.Uro.Plug.Authentication"`, key from `PHOENIX_KEY_BASE`;
[lib] `SFMyNTY.<payload>.<HMAC-SHA256>`); lifetime 168 h; any authenticated request with under 167 h left mints a new
one; stored in a DETS file local to one node (`priv/pow_cache.dets`); carried as `Authorization: Bearer <t>`, bare
`Authorization: <t>`, or cookie `session`. `renewal_token` is the same string as `access_token`.

States: `none → live(token, expires_at) → renewed on use → deleted | expired (7 d)`.

| Request | Success | Refusals |
|---|---|---|
| POST `/session` `{"user":{"username"｜"email"｜"username_or_email","password"[,"totp_code"｜"backup_code"]}}` | 200 `{"data":{"access_token","renewal_token","user":{…},"user_privilege_ruleset":{…}}}` | 401 `{"message":"Invalid credentials","code":"unauthorized"}`; 401 `Second factor required`; 401 `Invalid second factor`; no `user` key → 400 |
| POST `/login` | 200 `{"user","access_token","token_type":"Bearer","expires_in":<ms>}` | same |
| GET `/session` | Session shape, `expires_in` in ms | no header 401 JSON; bad token 403 plain text |
| POST `/session/renew` | `/session` data shape | 401 `{"error":{"status":401,"message":"Invalid token"}}` (odd shape) |
| DELETE `/session` | 200 `{"data":{}}` | as GET |

Quirks: cookie `max_age` set in ms (about 19 years); a locked user is not refused at password login.

### b. GitHub by device grant

**Uro is the RFC 8628 authorisation server for the headset; GitHub's device endpoint is never called.** GitHub enters
only when the approving person signs in to Uro in a browser by authorisation code.

1. Headset POST `/device/code` `{"client_id"}` → `{device_code, user_code "XXXX-XXXX", verification_uri,
   verification_uri_complete, expires_in 600, interval 5}`.
2. Headset polls POST `/device/token` `{"grant_type":"urn:ietf:params:oauth:grant-type:device_code","device_code"[,"client_id"]}`.
3. Phone signs in, GET `/device?user_code=`, POST `/device/approve` or `/device/deny`.
4. Next poll: 200 with a session as in (a).

`device_code`: 32 random bytes base64url, only its SHA-256 stored. `user_code`: 8 letters of `BCDFGHJKLMNPQRSTVWXZ`,
stored plain. `verification_uri` = `DEVICE_VERIFICATION_URI` or `ROOT_ORIGIN + "/device"`; **no `/device` page exists in
the frontend**. Tables: `device_authorizations` (`device_code_hash`, `user_code`, `client_id`, `interval_s`, `expires_at`),
`device_authorization_polls`, `_approvals` (`user_id`), `_denials`.

States: `pending → approved → redeemed (row deleted)`; `pending → denied → spent`; `pending → expired (600 s)`.

Poll refusals, HTTP 400 `{"error":"<code>"}`, in the order checked: `unsupported_grant_type`; `invalid_request`;
`invalid_grant` (hash unknown, redeemed or spent); `invalid_client`; `expired_token`; `slow_down` (and `interval_s`
grows by 5 permanently); `access_denied` (denied, or approved but locked); `authorization_pending`. POST `/device/code`
without `client_id`: 400 `{"message":"A client_id is required","code":"bad_request"}`. Approve/deny/show on an unknown,
expired or decided code: 404. Tests: `test/uro/device_grant_test.exs`.

GitHub authorisation code (what the approver uses): GET `/login/github` → `{"state","url","callback_url"}`; `url` is
`https://github.com/login/oauth/authorize?client_id&redirect_uri&response_type=code&scope=read:user,user:email&state`;
exchange POST `https://github.com/login/oauth/access_token` (form: `code`, `redirect_uri`, `client_id`,
`client_secret`, `grant_type=authorization_code`); then GET `https://api.github.com/user` and `/user/emails` with
`authorization: Bearer`; result 302 to `/login?provider=github&state=…&code=…` with the `session` cookie. The provider
token is not stored. **The server-side state check is vacuous** (authentication.ex:166-171 compares the query's state
with itself). Refusals are 302 to `/login?error=…`: `registration_closed`; `conflict` (e-mail owned by another
account); `invalid_code` (everything else, including an identity bound to another user).

### c. VRoid Hub by the native-app flow (PR only)

GET `/api/v1/login/native/vroid` → `{"state","url","callback_url"}`; `url` =
`https://hub.vroid.com/oauth/authorize?client_id&redirect_uri&response_type=code&scope=default&state`; callback
exchanges at POST `https://hub.vroid.com/oauth/token` with `X-Api-Version: 11` (needs the PR's Assent patch); account
from GET `https://hub.vroid.com/api/account` (`data.user_detail.user.{id,name,icon.sq170.url}`); e-mail is the
placeholder `<id>@vroid.vsekai.local`. Success: 200 HTML with a 5 s meta refresh to
`http://127.0.0.1:<GODOT_OAUTH2_REDIRECT_PORT>/?provider=vroid&state&code&access_token&expires_in` (port 8553 in
`.env.example`, 80 if unset). **The token handed over is VRoid Hub's, in a URL on loopback; the Uro session exists
only as the browser's cookie.** Refusals: other provider 404; missing `code`/`state` 400; e-mail conflict, bad code or
registration closed all give a 500 HTML page. No tests; an `IO.inspect` is left in.

### d. Several providers on one account

`user_identities` (`provider`, `uid`, `user_id`), unique `(uid, provider)`. [lib] order: known identity → that user's
session; signed in (cookie on the callback) → link to the current user; identity bound to another user → `invalid_code`;
neither and registration open → new user; e-mail equal to an existing account's → `conflict`, no merge. No route lists
or unlinks identities. A VRoid sign-in while signed out always makes a separate account.

### e. Zone registry (`/shards`)

Table `zones`: `id` serial, `user_id` nullable, `address`, `port`, `name`, `map`, `current_users`, `max_users` (32),
`cert_hash`, `last_put_at`, `status`, `public`.

| Request | Behaviour | Refusal |
|---|---|---|
| POST `/shards` `{"shard":{name, map, port[, address, max_users, cert_hash, status, public]}}` | anyone, no key; `address` defaults to the remote IP; 200 `{"data":{"id"}}` | 400 |
| PUT `/shards/:id` (heartbeat, about every 25 s) | sets `last_put_at`; 200 `{"data":{"id","desync_index_url"}}` | not allowed → 400; unknown → 404 |
| DELETE `/shards/:id` | 200 | same |
| GET `/shards` | only `public` and `last_put_at` within 30 s | |

May modify: the owner; or, for an ownerless zone, the same remote IP. Rows older than 3 months are deleted by a janitor.

## 3. `redirect_uri`

`Endpoint.public_url("login/#{provider}/callback")` and `…("login/native/#{provider}/callback")` =
`Application.fetch_env!(:uro, :url)` (env `URL` only) concatenated with the path, no slash inserted
(authentication.ex:225-227; endpoint.ex:6-8). The same string goes in the authorise URL and the exchange.

**The code sends exactly the two registered URLs if and only if `URL=https://anime-atelier.fly.dev/api/v1/`** (with the
trailing slash). Without the slash: `…/api/v1login/github/callback`. The dev default `http://localhost:4000` is broken
the same way. The VRoid one is sent only by the PR's code. After the callback the browser is sent to host-relative
`/login?…`, so the login page must be on the API's host. 127.0.0.1 is never a registered redirect.

## 4. Mapping onto `fdbserver/spatial_fabric/`

Exists: `run_state_machine` with mailbox and timer actions (state_machine.h:73-131); listener plain or TLS
(map_listener.h:73-112, 163-172); HTTP/1.1 request parser with body by `Content-Length` (http_request.h:100-202) and
response writer (:205-219); keep-alive loop handing every non-`/socket.io/` request out as a `file` action
(web_socket_carrier.h:95-134); outbound connection with TLS, `ConnectionLink` (map_listener.h:116-160); outbound GET
only (http_request.h:231-309; upstream_origin.h:123-161); rapidjson, base64, hex, OpenSSL SHA-256; `MapTransaction`
rows under the hub prefix (map_host.h:247-326); exactly-once answers `("msf","done",session,id)`; `int64 persona` on
the session (session.h:240-241); the `login` action, host-side, which only compares a token with `hub->admin_key` and
sets persona 1 (map_dispatch.h:666-684, 771-793; design CORE.md:293 "It isn't authentication"); workload
`spatial_fabric_listen` on port 8480.

Missing: a request router before `serve_map_file` (which refuses non-GET with 405, map_dispatch.h:319-322); a `respond`
that carries any status and headers (`Set-Cookie`, `Location`; today 200/404/405 only, map_connection.h:99-102);
`OPTIONS`; form and percent decoding, a query getter; reading `Authorization`/`Cookie`; an outbound POST with a form
body and request headers, and a chunked response decoder (`parse_http_response` refuses a response with no length,
http_request.h:293-296); public trust roots (not checked); a password hash (no bcrypt in OpenSSL); secure randomness
with a seeded twin; HMAC signing; `now` delivered in events; every row layout.

Proposed rows (tuple keys under the hub prefix): `("uro","account",account_id)`; `("uro","account_by_username",…)`,
`("uro","account_by_email",…)`; `("uro","privilege",account_id)`; `("uro","identity",provider,uid)` → `account_id`;
`("uro","identity_by_account",account_id,provider,uid)`; `("uro","session",sha256(token))` → `account_id`,
`expires_at`; `("uro","session_by_account",…)`; `("uro","oauth_state",state)`; `("uro","device",device_code_hash)`
(one row for the four tables); `("uro","device_by_user_code",user_code)`; `("uro","zone",zone_id)`;
`("uro","zone_counter")`.

Machines: `account_session`; `device_grant` (expiry and interval compared in the transaction, `now` in the event);
`provider_login` (`begin`, `callback`, `token_response`, `account_response`, `timeout`; linking decided in its final
transaction); `zone_registry`. The Socket.IO `login` action then takes an access token and sets `persona` from the
account row.

Zone as a map object: a map object has class (70 root, 71 celestial, 72 terrestrial, 73 physical), parent, type and
subtype, owner persona, name, a resource (`sName` ≤ 48, `sReference` ≤ 128), transform and bound
(guest/map_guest.c:858-877, 1498-1544). There is no zone field and design CORE.md:313 forbids adding one. So: a
terrestrial parcel (type 11) or a physical under it whose `Resource.sReference` names the zone (`zone:<name>` or the
WebTransport URL), `sName` its name, bound and transform its region, owner the registering account's persona;
`cert_hash`, `last_put_at`, user counts stay in `("uro","zone",zone_id)`; a host row `("uro","zone_object",zone_id)` →
`(class, index)` links them, written in the same transaction. Name-or-URL in `sReference` is an open decision.

## 5. The smallest functional step this makes possible, its success check and planted control

A session for one fixed test account served by the listener: POST, GET, DELETE `/api/v1/session` in Uro's shapes.
Checks (against `spatial_fabric_listen`, or in the simulator, two runs per seed with equal `Unseed`): (1) right
password → 200, `access_token == renewal_token`, username matches; (2) GET with the token → 200, `token_type`
`"Bearer"`, `0 < expires_in <= 604800000`; (3) wrong password → 401 with exactly
`{"message":"Invalid credentials","code":"unauthorized"}`; (4) DELETE → 200 `{"data":{}}`, then GET is not 200;
(5) GET `/api/v1/profilx` → 404. Planted controls: hub plant `session_any_password` (check 3 must report 200) and
`logout_keeps_session` (check 4 fails), in the manner of `hub->plant` (map_dispatch.h:233, 791).
