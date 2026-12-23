# Minimizing the Tidepool tick's order of growth: O(Δ) per zone/actor

A decision, modeled in `lean microc` (`lean/TickLanes.lean`) and gated by `run_tick_lanes_proof.sh`. It stands on
the formal proofs in **V-Sekai-fire/contract-spatial-oracle** (Lean 4), which this tick's `morton_tree.hpp` ports;
it is stated in the terms of the literature, each cited in [`CITATION.cff`](CITATION.cff), with the project's own
coinage given once in parentheses.

## The question

The referee bot connects its UDP socket, so a player's egress is pinned to the process that owns its port.
Sessions are port-pinned and spatially scattered: a process cannot shrink its set of N peers, and routing
authority-built view-frames between processes would need gigabytes/s through FoundationDB. The one lever is the
per-process tick cost in `layers/vsekaiCommons/game/server/world.cpp`. How low can its order of growth go, per
unit of concurrency?

## Already proved: the broadphase, the zone partition, temporal coherence, and the lower bound

**V-Sekai-fire/contract-spatial-oracle** (public, Lean 4: "proofs for the fabric's Morton code and predictive
BVH, and the generator of `predictive_bvh.h`") proves the spatial core this tick depends on — `world.cpp`'s
`MortonTree` (`morton_tree.hpp`) is a port of its predictive-BVH (pbvh) query:

- **Morton-cell nesting** (`PredictiveBvh/core/MortonCell.lean`): `same_prefix_same_span`,
  `different_cells_disjoint`, `inMortonCell_own_origin` — a Morton prefix is one aligned cell, cells of a depth
  are disjoint; the hierarchy's nesting invariant. (The project's "nested morton tile-halos"; a **linear BVH**
  node is a contiguous Morton-code interval — Karras 2012; Lauterbach 2009.)
- **Broadphase + zone partition** (`core/MortonBroadphase.lean`): an **O(N + k)** broadphase that reports all k
  overlapping pairs, proved sound (`morton_prune_sound`, `aabbOverlapsDec_false_implies_disjoint`), and
  `partitionByZone`, which splits the Morton-sorted entries into `2^zoneBits` **zones** — the authority/interest
  fanout, each an independent broadphase unit. (A zone is the unit of concurrency; the project's "morton
  tile-halo".)
- **Temporal coherence** (`core/TemporalCoherence.lean`): an incremental `tickBroadphase` with `pairsUnchanged`
  and the executable specification *tick work ≤ full-broadphase work* — the output-sensitive **Δ** bound.
- **Lower bound** (`core/LowerBound.lean`): the **Ω(N + k)** argument — output Ω(k) (each pair must be reported) +
  input Ω(N) (each entity must be read) — so the Morton-range broadphase is order-optimal. (Recorded as the
  argument with Lean restatement stubs, not a deep mechanized proof.)

So the broadphase's cost, its zone partition, its temporal-coherence minimum and its optimality are not merely
cited to the literature — they are proved in that sister repo. k is the number of overlapping pairs; in AOI terms
these are the **awareness pairs** (Benford & Fahlén 1993) a viewer perceives, computed as **fixed-radius near
neighbors** (Bentley, Stanat & Williams 1977).

## This model: the 2D AOI specialization, as lean-microc kernels

`TickLanes.lean` specializes that spatial core to the tick's halo-0 area-of-interest check and casts it as SIMT
kernels, re-proving the invariant it directly uses and adding the per-pair AOI facts:

- **Nesting invariant, 2D** (`morton_prefix_is_the_lbvh_node`, `bv_decide`): the 2D form of
  `contract-spatial-oracle`'s `MortonCell` — a leaf LBVH node is one contiguous Morton interval, the concentric
  halos the coarser intervals above it.
- **The perception function** `decide1` (ported from `morton/lean/GarrisonScan.lean`): one awareness pair's
  decision. **Completeness** (`decide1_kept`): a perceived pair has each axis ≤ `KQ`, so it lies inside the
  viewer's AOI box — hence inside the viewer's own zone, never across a zone boundary (the planted control, a box
  below `KQ`, is proved to drop a perceived pair). **Certificate stability** (`decide1_near`,
  `decide1_ring_not_due`): a pair that does not cross the hysteresis band raises no event — the kinetic
  certificates that bound per-tick work to Δ.
- **The partition, as a kernel** (`aoiNodeScan`): each workgroup one zone (a leaf LBVH node), each lane one
  awareness pair; each lane touches only its own peer and the viewer and writes only its slot, so `raceCheck`
  (forward vs reverse lane and zone order) accepts it — the pairs are independent across lanes and zones. The
  controls `crossNodeRace` and `flatScanRace` are races `raceCheck` must refuse (the partition holds only because
  zones are independent, and the within-zone keep-list compaction is a prefix-sum scan, O(run/k + log k), not a
  flat map).

## The result, in actor one-way-comms

The cost unit is one **actor one-way message** — a single asynchronous send between actors (Hewitt, Bishop &
Steiger 1973), realized on the wire as one fixed 100-byte entity packet (CORE.qmd, PROTOCOL.qmd). An actor is a
FoundationDB **Flow coroutine** (the project's "flow coroutine"), not a thread or process (a tidepool process is
one thread, `tickpool/tick_pool.hpp`, and port-pinning forbids sharing a session); its within-tick compute is a
data-parallel dispatch (Zve64x vector lanes, or a GPU subgroup), the two targets `MicroCKernel` emits from one
source. Measured in those messages, an actor owning one zone sends, per tick:

> **comms(actor) = Θ(Δ)** one-way messages — one per awareness enter/leave event in the actor's zone — a quiet
> (dead-reckoned, newest-tick-wins) awareness pair costing **zero** messages.

It is order-optimal: at least Ω(Δ) messages must leave (each event must be told to someone), and the kinetic spec
sends at most that many. Before any pair is certified (a cold start) it degrades to **Θ(k_zone)** — one message
per visible peer, so Σ over zones = Θ(k) awareness pairs — which is `contract-spatial-oracle`'s broadphase
*output*, and whose lower bound Ω(k) ("each pair must be reported", `LowerBound.lean`) is exactly the statement
that each one-way message is unavoidable. So the challenge's "gigabytes/s of view-frames through FDB" is bounded
by Σ Δ — the awareness changes — not by Σ k, the whole interest set; the vis-check's output delta
(`VisCheck.halo0` across ticks) is that message count.

## What is established, and what is not

Proved in **contract-spatial-oracle** (Lean 4): the Morton-cell nesting, the broadphase soundness and its zone
partition, the temporal-coherence incremental bound; the Ω(N + k) optimality is recorded as the standard
output+input argument. Proved **here** (`TickLanes.lean`): the 2D nesting invariant this model uses, the AOI
completeness `decide1_kept` and its tight-bound control, the certificate-stability lemmas, the zone/lane
order-independence (`raceCheck` accepts the scans, refuses both race controls), and that the emitted C and Slang
match the Lean gold bit-for-bit on the native and `rv64imac` paths (a planted printer defect must, and does, change
the bytes). The canonical halo-0 vis-check itself — `fdbserver/netphys/NetphysVisCheck.h`, the VIS_GATE — is
proved in `lean/VisCheck.lean`: `sees_enter`/`sees_far`/`sees_band`/`sees_ignores_layer` (the hysteresis band is
the KDS certificate `sees_band` makes precise), the two planted controls are proved to change the answer, and the
4096-vector hash is reconciled bit-exactly to `vischeck_differential.cpp`'s `VISCHECK_VECTOR_HASH` by
`native_decide`. The distance core is a **32-bit MicroC function** `visWithin` (the 3× precision ladder carries
the ~53-bit squared distance exactly), proved well-formed and emittable (`visWithin_wf`, `visWithin_roundtrip`)
and bit-exact with the `Int` spec on every corpus vector (`visWithin_matches_spec_corpus`). The vis-check's own
**lower bound is not duplicated here** — it is proved upstream in `contract-spatial-oracle`'s `LowerBound.lean`.

**Not** established: any wall time, realized speedup, what a vector unit or GPU buys, the tick budget, or any
concurrent-bot count. `contract-spatial-oracle`'s `ZoneConcurrency.lean` is a work oracle, not a validated live
run; the numbers here remain unmeasured projections. The result is that the AOI order of growth *can* be brought to
O(Δ) per actor and that the decomposition is sound and (in the sister repo) proved; whether that becomes
tick-budget headroom is a desk-measurement question this model does not answer.

## How it is checked

`run_tick_lanes_proof.sh <out>`: `lake build tick_lanes_emit` writes the Slang and work-item-loop C prints and
`tick_lanes_gold.txt` (the hashes `evalKernel` gives, written only for a kernel `raceCheck` accepts); the C is run
natively and as an `rv64imac` ELF under QEMU, and every buffer on every path must equal the Lean gold. Controls
that must fire in the same run: `crossNodeRace` and `flatScanRace` are refused inside the Lean semantics, and the
printer defect (`|` printed as `&` in `zorder_ghost`, corrupting a Morton code but no index) changes the output.
With `SLANGC` set, each shader is also compiled to SPIR-V and validated. Prints `TICK_LANES_PASS` / `_FAIL`.

## References

[`CORE_FLOOR.md`](CORE_FLOOR.md) is the companion: it makes this order of growth a reproducible count
(`scaling_differential`, gated under nix) and derives from it the minimum cores for 22,000 — a lower-bound
argument set by the non-Byzantine 2f+1 quorum and the speed of light, not by the bot count.

See [`CITATION.cff`](CITATION.cff) for full entries. Claim → source:

- The proved spatial core (broadphase, zones, Morton-cell nesting, temporal coherence, Ω(N+k)):
  **V-Sekai-fire/contract-spatial-oracle** (Lean 4).
- Linear BVH, node = contiguous Morton interval: **Karras 2012**; **Lauterbach et al. 2009**; **Apetrei 2014**.
- Z-order curve / linear quadtree: **Morton 1966**; **Gargantini 1982**.
- Awareness pairs / aura–nimbus / spatial publish–subscribe: **Benford & Fahlén 1993**; **Boulanger et al. 2006**.
- Fixed-radius near neighbors, O(k·n): **Bentley, Stanat & Williams 1977**; GPU Morton-grid realization:
  **Green 2010**; **Hoetzlein 2014**.
- Kinetic data structures, certificates and events: **Basch, Guibas & Hershberger 1999**.
- Dead reckoning, per-tick update suppression: **Singhal & Zyda 1999**.
- Actor model (the unit of concurrency): **Hewitt, Bishop & Steiger 1973**.
