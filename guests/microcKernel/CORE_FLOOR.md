# The cores floor: what 22,000 costs, and why it is not the bots

A companion to [`FLOW_LANES.md`](FLOW_LANES.md). That doc proves the tick's area-of-interest cost minimizes to
**O(Δ) per actor** and asks how low the order of growth can go per unit of concurrency. This doc answers the next
question — *so how many cores for 22,000?* — in two steps: it makes the per-actor message order of growth a
**reproducible count** (not a wall time, not bytes/s on a cloud box), and from that plus Earth physics it derives
the **minimum cores** as a lower-bound argument. As in `FLOW_LANES.md`, claims are stated in the terms of the
literature, each cited in [`CITATION.cff`](CITATION.cff), with the project's coinage given once in parentheses.

## The order of growth as a count, gated under nix

`fdbserver/netphys/tools/scaling_differential.cpp` steps a seeded world of N entities against the real halo-0
vis-check (`fdbserver/netphys/NetphysVisCheck.h`) and counts, per viewer per tick, the one-way messages
(`FLOW_LANES.md` → the message count *is* `VisCheck.halo0`'s output delta across ticks):

- **cold = `|halo0|`** — the full view-frame fanout, the **Θ(k)** cold-start cost before any pair is certified;
- **steady = `|halo0(t) △ halo0(t-1)|`** — the enter/leave delta, the **Θ(Δ)** dead-reckoned cost.

Swept over N at **fixed density** (the side grows as √N so halo-0 occupancy is constant), both are flat in N —
the per-actor claim, that an actor pays for who it sees, not for the world's population:

| N | cold (msgs/viewer/tick) | steady (msgs/viewer/tick) |
|------|-------|--------|
| 256 | 7.67 | 0.058 |
| 512 | 7.67 | 0.077 |
| 1024 | 7.64 | 0.080 |
| 2048 | 7.70 | 0.062 |
| 4096 | 7.70 | 0.071 |

Fitted exponents: cold **+0.002**, steady **+0.026** — both ≈ 0. The dead-reckoning gap cold/steady is **~109×**
at N=4096, the kinetic-certificate (Basch, Guibas & Hershberger 1999) win stated as a count. Two controls fire in
the same run, or the gate sees nothing:

- **Crowding** (fixed map, density climbs with N): per-viewer cost 6.7 → 14.7 → 29.3 → 57.2 → 116.0, exponent
  **+1.017** — super-linear, and it *must* diverge from flat. This is why the model partitions into
  bounded-density zones (`partitionByZone`, `contract-spatial-oracle`): without the zone cap the per-viewer set
  tracks the population.
- **Quiet** (a motionless world): **0** steady messages, exactly. A dead-reckoned pair that never moves raises no
  enter/leave event — the kinetic certificate's fixpoint, proved per-pair as `VisCheck.sees_fixpoint`
  (`lean/VisCheck.lean`).

The run prints a per-tick halo0-size fold `SCALING_FOLD = 4314917571088352825` — integer-only, so identical on
every machine — and `lean/VisCheck.lean` reproduces it from the spec and pins it (`scalingFold_matches_C`, by
`native_decide`), the same cross-language reconciliation `vectorHash` gives the single-snapshot check. The gate is
wired into `fdbserver/netphys/CMakeLists.txt`, `netphysToolTargets` in `flake.nix`, and a step in
`.github/workflows/netphys.yml`.

## The cores floor for N = 22,000

The minimum is the **maximum over the independent physical floors**, under Earth physics (human avatars, walk/run
speeds, realistic density) and "barely possible" (order-optimal, dead-reckoned steady state, commit overlapped
with step). The cost unit the count above establishes — flat per actor — is what lets the simulation floor stay
low as N grows.

| Floor | Value | Binding? |
|---|---|---|
| Simulation compute (22k avatars: integrate + Morton broadphase + contacts + the ~8-candidate halo-0 test) | ~4×10⁸ ops/s ≈ **0.2 core** → 1 | no |
| Messages, dead-reckoned Θ(Δ) | ~10²–10³ packets/tick total | no |
| Speed-of-light wire | tick budget 15.6 ms ≈ **3,120 km of fiber** → majority RTT caps diameter at **≤ ~300 km** | geometry, not count |
| **Non-Byzantine consensus quorum** | **2f+1 = 3 nodes** (f=1), in distinct failure domains | **yes** |

- **The Grace Hopper wire.** A tick is a length of signal path: at ~20 cm/ns in fibre, 15.6 ms is ~3,120 km. Every
  segment — gather, step, commit a durable quorum, hear back — spends that one wire. On a single board the internal
  wires cost nanoseconds (negligible); the only segment where distance *is* time is the durability quorum, whose
  majority round trip must be a small fraction of the tick. A quorum spread across continents (~5,000 km, ~50 ms
  RTT) exceeds the tick on the wire alone — so authoritative 64 Hz is one region, everything farther dead-reckoned.
- **The binding floor is the consensus requirement, not the bots.** Crash-fault (non-Byzantine) state-machine
  replication (Schneider 1990; Lamport 1998) tolerates f failures with a **2f+1** majority. For f=1 that is **3
  nodes in 3 failure domains** — which forbids the single-box answer: one machine is one failure domain. FoundationDB
  realizes this in its Paxos coordinators (generation registers) and in TLogs replicated f+1 for commit durability.
  Byzantine tolerance would need 3f+1 = 4 and a second round (more wire); it is not required here, so non-Byzantine
  is the cheapest fault-tolerant floor there is.

**Result:** the minimum is **~8 cores across exactly 3 fault-separated nodes, ≤ ~300 km apart** — the ~8 split
roughly as simulation (~1–2, zone-sharded), the FDB commit pipeline's distinct roles (GRV/commit proxy, resolver,
cluster controller + ratekeeper), and the replicated TLog/storage. The 22,000 bodies are **~1 of those cores**;
220,000 would not move the simulation floor. The floor is set by the 2f+1 quorum and the speed of light, and the
scaling gate's flat per-actor exponent is precisely what keeps population from ever becoming the term that pushes
past it. (Drop the consensus requirement — f=0 — and it collapses to ~1–2 cores on one box, with no crash
tolerance.)

## Why the connected-UDP entry scaled badly

The gap between this floor and the measured wall of the `arjaythedev/mmo-server-challenge` entry (native Tidepool,
`layers/vsekaiCommons/game/`) is one piece of socket topology, confirmed in the live code: the referee `connect()`s
its UDP socket and picks its port by index (`bot/tidepool_bot.cpp:699`, `:701`; the server binds `PORT..PORT+15`,
`server/tidepool_server.cpp:22`). A connected socket delivers only from the one server port, so **which process
serves a player is a function of its port index, not its world position.** Egress is pinned to identity, not
location.

That single binding destroys spatial locality. Each process's sessions are scattered across the whole map, so to
build each of them a neighbourhood it must ghost ~19,000 of 22,000 players — the relay/grid half of the tick is
**O(N) per process and does not divide across cores.** Sharding by space would fix the grid to O(N/cores) but then
the authoritative view-frame lives on a different process than the one that must egress it, forcing cross-process
view-frame shipping (~190 MB/s–1.9 GB/s, past FDB's commit path) — so the natural fix is closed by the same pin.
The result is a perfectly parallelizable O(N) problem run as *p* processes each doing O(N): fake parallelism.

Rescind the pin — route egress through the WebTransport edge (`contrib/fz`) so a player's stream follows the core
that owns its zone — and the relay half divides, the cross-process GB/s cost vanishes (the zone owner both authors
and ships its frame), and the gate's flat per-actor exponent holds end to end. That is this branch's design
(`dev/flow-lane-model` → netphys zones + the WebTransport edge); the connected-UDP referee was the competition's
constraint, not this architecture's.

## What is established, and what is not

**Established** — reproducible or proved: the flat per-actor message exponent (the nix gate, exponents ≈ 0), the
crowding and quiet controls (the latter proved per-pair as `sees_fixpoint`), and the C↔Lean fold reconciliation
(`scalingFold_matches_C`, `native_decide`). The spatial core these rest on is proved upstream in
`V-Sekai-fire/contract-spatial-oracle`, as `FLOW_LANES.md` records.

**Not established** — the **~8-core / 3-node floor is a lower-bound argument** from compute, the speed of light, and
the 2f+1 quorum; it is not a validated capacity run. No wall time, no realized speedup, no measured 22k ramp, and
no claim that 8 cores *suffice* — only that nothing physical lets 22,000 durable, fault-tolerant, 64 Hz actors cost
*fewer* than 3 fault-separated nodes, and that the bodies are not the reason it is not one core. This is the same
boundary `FLOW_LANES.md` draws: the order of growth and its floor are results; the capacity is a desk measurement
this model does not make.

## References

See [`CITATION.cff`](CITATION.cff) for full entries. Claim → source:

- Kinetic certificates, the dead-reckoned quiet pair costing zero: **Basch, Guibas & Hershberger 1999**; dead
  reckoning / per-tick update suppression: **Singhal & Zyda 1999**.
- The zone partition / bounded per-tile density, the broadphase and its Ω(N+k) lower bound:
  **V-Sekai-fire/contract-spatial-oracle** (Lean 4), as in `FLOW_LANES.md`.
- Non-Byzantine (crash-fault) consensus and the 2f+1 majority quorum: **Lamport 1998** (Paxos); state-machine
  replication and the quorum sizes: **Schneider 1990**; the asynchronous impossibility that forces a timing model:
  **Fischer, Lynch & Paterson 1985**.
- Signal-propagation distance as time (the nanosecond "wire"): **Hopper**.
