# Inventory: the map host

This page lists what exists in this repository for the map host: a replacement of a stock map service, served from the
cluster, with its model in Lean, its carriers, its overlay and its accounts. It is one page of [the
inventory](innovations.md), which says how an entry is laid out and what each state means.

State of this page: written on December 24, 2026. `main` at commit `ef3f6f4` serves six client actions. Most of the
map host is on two sibling branches that forked at commit `8bfa922`: `spatial-fabric-version-003` at `a5c81b1` (draft
pull request 21) and `spatial-fabric-accounts` at `8e5e8c6` (draft pull request 40). Each entry says where it is.
Nothing was run for this page.

## The host and its model

### The map host

- **What it is:** A map served from the cluster: files over HTTP and actions over Socket.IO. The map is rows, and each
  action is one transaction.
- **Where:** `fdbserver/spatial_fabric/map_dispatch.h`, `map_host.h`, `map_connection.h`, `session.h` and
  `http_request.h` in the same directory; `fdbserver/workloads/spatial_fabric_gate.cpp`; its own design in
  `fdbserver/spatial_fabric/design/CORE.md` and `PROTOCOL.md`.
- **State:** [built and gated][states]. Gates [`spatial_fabric`][gates], [`web_socket`][gates], [`web_transport_unreliable`][gates],
  [`reverse_proxy_overlay`][gates] and [`one_order`][gates]. Each simulator suite runs seeds 1 and 2 twice and requires one `Unseed`.
- **Evidence:** Its own plan marks steps 1, 2 and 7 done and 3 to 6 in progress; recruited roles, a probe, and a stock
  browser tried by hand aren't started. `main` serves the older nested object shape, which its protocol page says the
  stock browser can't read.
- **Used by:** [directory](directory.md), [identity](identity.md) and [overlays](overlays.md); the tasks [`map_merge`][plan],
  [`accounts`][plan] and [`directory`][plan].
- **Easy to forget because:** the directory is named [`spatial_fabric`][gates], and no page of the contract uses that name.
- **Related:** [the 58 stock actions](#the-58-stock-actions), [state machines](#state-machines-with-mailboxes).

### The map guest

- **What it is:** The map's logic as a freestanding `rv64imac` C program. Each action gets a fresh machine on the
  FlowRV interpreter, with limits on instructions, calls and memory.
- **Where:** `fdbserver/spatial_fabric/guest/map_guest.c`, `fdbserver/spatial_fabric/suites/guest_suite.h`.
- **State:** [built and gated][states]. Gate [`spatial_fabric`][gates], suite `guest`; planted controls: no write rule, a starved rules
  search, exhausted instructions or calls, and a truncated guest.
- **Evidence:** On the branches the guest gains host calls for reading numbers, double arithmetic, sine, cosine and
  arcsine.
- **Used by:** [logic](logic.md); the task [`map_merge`][plan].
- **Easy to forget because:** it is the largest guest in the tree that does real work, and it isn't under [`guests/`] (earlier version).
- **Related:** [the FlowRV interpreter](innovations_interpreter_and_logic.md#the-flowrv-interpreter).

### The 58 stock actions

- **What it is:** Every action of the stock map: 9 on the root, 20 celestial, 14 terrestrial and 11 physical, plus
  subscribe, unsubscribe, login and logout.
- **Where:** branches `spatial-fabric-version-003` (`a5c81b1`) and `spatial-fabric-accounts` (`8e5e8c6`):
  `fdbserver/spatial_fabric/lean/MapProcedures.lean`, `fdbserver/spatial_fabric/guest/map_guest.c`,
  `fdbserver/spatial_fabric/design/asyncapi.yaml`.
- **State:** [built and gated][states], on the branches only. Gate [`procedures`][gates], with eleven planted controls on the first
  branch and ten on the second.
- **Evidence:** "all 447 steps of the model's script replay byte for byte", as commit `dc8729a` records. `main` has
  six actions.
- **Used by:** the task [`map_merge`][plan].
- **Easy to forget because:** `main` shows a host with six actions; the other fifty-two are a merge away.
- **Related:** [gold steps](#gold-steps), [the stock procedures in Lean](#the-stock-procedures-modelled-in-lean).

### The rules of the map in Lean

- **What it is:** The logic language and the map's rules written once in Lean. Lean prints the rule rows the cluster
  loads, the gold answers, and a GDScript reading.
- **Where:** `fdbserver/spatial_fabric/lean/LogicLanguage.lean`, `MapRules.lean` and `Emit.lean` in the same
  directory; printed to `fdbserver/spatial_fabric/map_rules_gen.h` and
  `fdbserver/spatial_fabric/corpus/rules_gold.txt`.
- **State:** [built and gated][states]. Gate [`spatial_fabric_model`][gates] (the committed files are what Lean prints; planted control:
  a changed header) and [`spatial_fabric`][gates], suite `rules` (planted control: no type rule).
- **Evidence:** `main` names the surface type 17; the branches correct it to 20 in commit `be5ce48`.
- **Used by:** [logic](logic.md); the task [`map_merge`][plan].
- **Easy to forget because:** it is a second statement of the logic language, beside the one the four forms use.
- **Related:** [the relational engine](innovations_interpreter_and_logic.md#the-relational-engine).

### The GDScript reading of the rules

- **What it is:** The same rules in the logic language's GDScript form, run by the language's own compiler and kernel
  as a third, independent reading. The cluster doesn't run it; it is where a rule is debugged.
- **Where:** `fdbserver/spatial_fabric/gdscript/` (`map_rules.gd`, `world.gd`, `deep.gd`, three planted programs,
  `questions.txt`); `gates/scripts/spatial_fabric_logic.sh`.
- **State:** [built and gated][states]. Gate [`spatial_fabric_model`][gates]; planted controls: three planted programs.
- **Evidence:** 26 questions.
- **Used by:** [logic](logic.md#conversions).
- **Easy to forget because:** the mapping from rules to GDScript is here and not beside the four forms in
  `layers/vsekaiCommons/logic/`.
- **Related:** [one script in its forms](innovations_interpreter_and_logic.md#one-script-in-its-forms).

### The stock procedures modelled in Lean

- **What it is:** Every stock action as a function from the map, the persona and the request to a new map, an answer
  and events, with numbers held as exact doubles.
- **Where:** on both branches: `fdbserver/spatial_fabric/lean/MapNumbers.lean`, `MapObjects.lean`,
  `MapProcedures.lean`, `MapTrigonometry.lean` and `ProcedureEmit.lean`.
- **State:** [built and gated][states], on the branches only. Gate [`spatial_fabric_model`][gates]; the printer refuses to print unless
  its hand-worked steps hold and its planted defects are caught.
- **Evidence:** Sine, cosine and arcsine are opaque in the model: it knows 13 table rows and gives no outcome
  elsewhere.
- **Used by:** the task [`map_merge`][plan].
- **Easy to forget because:** Not applicable.
- **Related:** [gold steps](#gold-steps).

### Gold steps

- **What it is:** The model's printed script (persona, action, request, acknowledgement, pushed texts), replayed on
  the guest and compared byte for byte.
- **Where:** on both branches: `fdbserver/spatial_fabric/corpus/procedures_gold.txt`,
  `fdbserver/spatial_fabric/suites/procedures_suite.h`.
- **State:** [built and gated][states], on the branches only. Gate [`procedures`][gates]; planted controls include an altered gold file,
  dropped events, exchanged cells, exchanged sine and cosine, a lost write and a stale inverse.
- **Evidence:** 542 steps on the first branch and 472 on the second. The two gold files differ, so a merge must print
  the file again.
- **Used by:** the task [`map_merge`][plan].
- **Easy to forget because:** Not applicable.
- **Related:** [the stock procedures modelled in Lean](#the-stock-procedures-modelled-in-lean).

### The measurement against the stock database

- **What it is:** The script replayed once through the stock stored procedures on a scratch SQL database outside the
  tree.
- **Where:** on both branches: `fdbserver/spatial_fabric/design/stock/measured.md`.
- **State:** [experiment with a recorded result][states]. Of 447 steps: 371 equal, 64 different by a decided departure, 12 that
  reach no procedure. The model was wrong in 19 steps and was changed. The stock SQL doesn't install as shipped.
- **Evidence:** The harness was never committed. The 70 steps for typed arguments were never replayed on the server.
  No gate runs a database.
- **Used by:** the task [`map_merge`][plan].
- **Easy to forget because:** the measurement can't be repeated from the tree.
- **Related:** [the stock SQL transcribed to Lean](#the-stock-sql-transcribed-to-lean).

### The stock SQL transcribed to Lean

- **What it is:** The stock SQL routines as Lean syntax with the SQL dialect's semantics, run step by step beside the
  model. Each difference is laid to a named decision.
- **Where:** branch `spatial-fabric-version-003` (`a5c81b1`) only: `fdbserver/spatial_fabric/lean/StockSql.lean`,
  `StockCompare.lean`, `StockProofs.lean` and nine more `Stock*.lean` files; the reader
  `fdbserver/spatial_fabric/tools/sql_to_lean.py`.
- **State:** [built and gated][states], on that branch only. Gate [`spatial_fabric_model`][gates]; planted controls: six on the
  comparison, one for each finding, an unrecorded finding, and a changed stock procedure.
- **Evidence:** 15 named departures and two open findings. Agreement for every input is proved only for login, logout,
  the three information actions and unsubscribe; the rest is tested on scripts.
- **Used by:** the task [`map_merge`][plan].
- **Easy to forget because:** it replaces the unrepeatable measurement with one that a gate can run, and it is on one
  branch only.
- **Related:** [typed arguments](#typed-arguments).

### Typed arguments

- **What it is:** Rule 8 of the model: a request value keeps its JSON type. A string sent for a number, or the
  reverse, is refused, where the stock database converts.
- **Where:** branch `spatial-fabric-version-003` (`a5c81b1`) only: `fdbserver/spatial_fabric/design/stock/README.md`;
  the departure `typed_arguments` in `fdbserver/spatial_fabric/lean/StockCompare.lean`.
- **State:** [built and gated][states], on that branch only. Gate [`procedures`][gates]; planted control: a coerced string.
- **Evidence:** Four older steps changed with it, as `measured.md` lists.
- **Used by:** [bots and players](bots_and_players.md); the tasks [`map_merge`][plan] and [`wire_contract_gate`][plan].
- **Easy to forget because:** it is a decided departure from the stock behaviour, written as a numbered rule in a
  branch's notes.
- **Related:** [canonical printing of numbers](#canonical-printing-of-numbers).

### Canonical printing of numbers

- **What it is:** All JSON is read and written as a browser's own parse and print would give it, with the engine's
  shortest-digits routine and a correction for the cases where its digits aren't the fewest.
- **Where:** on both branches: `fdbserver/spatial_fabric/canonical_json.h`, `fdbserver/spatial_fabric/object_json.h`,
  `contrib/grisu2/`.
- **State:** [built and gated][states], on the branches only. Gate [`spatial_fabric`][gates]: the codec test, and a file-for-file
  comparison of the vendored routine with the pinned engine source.
- **Evidence:** The routine isn't the shortest "for about one double in 270", as commit `7ded934` records.
- **Used by:** the task [`map_merge`][plan].
- **Easy to forget because:** `main` has an older `object_json.h` that prints another style, so a second number
  printer would be easy to write.
- **Related:** [correctly rounded trigonometry](#correctly-rounded-trigonometry).

### Correctly rounded trigonometry

- **What it is:** Sine, cosine and arcsine summed in whole numbers and answered only when both bounds round to the
  same double, so the result is the same on every machine.
- **Where:** on both branches: `fdbserver/spatial_fabric/map_trigonometry.h`.
- **State:** [built and gated][states], on the branches only. Gates [`spatial_fabric`][gates] (codec test) and [`procedures`][gates] (planted
  control: sine and cosine exchanged).
- **Evidence:** Checked against the platform library at 4200 other arguments and never more than one double from it,
  as commit `dc8729a` records. No answer for angles past 4 or arcsine arguments past 1.
- **Used by:** [geometric IR](geometric_ir.md#determinism).
- **Easy to forget because:** any guest that needs a deterministic sine can use it, and it is filed under the map.
- **Related:** [deterministic floating
  point](innovations_interpreter_and_logic.md#deterministic-floating-point-in-the-interpreter).

### Signed fabric files

- **What it is:** A reader of the map's entry file as a signed object with a certificate chain, checked only against
  named roots, and a reader that builds the node tree with no WebAssembly.
- **Where:** `fdbserver/spatial_fabric/signed_fabric.h`, `fabric_document.h` and `byte_text.h` in the same directory;
  `fdbserver/spatial_fabric/corpus/`.
- **State:** [built and gated][states]. Gate [`spatial_fabric`][gates], codec test; planted control: a wrong root certificate.
- **Evidence:** The corpus certificates expire on April 17, 2027; the test judges at fixed times.
- **Used by:** [front door](front_door.md) and [directory](directory.md).
- **Easy to forget because:** Not applicable.
- **Related:** [the map host](#the-map-host).

## Carriers and order

### One session on two carriers

- **What it is:** One session machine for the Engine.IO and Socket.IO protocols, driven by either a WebSocket or
  WebTransport datagrams.
- **Where:** `fdbserver/spatial_fabric/session.h`, `engine_io.h`, `socket_io.h`, `socket_io_client.h`,
  `web_socket_carrier.h`, `web_socket_frame.h` and `map_client.h` in the same directory;
  `fdbserver/spatial_fabric/suites/carrier_suite.h`.
- **State:** [built and gated][states]. Gates [`web_socket`][gates] (planted controls: unmasked frames, a wrong accept value, a dropped
  second event) and [`web_transport_unreliable`][gates].
- **Evidence:** One script runs on both carriers and is judged by one set of expected texts. Long polling isn't
  served.
- **Used by:** [transport](transport.md) and [front door](front_door.md#websocket); the task [`map_merge`][plan].
- **Easy to forget because:** the authority has its own WebTransport edge with another framing, so the tree has two
  answers to "how does a client connect".
- **Related:** [the WebTransport edge](innovations_transport_and_hashing.md#the-webtransport-edge).

### WebTransport without retransmission

- **What it is:** Engine.IO packets cut into fragments with a six-byte header and sent as unreliable datagrams. Loss
  is met by replayed answers and requests asked again, not by retransmission at this level.
- **Where:** `fdbserver/spatial_fabric/datagram_carrier.h`, `fdbserver/spatial_fabric/datagram_fragment.h`.
- **State:** [built and gated][states]. Gate [`web_transport_unreliable`][gates], run at 0, 20 and 50 percent loss through real QUIC
  engines on the simulator's network; planted controls: a dead network, no fragments, no recovery, no replay, a wrong
  path.
- **Evidence:** No listener on a real port serves this carrier.
- **Used by:** [transport](transport.md).
- **Easy to forget because:** Not applicable.
- **Related:** [one session on two carriers](#one-session-on-two-carriers).

### The listener on a real port, with TLS

- **What it is:** A hub on a real socket, plain or TLS with the process's own certificate, run as a workload that
  loads a directory of files and serves.
- **Where:** `fdbserver/spatial_fabric/map_listener.h`, `fdbserver/workloads/spatial_fabric_listen.cpp`,
  `fdbserver/workloads/spatial_fabric_listen.toml`.
- **State:** [built and ungated][states]. No gate script names it.
- **Evidence:** The protocol page records a stock browser seen on the wire on December 22, 2026, while the design page
  still says a listening socket has never been opened.
- **Used by:** [front door](front_door.md); the tasks [`front_door`][plan] and [`directory`][plan].
- **Easy to forget because:** its own design page denies it exists.
- **Related:** [accounts](#accounts-and-the-device-grant).

### One order across hubs

- **What it is:** Any number of processes serve one map. Events are keyed by the commit's version stamp, hubs watch
  the head of the log, and an answer is held until earlier events are sent.
- **Where:** `fdbserver/spatial_fabric/map_dispatch.h`, `fdbserver/spatial_fabric/suites/order_suite.h`.
- **State:** [built and gated][states]. Gate [`one_order`][gates]; planted controls: no watch, and unordered answers.
- **Evidence:** The design page's closing note still says events use a counter; the code and the protocol page say
  version stamp.
- **Used by:** [bots and players](bots_and_players.md) and [tick](tick.md); the task [`roles_together`][plan].
- **Easy to forget because:** it is a worked answer to "several instances serve one thing in one order", which the
  authority's role needs too.
- **Related:** [several instances of the role](innovations_authority.md#several-instances-of-the-role).

### State machines with mailboxes

- **What it is:** A pattern for server code: a machine has named states and one event handler that touches no clock
  and no socket; an actor with a mailbox runs it; a timeout is an event.
- **Where:** `fdbserver/spatial_fabric/state_machine.h`; used by `session.h`, `map_dispatch.h`, `web_socket_carrier.h`
  and `socket_io_client.h` in the same directory.
- **State:** [built and gated][states], through the suites that use it.
- **Evidence:** The machine table is in `fdbserver/spatial_fabric/design/CORE.md`.
- **Used by:** [the plan](CORE.md#countermeasures-and-plan), as the stated manner of all server work; the tasks
  [`authority_on_role`][plan], [`accounts`][plan] and [`speech_actor`][plan].
- **Easy to forget because:** the general pattern for every recruited role is a header in the map host's directory.
- **Related:** [the relay level of the role](innovations_authority.md#the-relay-level-of-the-role).

### The wire as an AsyncAPI document

- **What it is:** The map host's wire as an AsyncAPI 3.1 document, held to the code by action name in both directions.
- **Where:** `fdbserver/spatial_fabric/design/asyncapi.yaml`, `gates/scripts/spatial_fabric_contract.sh`.
- **State:** [built and gated][states]. Gate [`spatial_fabric`][gates]; planted control: one action deleted from the document.
- **Evidence:** 6 client events on `main`, 58 on the branches. Nothing checks the document's schemas against the
  answers the code gives.
- **Used by:** [bots and players](bots_and_players.md#gates); the task [`wire_contract_gate`][plan], which asks the same for
  the entity packet.
- **Easy to forget because:** the plan lists the wire contract gate as ready to start, and its method is already
  written for the map.
- **Related:** [the wire codec](innovations_authority.md#the-wire-codec).

## The overlay and accounts

### The overlay over an upstream map

- **What it is:** A map laid over another map: it answers what it holds and passes the rest down, writes included.
  What it makes is numbered from 2^40, so no number is also the base's.
- **Where:** `fdbserver/spatial_fabric/upstream_origin.h`, `fdbserver/spatial_fabric/map_dispatch.h`,
  `fdbserver/spatial_fabric/suites/overlay_suite.h`.
- **State:** [built and gated][states]. Gate [`reverse_proxy_overlay`][gates]; planted controls: no upstream, upstream asked first, a
  dropped relay, everything forwarded, and an index base of one.
- **Evidence:** Both maps in the gate are this project's own; nothing is said about a stock one. It is off unless an
  upstream is set.
- **Used by:** [overlays](overlays.md#what-exists); the task [`directory`][plan].
- **Easy to forget because:** the gate's name says "reverse proxy", and the contract says "overlay".
- **Related:** [one definition of an overlay](#one-definition-of-an-overlay).

### One definition of an overlay

- **What it is:** A design that makes the world's strata and the map's overlay one thing: a named set of rows laid
  over one base.
- **Where:** [overlays](overlays.md). Branch `overlay-unified-map-host` (`6e55bff`) adds ten lines that point the map
  host's own design at that page; branch `strata-as-overlays` is merged.
- **State:** [model or proof only][states]. The page says it is proposed; the verb, the membership rows and locked overlays
  aren't built.
- **Evidence:** The page cites line numbers of the map host at commit `a5c81b1`, not at `main`.
- **Used by:** [world](world.md#overlays) and [moving](moving.md#overlays).
- **Easy to forget because:** Not applicable.
- **Related:** [the overlay over an upstream map](#the-overlay-over-an-upstream-map).

### Accounts and the device grant

- **What it is:** Sign-in on the map listener as state machines whose state is rows: password sessions, renewal, map
  login by session token, and the device authorization grant of RFC 8628 with an approval page. Only digests of tokens
  are stored. Another role can check a session by reading the rows in its own transaction or by asking with the
  token's digest.
- **Where:** branch `spatial-fabric-accounts` (`8e5e8c6`) only: `fdbserver/spatial_fabric/account_machine.h`,
  `account_role.h`, `account_rows.h`, `account_secret.h`, `account_service.h`, `http_route.h`,
  `fdbserver/spatial_fabric/design/accounts.md`, and the suites `fdbserver/spatial_fabric/suites/accounts_suite.h` and
  `fdbserver/spatial_fabric/suites/accounts_hubs_suite.h`.
- **State:** [built and gated][states], on that branch only. Gate `accounts`; planted controls: a session with any password, a
  logout that keeps the session, a login with any token, a held clock, no slow-down, a code redeemed twice, a cached
  session, a renewal that mints twice and an approval made twice.
- **Evidence:** Three hubs are tested together under faults. Both suites leave out one storage engine, because the
  branch's notes record a crash of a storage server in it. No sign-in through a real provider.
- **Used by:** [identity](identity.md); the tasks [`accounts`][plan], [`sign_in_real`][plan] and [`inventory_store`][plan].
- **Easy to forget because:** it isn't on `main`, and the session check that the authority needs is already written on
  the hub's side.
- **Related:** [relationship-based access control](innovations_authority.md#relationship-based-access-control).

[`guests/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests
[gates]: innovations_tooling.md#every-gate
[plan]: CORE.md#countermeasures-and-plan
[states]: innovations.md#how-to-read-an-entry
