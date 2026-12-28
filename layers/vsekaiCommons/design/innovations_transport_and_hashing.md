# Inventory: transport, content addressing and hashing

This page lists what exists in this repository for carrying bytes and naming them: the vendored QUIC stack and the
WebTransport edge, session certificates, the chunker and index of the content format, and the hash rule. It is one
page of [the inventory](innovations.md), which says how an entry is laid out and what each state means.

State of this page: written on December 24, 2026 from the tree at commit `ef3f6f4` and the branches named in each
entry. Nothing was run for it.

## Transport

### The WebTransport edge

- **What it is:** HTTP/3 WebTransport as a library with no socket and no clock: the host passes datagrams and the time
  in, and takes datagrams out. The same engine runs under the simulator, in the live program and in the map host.
- **Where:** [`contrib/fz/src/transport/fz_quic.h`] (earlier version), [`contrib/fz/src/transport/fz_quic.cpp`] (earlier version),
  [`contrib/fz/cmake/fz_picoquic.cmake`] (earlier version); its use in [`stepEdge`] (earlier version) of [`fdbserver/netphys/NetphysCore.h`] (earlier version).
- **State:** [built and gated][states]. Gates [`web_transport_unreliable`][gates] (real QUIC engines on the simulator's network),
  [`netphysd-flow`][gates], [`feed-gate`][gates] and [`vis-gate`][gates].
- **Evidence:** Paths other than `/zone` were added in commit `682b5b8`.
- **Used by:** [transport](transport.md); every task with a client in it.
- **Easy to forget because:** it is under [`contrib/`] (earlier version), which both style gates skip, and the engine's own HTTP/3 module
  is a separate implementation in another repository.
- **Related:** [one session on two carriers](innovations_map_host.md#one-session-on-two-carriers).

### The vendored protocol libraries

- **What it is:** The third-party sources the edge is built from: a QUIC and HTTP/3 library ([picoquic][picoquic], MIT), its
  TLS library ([picotls][picotls], MIT) and a second TLS library ([Mbed TLS][Mbed TLS], Apache-2.0), each with its
  licence and a citation file.
- **Where:** [`contrib/fz/thirdparty/picoquic/`], [`contrib/fz/thirdparty/picotls/`], [`contrib/fz/thirdparty/mbedtls/`].
- **State:** [built and gated][states], through the edge.
- **Evidence:** Each tree is in the repository twice, one copy nested in the other; the build uses the outer copy
  only. The vendored load-balancing code is an old draft and unused.
- **Used by:** [transport](transport.md); `sources.json` of these pages.
- **Easy to forget because:** Not applicable.
- **Related:** [the WebTransport edge](#the-webtransport-edge).

### Session certificates

- **What it is:** A small certificate authority that mints a short-lived root, a server leaf and a client leaf for a
  session, with validity capped at 13 days, and a fixed clock for the simulator.
- **Where:** [`contrib/fz/src/ca/`], [`fdbserver/netphys/NetphysLeaves.h`], [`fdbserver/netphys/NetphysFeed.h`] (earlier version).
- **State:** [built and ungated][states]. No gate of its own; [`netphysd-flow`][gates] keeps the path tested where the authority seeds
  itself from the system.
- **Evidence:** The root has the same short life as its leaf and rotation is off by default, as [the
  plan](CORE.md#current-condition) records.
- **Used by:** [front door](front_door.md); the task [`front_door`][plan].
- **Easy to forget because:** the 14-day certificate hash that the front door asks for already has its mint here.
- **Related:** [the listener on a real port](innovations_map_host.md#the-listener-on-a-real-port-with-tls).

### The second TLS library

- **What it is:** A TLS library built without its own TLS module, kept only for the authority's metrics client, while
  QUIC uses the database's TLS library.
- **Where:** [`contrib/fz/cmake/fz_mbedtls.cmake`] (earlier version), [`contrib/fz/src/mbedtls_config/`],
  [`fdbserver/netphys/NetphysMetricsPost.h`] (earlier version).
- **State:** [built and ungated][states]. The metrics post itself is gated by [`server_gauges_proof`].
- **Evidence:** Its build file says it stays until the metrics client moves too.
- **Used by:** nothing in the contract.
- **Easy to forget because:** Not applicable.
- **Related:** [metrics posted under a grant](innovations_authority.md#metrics-posted-under-a-grant).

### The study of QUIC load balancing

- **What it is:** The connection-identifier encodings of the QUIC load-balancing draft, checked against the draft's
  own vectors, with a survey of what implementations do.
- **Where:** branch `handover/desk-notes`, commit `5e57fb3`: `studies/quic_load_balancing.md`,
  `models/quic_lb_vectors.py`.
- **State:** [parked][states]. The branch isn't for merging.
- **Evidence:** Every vector passes except one, which the study reads as a misprint in the draft. Sessions here are
  keyed by source address, one context for each peer.
- **Used by:** the task [`front_door`][plan]; the known defect about source addresses in [the
  plan](CORE.md#current-condition).
- **Easy to forget because:** it exists only on an orphan branch.
- **Related:** [session certificates](#session-certificates).

### The WebSocket bridge of the reference game

- **What it is:** A process that lets a browser reach the reference game's UDP server through a WebSocket.
- **Where:** [`layers/vsekaiCommons/game/web/ws_bridge.cpp`] (earlier version).
- **State:** [built and ungated][states].
- **Evidence:** The contract decided against it as the client's base; [the plan](CORE.md#follow-up) carries "no
  client-facing QUIC port" for the reference game as open.
- **Used by:** nothing.
- **Easy to forget because:** Not applicable.
- **Related:** [the reference game](innovations_physics_and_scale.md#the-reference-game-on-the-database).

## Content addressing

### The chunker and index

- **What it is:** The pure parts of the content artifact format: a rolling-hash chunker with chunk sizes of 16, 64 and
  256 KiB, chunk identifiers by SHA-512/256, and the index file.
- **Where:** [`contrib/fz/src/casync/casync_index.h`], [`contrib/fz/src/casync/buzhash_table.inc`],
  [`fdbserver/netphys/tools/casync_programs_differential.cpp`], [`fdbserver/netphys/tools/store-programs-v1.txt`].
- **State:** [built and gated][states]. Gate [`netphys-tools`][gates], step [`casync_programs_differential`], against a corpus generated by
  the Lean specification; planted controls: a hash that rolls from a zeroed window, a missing index flag, and a
  minimum that is too small.
- **Evidence:** The corpus names the commit it came from.
- **Used by:** [content format](content_format.md); the tasks [`character_publish`][plan] and [`inventory_store`][plan].
- **Easy to forget because:** the header is checked while the store around it is switched off, so "the content format
  isn't built" is half true.
- **Related:** [the chunk store](#the-chunk-store), [guests stored by content
  address](innovations_interpreter_and_logic.md#guests-stored-by-content-address).

### The chunk store

- **What it is:** Compressed chunks keyed by content digest in the database, with a protocol for asking for chunks.
- **Where:** [`contrib/fz/src/casync/casync.cpp`], [`casync.h`], [`casync_fdb.h`] and [`casync_test.cpp`] in the same
  directory; [`contrib/fz/src/transport/frame_transport.h`].
- **State:** [parked][states]. The build option is off by default on this base, and the test has no build target.
- **Evidence:** The build file gives the reason: the compression library's handling changed with the base.
- **Used by:** [content format](content_format.md); the task [`character_publish`][plan].
- **Easy to forget because:** it is complete source that no build compiles.
- **Related:** [the chunker and index](#the-chunker-and-index).

## Hashing

### BLAKE3 in the tree

- **What it is:** The [BLAKE3][BLAKE3] hash as one portable C++ header, with the digest as 32 bytes, as hex, and as the 64-bit
  number of its first 8 bytes, and a switch for a freestanding guest.
- **Where:** `contrib/blake3/blake3.h`, `contrib/blake3/README.md`.
- **State:** [built and gated][states]. Gate [`no_fnv`][gates]: 35 known answers of the reference; planted control: one changed bit in an
  expected digest is reported.
- **Evidence:** Only its own test and the gate use it so far. A C port and a Lean model aren't in the tree, as
  [hashing](hashing.md#where-blake3-lives) records.
- **Used by:** [hashing](hashing.md); the task [`no_fnv`][plan].
- **Easy to forget because:** Not applicable.
- **Related:** [the scan for FNV](#the-scan-for-fnv).

### The scan for FNV

- **What it is:** A scan that fails on an FNV name or constant outside an allowlist that may only shrink.
- **Where:** `gates/no_fnv.sh`, `gates/scripts/check_no_fnv.py`, `gates/no_fnv_allowlist.tsv`.
- **State:** [built and gated][states]. Gate [`no_fnv`][gates]; planted controls: nine planted uses are caught and six look-alikes pass.
- **Evidence:** 87 lines in 26 files remain, as [hashing](hashing.md#the-fnv-that-is-left) records. Branch
  `no-fnv-and-four-forms` (commit `8f1abb2`, draft pull request 41) replaces two sites and isn't merged.
- **Used by:** [hashing](hashing.md); the task [`no_fnv`][plan].
- **Easy to forget because:** Not applicable.
- **Related:** [BLAKE3 in the tree](#blake3-in-the-tree).

### SHA-256 written out

- **What it is:** A SHA-256 in one header, used for the digest in the keys of stored guests.
- **Where:** [`fdbserver/netphys/Sha256.h`].
- **State:** [built and gated][states], through [`feed-gate`][gates] and the workload that loads a stored guest.
- **Evidence:** Not applicable.
- **Used by:** [hashing](hashing.md#digests-fixed-by-another-format).
- **Easy to forget because:** the tree has three digests in use for content (this one, SHA-512/256 in the chunker, and
  BLAKE3), each fixed by a different format.
- **Related:** [guests stored by content
  address](innovations_interpreter_and_logic.md#guests-stored-by-content-address).

[`casync.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/contrib/fz/src/casync/casync.h
[`casync_fdb.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/contrib/fz/src/casync/casync_fdb.h
[`casync_programs_differential`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/casync_programs_differential.cpp
[`casync_test.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/contrib/fz/src/casync/casync_test.cpp
[`contrib/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/contrib
[`contrib/fz/cmake/fz_mbedtls.cmake`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/contrib/fz/cmake/fz_mbedtls.cmake
[`contrib/fz/cmake/fz_picoquic.cmake`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/contrib/fz/cmake/fz_picoquic.cmake
[`contrib/fz/src/ca/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/contrib/fz/src/ca
[`contrib/fz/src/casync/buzhash_table.inc`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/contrib/fz/src/casync/buzhash_table.inc
[`contrib/fz/src/casync/casync.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/contrib/fz/src/casync/casync.cpp
[`contrib/fz/src/casync/casync_index.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/contrib/fz/src/casync/casync_index.h
[`contrib/fz/src/mbedtls_config/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/contrib/fz/src/mbedtls_config
[`contrib/fz/src/transport/frame_transport.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/contrib/fz/src/transport/frame_transport.h
[`contrib/fz/src/transport/fz_quic.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/contrib/fz/src/transport/fz_quic.cpp
[`contrib/fz/src/transport/fz_quic.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/contrib/fz/src/transport/fz_quic.h
[`contrib/fz/thirdparty/mbedtls/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/contrib/fz/thirdparty/mbedtls
[`contrib/fz/thirdparty/picoquic/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/contrib/fz/thirdparty/picoquic
[`contrib/fz/thirdparty/picotls/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/contrib/fz/thirdparty/picotls
[`fdbserver/netphys/NetphysCore.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysCore.h
[`fdbserver/netphys/NetphysFeed.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysFeed.h
[`fdbserver/netphys/NetphysLeaves.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysLeaves.h
[`fdbserver/netphys/NetphysMetricsPost.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysMetricsPost.h
[`fdbserver/netphys/Sha256.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/Sha256.h
[`fdbserver/netphys/tools/casync_programs_differential.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/casync_programs_differential.cpp
[`fdbserver/netphys/tools/store-programs-v1.txt`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/store-programs-v1.txt
[`layers/vsekaiCommons/game/web/ws_bridge.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/game/web/ws_bridge.cpp
[`server_gauges_proof`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/server_gauges_proof.cpp
[`stepEdge`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysCore.h#L629
[BLAKE3]: https://github.com/BLAKE3-team/BLAKE3
[gates]: innovations_tooling.md#every-gate
[Mbed TLS]: https://github.com/Mbed-TLS/mbedtls
[picoquic]: https://github.com/private-octopus/picoquic
[picotls]: https://github.com/h2o/picotls
[plan]: CORE.md#countermeasures-and-plan
[states]: innovations.md#how-to-read-an-entry
