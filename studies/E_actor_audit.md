# Study notes: server side (`study_guests`, `study_logic`, `study_uro`, `study_rest`, `actor_audit`)

Read-only study. Nothing was changed in any repository. Plan mode came on part-way, so these notes are in this
file and not under `scratchpad\study_server\` (that directory holds only what was fetched before: the
organisation's repository list `repos.tsv` and extracts of the audited sources under `E_src\`).

Refs read: `origin/main` = `df04bbe`; `spatial-fabric-version-003`. Line numbers for part E are of `origin/main`.

## E. Actor audit

### E0. Three findings that change the plan's picture

1. **`netphysd` is Flow-free by design, and a gate holds it so.** `netphysd_main.cpp:4-19` ("links ONLY libnetphys +
   libfdb_c + fz -- nothing from fdbserver internals, no flow, no Net2"); `gates/netphysd-seal.sh` allows only
   `libfdb_c.so libssl libcrypto libc libm ld-linux`. "Full actors" for this file contradicts that gate: the file
   cannot be converted in place; the responsibilities move out of it.
2. **A Flow port already exists beside it, in three pieces**, so the conversion is further on than the plan assumes:
   - `packaging/netphys-flow/NetphysdFlow.cpp` (273 lines) + `NetphysFlowEdge.h` (68): the WebTransport edge on
     Net2 as coroutine actors (`IUDPSocket`, `sendLoop`, `SpaceFeed` in pull mode, TraceEvents). "It hosts no
     island yet" (`NetphysdFlow.cpp:5-9`). Flake outputs `.#netphysd-flow`, `-asan`.
   - `packaging/netphys-flow/sim/NetphysFlow.cpp` (129) + `.toml`: the owner loop, lease and commit as a
     simulation workload, with tick N's commit left in flight while tick N+1 steps (`:6-10`). `.#netphysd-flow-sim`.
   - `fdbserver/islandauthority/IslandAuthority.cpp` (186): the recruited role, level 1, guest-free.
   - Also `fdbserver/workloads/NetphysServer.cpp`: the edge + `rebacApply` + STATE relay over Sim2 UDP sockets,
     no guest, gated (`NetphysServer.toml`). This is "relay a session's cubes" already running under the simulator.
3. **The player id is whatever the client writes.** Request bytes 9..12 (`netphysd_main.cpp:1942`) and the low 24
   bits of `classOwner` in a push (`:2052`) are taken as the player; `interest.setPlayer` binds the session to it
   (`:1981`, `:2067`). RESET (action 4) is committed with no authority check at all (`:1956-1971`). No sign-in
   exists on this wire for bots or for people.

### E1. Inventory: `netphysd_main.cpp` (2329 lines)

| Line | Construct | What it does | As a Flow actor |
| --- | --- | --- | --- |
| 61, 850-851, 513-516, 2326-2327 | **thread** (`pthread_create`, `fdb_run_network`, `pthread_join`) | libfdb_c network thread | Gone: `Database` from `openDBOnServer` on the one run loop (`IslandAuthority.cpp:152`) |
| 75-123 | **private coroutine type** `CTask<T>` | hand-rolled awaitable over `FDBFuture*` | `Future<T>`; seam A is `netphys::gate::FlowTxnAdapter` (`fdbserver/workloads/NetphysFlowTxn.h`) |
| 126-148 | **cross-thread hand-off** `FutureAwaiter::onReady` pushes into `g_loop->ready` from the fdb thread, then `signalCompletion` | resumes coroutines on the loop thread | Gone with the thread. Note `LoopState::ready` is a plain `std::deque` pushed from the network thread and popped on the loop thread with no lock (`NetphysDrive.h:95,171-174`): a data race today |
| `NetphysDrive.h:91-156` | **private event loop** (`eventfd`, two `epoll` sets; `WSAPoll` on Windows `:29-87`) | the program's loop | Net2 / Sim2 run loop |
| `NetphysDrive.h:161-181`; 36 call sites in `netphysd_main.cpp` (e.g. 1030, 1035, 1058, 1090, 1153, 1179, 1219, 1228, 1276, 1288, 1303, 1311, 1353, 1375, 1486, 1525, 1554, 1576, 1608, 1648, 1728, 1845, 1854, 1967, 1977, 2058, 2132, 2249) | **blocking drive** `runToCompletion`: nested `epoll_wait(…, 5000)` until one task ends; UDP is not served meanwhile | every read and commit stalls the whole node up to 5 s; this is why islands tick one after another | `co_await` at each site. The tick commit becomes a kept `Future` overlapped with the next step (`sim/NetphysFlow.cpp`) |
| 178-182 | **monotonic clock** `clock_gettime(CLOCK_MONOTONIC)` in `PosixUdpDriver::now_us` | tick pacing, QUIC timers, gauges, ghost death-watch | `now()` (`NetphysFlowEdge.h:21-23`) |
| 195, 219-231; `NetphysHost.h:119-121,180-189` | **non-deterministic random** `getrandom` / `BCryptGenRandom` | guest `getrandom()` and TLS entropy | `deterministicRandom()` behind `IIoDriver::random_fill` (the hook exists: `IIoDriver.h:57-63`); 858 `fz_entropy_force_host(0)` becomes the simulator's seeded pool |
| 197-217, 235-249, 1908 | **raw sockets** `recvfrom`/`sendto`/`bind`, polled 256 per turn | UDP edge | `IUDPSocket` receive actor + `sendLoop` (`NetphysFlowEdge.h:33-60`) |
| 500-511, 830-837 | **signals** `volatile sig_atomic_t g_stop/g_reload`, `signal(SIGINT/TERM/HUP/BREAK/PIPE)` | stop; SIGHUP re-mints the leaf | halt request on the role interface (`haltIslandAuthority`); rotation is a timer event in a machine |
| 518-521 and 704-829, 863, 872, 910, 1420 | **`getenv`** (about 40 `NETPHYSD_*`/`NETPHYS_*` names) | all configuration | knobs for constants; rows for what is data (zones, scene, guest hash); nothing per-process |
| 532-543, 545-569, 576-583, 822 (`NetphysMetricsPost.h:93`) | **blocking file I/O** `ifstream`/`ofstream` | CA seed file; five PEM files and the hash written to the cert dir; CA bundle | `IAsyncFile`, or better: the leaf handed to clients through the directory, not a shared directory (see E5) |
| 856, 1734, 1792 | **wall clock** `time(nullptr)` | certificate validity window, `fz_set_fixed_time`, run deadline, rotation due | `now()`; in simulation the certificate window is on the simulated clock |
| 1006-1010 | **wall clock** `clock_gettime(CLOCK_REALTIME)` as `nowMs` | lease expiry and renew cadence (ms) | `g_network->now()*1000` as the role does (`IslandAuthority.cpp:76-78`). **Open point:** expiry is compared between processes, so a role and a `netphysd` contending for ONE zone must share a time base; upstream `Net2::now()` is not in this overlay tree and was not read. Until checked, never let the two kinds contend for the same zone |
| 1207-1211 | **wall clock** `unixNano` | gauge window timestamps (OTLP) | `now()`; fine to be wall time on Net2 |
| 1734-1773 | **the loop itself**: `while(!g_stop)`, computes `timeoutMs`, `waitLoop` (`epoll_wait`) | sleeps to the next tick, QUIC timer, lease pass | one actor per island with `co_await delay(period)`; QUIC wake as a `delayUntil` in the edge actor |
| 1738-1745 | **operating-system-time cadence** for `leaseRenewPass`/`leaseClaimPass`/`mergeSplitPass` | lease upkeep | a lease machine per zone with timer events |
| 1773-1785; `NetphysMetricsPost.h:125-133,162` | **detached `std::thread`** doing blocking `getaddrinfo`, with `std::atomic<bool> done` as the coordination | DNS for the gauges POST | `INetworkConnections::net()->resolveTCPEndpoint` then `connect`; the hand-driven state machine (`poll`, `:137-152`, raw `connect/recv/send` at `:206,279,291,339`, `host::writable` = `poll()`) becomes one coroutine. Same need as Uro's outbound provider call (part C) |
| 938-955, 1819-1898 | **blocking TCP in the loop**: `accept`, then `setBlockingWithTimeout(conn,100)`, blocking `recv`, `send` loop, `shutdown`, up to 8 blocking drain `recv`s; up to 8 connections per turn | the discovery listener: `GET /cert-hash`, `GET /owner?zone=N` | up to 0.8 s of stall per turn against a 15.6 ms tick. Becomes routes on the map listener (`fdbserver/spatial_fabric/map_listener.h`, already an HTTP/1.1 actor); the request "parser" here is `find("/owner")`/`find("zone=")` |
| 1905-1920 | bounded poll loop | drains UDP | receive actor |
| 2091-2303 | **serial island loop** | step (4-13 ms CPU, `core.stepWorldTick`, synchronous, `NetphysCore.h:512`), then `commitStagedTick` blocks (12-14 ms) | one actor per island; the step is a long synchronous slice on the run loop: either accepted as one slice per island or cut at guest instruction budgets with `yield()` (the plan's "long traces are cut into steps that yield") |
| `NetphysHost.h:58` | `timeBeginPeriod(1)` | Windows timer resolution for the private loop | not needed on Net2 |
| 989, 990, 1002, 1246, 609, 628, 998 | `std::map` keyed by zone / gid / representative | islands, ghosts, parked worlds, holds | ordered; seed-safe |
| `NetphysFeed.h:205,207`; `NetphysFeed.cpp:62,98,113,179,226,251,268`; `netphysd_main.cpp:1454` | `std::map<uint64_t, SpaceSession>` keyed by `(ip<<16)|port` | sessions; publish and flush iterate in address order; `prepare` round-robins by key | ordered. In the simulator addresses come from the seed, so one seed gives one order. It is still identity-by-address: a session should be keyed by the signed-in session id once one exists |
| `NetphysIncoming.h:29-30` | `std::map` keyed by **`SpaceSession const*`** | finds the newest push per (session, zone, gid) | **the one container whose order is a heap address.** Output is by arrival index (`:56-63`), so results do not depend on it today, but the scan should flag it; key by the session key instead |
| 1985 | `static const char* ON[]`, `fprintf(stderr…)` throughout (about 60) | logging | `TraceEvent` (no `SevError` for expected refusals) |
| 963-967 and every site | raw `FDBTransaction*` create/destroy per call, no retry loop | one attempt, CONFLICT on failure | `Transaction` + the templates' own handling; unchanged semantics |
| 742-743, `NetphysNodeId.h:30-33` | **FNV-1a 64** of `NETPHYSD_MACHINE_ID` | node id = lease owner id | the role already derives its owner from its `UID` (`IslandAuthorityInterface.h` `leaseOwnerId`); delete the hash with the program, or BLAKE3-truncate. Changes the owner id written in lease rows: no stored-key change (owner is a value), but a running node's id changes, so do it at a restart |
| 441-490 | SHA-256 of the leaf (`Sha256.h`) | `serverCertificateHashes` | stays: fixed by the WebTransport specification |

No `std::mutex`, no condition variable, no thread pool, no `sleep`, no `unordered_*` in the file or its includes.

### E2. Inventory: `NetphysInterest.h`, `NetphysWire.h`

| File | Finding |
| --- | --- |
| `NetphysInterest.h` (84 lines) | Pure. `std::map`/`std::set` only (`:28,64,77,79`), no clock, no I/O. Nothing to convert. What it lacks as actor state: the table is memory only (`:79`), keyed by the feed's address key, and the player comes from `setPlayer` with a client-sent id (`:35`). A restarted authority forgets who is in whose halo; that is recoverable (it re-sends), so it need not be rows, but membership for voice must be rows per the plan |
| `NetphysWire.h` (113) / `.cpp` (265) | Pure byte codecs, no state. Nothing to convert, as the plan says. Classes today: `CLASS_PROP = 4`, `CLASS_COMMAND = 128`, command type 1 heartbeat (`:34-38`); request ops GRAB 0, TAKE 1, STATE 2, RELEASE 3 (`:31`), RESET 4 and reply REDIRECT 5 are defined in `netphysd_main.cpp:352,1956`, not in the header. Header comment still says "SKELETON + STUBS" (`:19`) |

### E3. Inventory: `tools/netphys_loadclient.cpp` (1795 lines)

| Line | Construct | What it does | As a Flow actor |
| --- | --- | --- | --- |
| 73-77 | `clock_gettime(CLOCK_MONOTONIC)` | all pacing | `now()` |
| 81-99, 128, 700 | raw `socket/bind/sendto/recvfrom`, one socket per bot, **127.0.0.1 only** (`LOOPBACK_ADDRESS` at 89, 711, 732) | each bot is its own peer | `IUDPSocket` per bot; address from options |
| 140, 1533 | `time(nullptr)` → `fz_set_fixed_time` | certificate validity | `now()` |
| 141 | `fz_entropy_force_host(0)` | OS entropy for TLS | seeded pool in simulation |
| 947-968 | **private event loop** `ppoll` over all bots with a computed deadline | the run loop | one actor per bot: `co_await` on receive or `delayUntil(next send)` |
| 1323, 1364 | `ppoll`, **`nanosleep`** | stub server loop | simulation needs no stub: the real edge runs in Sim2 |
| 67-71, 1303, 1761, 1783-1784 | signals | stop | workload end |
| 287-307 | `ifstream` | reads the roster | options of the workload (`.toml`) |
| 1535 | `getrandom` | CA seed for the self-test | `deterministicRandom()` |
| 1563-1580, 1635-1639, 1712-1723 | `pipe`, **`fork`**, `exec`, `kill`, `waitpid` | self-test runs the stub server as a child | gone: a workload beside the server workload |
| 1672 | `getenv("TMPDIR")` | scratch | gone |
| 457, 1157, 1306 | `std::map` by player / gid / address key | ordered | fine |
| 388-400 | timeouts as wall durations (400 ms request, 12 s connect…) | retry | timer events |

No threads, mutexes, atomics or `unordered_*`. It links `libnetphys` only (`fdbserver/netphys/CMakeLists.txt:94-96`; flake
`linksFdbC = false`): **it has no database access**.

### E4. How `netphysd` starts today, how the role is recruited, what the role lacks

| | `netphysd` | `IslandAuthority` role |
| --- | --- | --- |
| Started by | a person or script: `fdbserver/netphys/run_local.sh:39-45` (start an `fdbserver`, run `seed` to write guest ELF and scene rows, mint or read a CA seed, `exec netphysd` with `NETPHYSD_*`); `gates/vis-gate.sh` the same | the cluster controller: `monitorIslandAuthority` (`ClusterController.cpp:3360-3378`, added at `:3742`) → `startIslandAuthority` (`:3292-3351`) sends `InitializeIslandAuthorityRequest` to a worker chosen for `recruitment::IslandAuthority`; the worker's `serveIslandAuthorityRecruitment` (`worker.cpp:2335-2360`) runs `islandAuthority(recruited, dbInfo)` |
| Restarted by | nothing in the tree (a supervisor outside) | `waitFailureClient` with `ISLANDAUTHORITY_FAILURE_TIME` 1.0 s (`ClusterController.cpp:3367-3378`), then re-recruit |
| Enabled by | being run | knob `ISLAND_AUTHORITY_ENABLED`, default **false**, "deliberately not buggified" (`Knobs.h:844-846`, `ServerKnobs.cpp:970`) |
| Zones | list from `NETPHYSD_ZONES`, many per process | **one, the constant 0** (`IslandAuthority.cpp:57`); a singleton role, so one island per cluster |
| Owner id | `NETPHYSD_NODE_ID` or FNV of machine id | `UID.first ^ second` (`IslandAuthorityInterface.h` `leaseOwnerId`) |
| Lease | claim, renew pass, fenced commit, park/resume, transfer, release | claim loop and fenced commit each 1/64 s (`:96-136`), release on halt (`:142-147,168-170`) |
| Tick content | guest step, transforms, digest, op log | **empty** staged writes (`:120-122`) |
| Gate | `netphys-tools`, `vis-gate`, `netphysd-seal` | `IslandAuthorityGate.toml` + `-control.toml` (interface present, lease owner is the role, durable tick advances; control: knob off) |

What the recruited role lacks, in the order it would need them: the UDP edge and sessions (exists on Net2 in
`NetphysFlowEdge.h`, not in the role); the TLS leaf, its hash and the publication of both; request handling
(`rebacApply`) and replies; the STATE feed and heartbeat packets; interest; the guest (`beginResidentWorld`,
`stepWorldTick`: "has never run under the Sim2 simulator", `IslandAuthority.cpp:30-33`); transforms and digest in
the staged writes; scene rows at reset; hold lapse; silent islands; more than one zone (the singleton shape must
become one actor per zone inside the role, or N recruits); the node endpoint row and redirect; gauges; the
mailbox shape of `state_machine.h` (today it is a plain loop coroutine); a kill-and-re-recruit gate (the present
gate only checks presence); buggified runs with the knob on. State that is memory-only in both and would be lost
on re-recruitment: holds (`Island::held`, rebuilt only by a ghost's replay), pending ops, the interest table, the
session-to-player binding.

### E5. Order of moves, one responsibility at a time, same wire, system works after each

Routing between the two already exists on the wire and makes each move safe: a request for a zone a node does
not hold is answered `OUT_REDIRECT` (`netphysd_main.cpp:1478-1500`), and `GET /owner?zone=N` names the owner's
endpoint (`:1826-1869`). So the role and the program can run side by side on **different zones**, and a move is
proven on a zone the role holds while the program keeps the rest. They must not contend for one zone until the
clock question in E1 is answered.

| Move | What goes to the role | Reuses | Success check (simulator, one seed two runs equal `Unseed`) | Planted control |
| --- | --- | --- | --- | --- |
| 0 (done) | lease and empty fenced tick for one zone | `IslandAuthority.cpp` | `IslandAuthorityGate.toml` | knob off |
| 1 | **the edge and relay of held cubes, guest-free**: sessions come up on the role; GRAB/STATE/RELEASE go through `rebacApply`; each committed push is relayed to the other sessions; heartbeat packets go out | `NetphysFlowEdge.h`, `NetphysServer.cpp` (already does exactly this under Sim2), `FlowTxnAdapter` | two simulated clients: B receives A's held cube at A's pushed pose within N ticks; a non-holder's push is DENIED | relay off: B receives nothing; and kill the role's process: sessions resume after re-recruit (control: recruitment off) |
| 2 | **interest**: `InterestTable` in front of the relay | `NetphysInterest.h` unchanged, `NetphysVisGate.h` as the judge | the roster verdict of `vis-gate` equals the oracle, in the simulator | `NETPHYSD_INTEREST=0` equivalent: a far viewer is fed |
| 3 | **the tick with the guest**: `beginResidentWorld`, `stepWorldTick`, transforms and digest staged, commit in flight during the next step | `NetphysCore.h`, `sim/NetphysFlow.cpp`; `IIoDriver` with seeded `random_fill` and `now()` | per-tick digest sequence equals the program's for the same ops (the program is the oracle); two same-seed runs equal | one changed op in the log changes the digest |
| 4 | **several zones, scene rows, hold lapse, silent islands** | `NetphysScene.h`, `NetphysHold.h`, `NetphysSilent.h` (pure) | existing proofs' cases replayed in the simulator | a silent island that never renews loses its lease |
| 5 | **discovery and certificates**: `/cert-hash`, `/owner` served by the map listener; leaf rotation as a timer machine; node endpoint row | `map_listener.h`; `mintLeaves` logic | a client that reads the hash over HTTP/1.1 connects; after a rotation the old hash is refused for new sessions and live ones stay | rotation timer stopped: the gate sees a leaf older than 14 days |
| 6 | gauges POST as a coroutine (also the outbound HTTPS client part C needs) | `NetphysMetricsPost.h` body builder | a scripted collector receives one record per period | no grant row: nothing is sent |
| 7 | ghosts, merge and split (off on the live server) | `NetphysLease.h`, `NetphysMerge.h` | existing differentials | as they have |
| last | `netphysd_main.cpp` shrinks to a start-up of the same actors on Net2 for a desk without a cluster controller role, or is retired; `netphysd-seal` is rewritten or removed in the same commit | | | |

The first headset session needs none of this (the plan says so). Move 1 is the one that matters first for
presence, because a head and two hands as three held cubes need only relay, not the guest.

### E6. The bot's shortcuts against what a player's client can do

| Shortcut | Where | A player's client | Verdict |
| --- | --- | --- | --- |
| `--cert-dir`: reads `client-cert.pem`, `client-key.pem`, `root.pem` that the server wrote to a directory on the same machine (`netphysd_main.cpp:576-580`; loadclient `:729`) and uses mutual TLS | filesystem | a browser or the Godot client has no client certificate: it needs `NETPHYSD_MTLS=0` and the `/cert-hash` pin | **the real shortcut.** A bot authenticates by sharing the server's disk. Goes away when both use the pin and a session token |
| loopback only (`:89,711,732`) | hard-coded | any address | limits the bot, not a privilege |
| `--player-base`, roster player ids | self-assigned ids | also self-assigned (the wire carries the id) | same weakness for both; fixed by sign-in, after which neither sends an id |
| `--roster FILE` (positions), `--travel-speed`, `--misplace` | a script of where to stand; the bot gets there with GRAB and STATE pushes on the public wire and judges with `NetphysVisGate.h` on what it is fed | a person walks there | not a wire shortcut: it is scripted input. `--misplace` is a planted control. Stays, as workload options |
| `--first-gid`, `--entities` | the bot knows gids by arithmetic | learns gids from the feed | out-of-band knowledge; a rebuilt bot should pick from its feed |
| `--reset` | sends action 4 | any client can | not bot-only, but unauthenticated and unchecked on the server |
| direct database access | **none** (links no `libfdb_c`) | none | the tool that writes rows is `tools/seed.cpp`, an operator's tool, not the bot |
| codec | the server's `NetphysWire.h` | its own implementation | the plan's "one codec for both" is not yet true |

### The smallest functional step this makes possible, its success check and planted control

`actor_scan`, then move 1. (a) Extend the thread scan of `gates/spatial_fabric.sh:7-13` (branch
`spatial-fabric-version-003`; names `std::thread|std::jthread|std::async|pthread_|IThreadPool|std::mutex|fdb_run_network`)
to `fdbserver/islandauthority/`, `packaging/netphys-flow/` and every new authority file, adding
`epoll_|eventfd|ppoll|WSAPoll|nanosleep|clock_gettime|time\(nullptr\)|getrandom|std::atomic|getenv|fork\(`; list
`netphysd_main.cpp`, `NetphysDrive.h`, `NetphysHost.h`, `NetphysMetricsPost.h` and `netphys_loadclient.cpp` as known
exceptions with the counts above so the list can only shrink. Success: the scan passes on the role and the Flow
port and reports the exception counts. Control: a planted `std::thread` in a copy of `IslandAuthority.cpp` is caught.
(b) Move 1 as in the table: the role relays one session's held cube to another in the simulator; control: relay
off, nothing arrives.

## D5 (found while reading for E). Where `/cert-hash` is implemented

`netphysd_main.cpp` only: listener opened `:938-955` (TCP, port `NETPHYSD_HASH_PORT`, default UDP port + 1, all
addresses); answered `:1819-1898` with `{"serverCertificateHashes":[{"algorithm":"sha-256","value":…}],"hash":…}`,
`Access-Control-Allow-Origin: *`; hash computed `:459-490` (SHA-256 of the DER leaf, base64url); leaf minted by
`mintLeaves` `:573-585` from `fz_ca` (root derived from a 32-byte seed file, `:880-883`), validity
`NETPHYSD_CERT_SECONDS` default 1123200 s = 13 days (`:863`); rotation on SIGHUP or every
`NETPHYSD_RELOAD_SECONDS` (default 0 = never) at `:1792-1809`, new peers get the new leaf, live sessions keep
theirs, one hash served at a time (no overlap of old and new). Missing for "rotated inside 14 days, checked by a
gate": a default rotation period, both hashes served across a rotation, and a gate that reads the leaf's age.
The Flow port has the listener on Net2 (`NetphysdFlow.cpp`), not yet the answers ("the discovery answers join
as the server's logic lands", `:7-9`).

## A, B, C, D

Pending: four read-only sub-studies were running when plan mode came on; their findings are added below as
they return.
