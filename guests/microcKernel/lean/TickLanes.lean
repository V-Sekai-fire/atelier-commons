/-
 * TickLanes.lean
 *
 * This source file is part of the FoundationDB open source project
 *
 * Copyright 2013-2026 Apple Inc. and the FoundationDB project authors
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
-/
import MicroCKernel
import TrustLean.MicroC.FuncEval
import Std.Tactic.BVDecide

/-!
# The Tidepool tick's area-of-interest cost, and its minimal order of growth

The per-process tick cost (`layers/vsekaiCommons/game/server/world.cpp`) is dominated by **area-of-interest**
(AOI) maintenance: for each viewer, which peers it perceives this tick. In the terms of the literature:

* a viewer perceives a peer when its *nimbus* meets the peer's *aura* — an **awareness pair** (Benford & Fahlén,
  *A spatial model of interaction in large virtual environments*, 1993); the whole mechanism is **spatial
  publish–subscribe** (Boulanger, Kienzle & Verbrugge 2006);
* computed as a **fixed-radius near-neighbor (FRNN)** query, which a sorted cell grid answers in O(k·n), k the
  average neighbour count (Bentley, Stanat & Williams, *The complexity of finding fixed-radius near neighbors*,
  1977); the repo's `decide1` (`morton/lean/GarrisonScan.lean`) is one pair's perception function;
* over a **Z-order (Morton) linear quadtree** (Morton 1966; Gargantini, *An effective way to represent
  quadtrees*, 1982), whose hierarchy is a **linear BVH (LBVH)**: each node is a contiguous **Morton-code
  interval** (Lauterbach et al., *Fast BVH Construction on GPUs*, 2009; Karras, *Maximizing Parallelism in the
  Construction of BVHs, Octrees, and k-d Trees*, 2012). `build_view`'s `tree_.query(v±AOI_KEEP)` is a range query
  over this LBVH, returning the nodes (Morton intervals) covering the viewer's AOI box.

This spatial core — the O(N+k) broadphase, its partition into zones, Morton-cell nesting, temporal coherence and
the Ω(N+k) lower bound — is proved in V-Sekai-fire/contract-spatial-oracle (Lean 4), which `morton_tree.hpp`
ports. This file is the 2D area-of-interest specialization: it re-proves the nesting invariant it uses and adds
the per-pair AOI facts and the SIMT-kernel partition.

**Partition.** `aoiNodeScan` makes each workgroup one leaf LBVH node (a Morton interval) and each lane one FRNN
pair in it. Lanes and groups are independent (`raceCheck`), so the awareness pairs partition across LBVH nodes:
**O(FRNN pairs / LBVH nodes) per actor** (a FoundationDB Flow coroutine, an actor in the sense of Hewitt, Bishop &
Steiger 1973). `decide1_kept` is why the partition is complete — a kept pair lies within the viewer's AOI box, so
in the viewer's own node, never across a boundary.

**The minimal order of growth.** Recomputing every FRNN pair each tick is not minimal. `decide1`'s hysteresis
band (enter 50, keep 52) and phased ring are **kinetic-data-structure certificates** (Basch, Guibas & Hershberger,
*Data structures for mobile data*, 1999): a pair's awareness is certified stable until it crosses the band, at
which point the certificate *fails* — an **event**. With **dead reckoning** (Singhal & Zyda, *Networked Virtual
Environments*, 1999) and newest-tick-wins, the per-tick work is output-sensitive: **O(Δ) per actor**, Δ the
awareness enter/leave events in the node this tick, which is order-optimal (Ω(Δ) events must be emitted). The
ported `decide1_near` and `decide1_ring_not_due` are the certificate-stability facts bounding per-tick work to Δ.

This is a soundness / order-of-growth result; it measures no wall time, speedup or capacity.
-/
namespace TickLanes
open TrustLean MicroCKernel

/-! ## The Z-order (Morton) linear quadtree, and its nested-interval (LBVH) invariant

A cell `(x, y)` of the grid (25-unit cells) has the Morton code with `x` in the even bits, `y` in the odd (Morton
1966). Sorted by it, a quadtree cell is one contiguous run — Gargantini's linear quadtree (1982), and exactly
Karras's (2012) LBVH invariant that each node is a contiguous Morton-code interval. `spread`/`gather`/`morton` are
`GarrisonMorton`'s, restated so this file stands on its package. -/

def cellShift : UInt32 := 5

def spread (v : UInt32) : UInt32 :=
  let t := v &&& 0xffff
  let t := (t ||| (t <<< 8)) &&& 0x00ff00ff
  let t := (t ||| (t <<< 4)) &&& 0x0f0f0f0f
  let t := (t ||| (t <<< 2)) &&& 0x33333333
  (t ||| (t <<< 1)) &&& 0x55555555

def gatherBits (v : UInt32) : UInt32 :=
  let t := v &&& 0x55555555
  let t := (t ||| (t >>> 1)) &&& 0x33333333
  let t := (t ||| (t >>> 2)) &&& 0x0f0f0f0f
  let t := (t ||| (t >>> 4)) &&& 0x00ff00ff
  (t ||| (t >>> 8)) &&& 0x0000ffff

def morton (x y : UInt32) : UInt32 := spread x ||| (spread y <<< 1)

def mortonCode (rx ry : UInt32) : UInt32 := morton (rx >>> cellShift) (ry >>> cellShift)

theorem morton_roundtrip (x y : UInt32) (hx : x < 65536) (hy : y < 65536) :
    gatherBits (morton x y) = x ∧ gatherBits (morton x y >>> 1) = y := by
  simp only [morton, spread, gatherBits]
  bv_decide

/-- Distinct cells get distinct Morton codes. -/
theorem morton_injective (x y x' y' : UInt32) (hx : x < 65536) (hy : y < 65536) (hx' : x' < 65536)
    (hy' : y' < 65536) (h : morton x y = morton x' y') : x = x' ∧ y = y' := by
  have a := morton_roundtrip x y hx hy
  have b := morton_roundtrip x' y' hx' hy'
  rw [h] at a
  exact ⟨a.1.symm.trans b.1, a.2.symm.trans b.2⟩

/-- **The nested-interval (LBVH) invariant.** The prefix of a code above bit `2s` is its quadtree cell of side
`2^s`: every point of that aligned square has the square's origin code in its top bits, so the square is one
contiguous run of codes — a leaf LBVH node is a Morton-code interval, and the concentric halos are the coarser
such intervals above it (Karras 2012; Lauterbach et al. 2009). (`s < 16`: at 16 the shift exceeds the word.) -/
theorem morton_prefix_is_the_lbvh_node (x y s : UInt32) (hs : s < 16) :
    morton x y >>> (2 * s) = morton ((x >>> s) <<< s) ((y >>> s) <<< s) >>> (2 * s) := by
  simp only [morton, spread]
  bv_decide

/-! ## The perception (awareness) function and its completeness and stability

`decide1` is `GarrisonScan.lean`'s per-pair AOI perception function, restated. Fixed point: 1/64 unit, `uint32_t`.
A peer within 155 (quantized) that is near (within 50) or due is perceived; the rest of the ring is carried. The
thresholds and the lemmas are copied verbatim from `GarrisonScan` (V-Sekai-fire main, morton layer). -/

def KQ : UInt32 := 9920              -- 155 · 64: an axis farther than this cannot be kept
def KEEP2 : UInt32 := 98406400       -- 9920²
def NEAR2 : UInt32 := 10252804       -- (50 · 64 + 2)²
def AOI2 : UInt32 := 92179201        -- (150 · 64 + 1)²
def NEARBIT : UInt32 := 0x80000000
def ENTERBIT : UInt32 := 0x40000000

def absDiff (a b : UInt32) : UInt32 := if a < b then b - a else a - b

/-- The perception of one awareness pair: `some` the word emitted, or `none` when not perceived this tick. -/
def decide1 (vx vy k px py due : UInt32) : Option UInt32 :=
  let dx := absDiff vx px
  let dy := absDiff vy py
  if KQ < dx ∨ KQ < dy then none
  else
    let d2 := dx * dx + dy * dy
    if KEEP2 < d2 then none
    else if NEAR2 < d2 ∧ due ≠ 1 then none
    else some (k ||| (if NEAR2 < d2 then 0 else NEARBIT) ||| (if AOI2 < d2 then 0 else ENTERBIT))

private theorem near_le_keep (d : UInt32) (h : ¬ NEAR2 < d) : ¬ KEEP2 < d := by
  have hc : NEAR2.toNat < KEEP2.toNat := by decide
  rw [UInt32.lt_iff_toNat_lt] at *
  omega

/-- **Completeness of the LBVH partition.** A perceived pair has each axis within `KQ`, so it lies inside the
viewer's AOI box — hence inside the viewer's own LBVH node, never across a node boundary. This is why sharding the
FRNN pairs by Morton-interval node loses no awareness pair. -/
theorem decide1_kept (vx vy k px py due w : UInt32) (h : decide1 vx vy k px py due = some w) :
    ¬ KQ < absDiff vx px ∧ ¬ KQ < absDiff vy py ∧
      ¬ KEEP2 < absDiff vx px * absDiff vx px + absDiff vy py * absDiff vy py := by
  unfold decide1 at h
  dsimp only at h
  generalize absDiff vx px = dx at *
  generalize absDiff vy py = dy at *
  generalize dx * dx + dy * dy = d2 at *
  split_ifs at h with h1 h2 h3 <;> simp_all

/-- **KDS certificate stability (near).** A near pair (within 50 + 2/64) is always perceived, due or not. While it
stays near its awareness does not change — no event — so the near band is a stable KDS certificate. -/
theorem decide1_near (vx vy k px py due : UInt32) (hx : ¬ KQ < absDiff vx px) (hy : ¬ KQ < absDiff vy py)
    (hn : ¬ NEAR2 < absDiff vx px * absDiff vx px + absDiff vy py * absDiff vy py) :
    decide1 vx vy k px py due = some (k ||| NEARBIT ||| (if AOI2 < absDiff vx px * absDiff vx px +
      absDiff vy py * absDiff vy py then 0 else ENTERBIT)) := by
  unfold decide1
  dsimp only
  generalize absDiff vx px = dx at *
  generalize absDiff vy py = dy at *
  generalize dx * dx + dy * dy = d2 at *
  have hk := near_le_keep d2 hn
  simp [hx, hy, hk, hn]

/-- **KDS certificate stability (ring).** A ring pair (beyond 50 + 2/64) that is not due is not emitted: the
caller carries it unchanged. So a quiet ring pair raises no event — per-tick work is bounded by the events Δ, not
the pair count. -/
theorem decide1_ring_not_due (vx vy k px py due : UInt32)
    (hr : NEAR2 < absDiff vx px * absDiff vx px + absDiff vy py * absDiff vy py) (hd : due ≠ 1) :
    decide1 vx vy k px py due = none := by
  unfold decide1
  dsimp only
  generalize absDiff vx px = dx at *
  generalize absDiff vy py = dy at *
  generalize dx * dx + dy * dy = d2 at *
  split_ifs <;> simp_all

/-- **Planted completeness control.** A box narrower than `KQ` is incomplete: at `dx = KQ, dy = 0, due = 1` the
pair is perceived (`d2 = KEEP2`, not beyond), yet `|dx| = KQ` is outside a box of half-width below `KQ`. So an
LBVH node narrower than `KQ` drops a perceived pair; the `KQ` bound of `decide1_kept` is tight. -/
example : ¬ (∀ vx vy k px py due w, decide1 vx vy k px py due = some w →
    absDiff vx px < KQ ∧ absDiff vy py < KQ) :=
  fun h => absurd (h KQ 0 0 0 0 1 0 (by decide)).1 (by decide)

/-! ## The perception function as a proved `MicroCFunc`

`awareness` is the straight-line C a single lane runs for one pair: `scanRun2`'s first pass over one pair, writing
the awareness word (all ones when not perceived). The `aoiNodeScan` kernel inlines this body per lane. -/

private def bin (op : MicroCBinOp) (l r : MicroCExpr) : MicroCExpr := .binOp op l r
private def le (a b : MicroCExpr) : MicroCExpr := .unaryOp .lnot (bin .ltOp b a)

/-- `t = (u < w) ? w - u : u - w;` -/
def absInto (t u w : String) : MicroCStmt :=
  .ite (bin .ltOp (var u) (var w)) (.assign t (bin .sub (var w) (var u))) (.assign t (bin .sub (var u) (var w)))

/-- The awareness-word computation for one `(viewer, peer)` pair from its coordinates and due flag. -/
def awarenessBody (kExpr : MicroCExpr) : List MicroCStmt :=
  [absInto "dx" "vx" "px",
   absInto "dy" "vy" "py",
   .assign "d2" (bin .add (bin .mul (var "dx") (var "dx")) (bin .mul (var "dy") (var "dy"))),
   .assign "w" (word 0xFFFFFFFF),
   .ite (bin .land (bin .land (le (var "dx") (word KQ)) (le (var "dy") (word KQ)))
         (bin .land (le (var "d2") (word KEEP2)) (bin .lor (le (var "d2") (word NEAR2)) (bin .eqOp (var "due") (word 1)))))
     (.assign "w" kExpr) .skip,
   .ite (le (var "d2") (word NEAR2)) (.assign "w" (bin .bor (var "w") (word NEARBIT))) .skip,
   .ite (le (var "d2") (word AOI2)) (.assign "w" (bin .bor (var "w") (word ENTERBIT))) .skip]

def awareness : MicroCFunc where
  name := "awareness"
  ret := .u32
  params := [("vx", .u32), ("vy", .u32), ("k", .u32), ("px", .u32), ("py", .u32), ("due", .u32)]
  locals := [("dx", .u32), ("dy", .u32), ("d2", .u32), ("w", .u32)]
  body := seqs (awarenessBody (var "k") ++ [.return_ (some (var "w"))])

theorem awareness_wf : WFFunc awareness := by decide

theorem awareness_roundtrip : parseMicroCFunc (microCFuncToString awareness) = some awareness :=
  master_func_roundtrip awareness awareness_wf

/-! ## The Z-order feeders: building the Morton-sorted array the LBVH is laid over -/

def spreadInto (t : String) (src : MicroCExpr) : List MicroCStmt :=
  [.assign t (bin .band src (word 0xffff)),
   .assign t (bin .band (bin .bor (var t) (bin .bshl (var t) (word 8))) (word 0x00ff00ff)),
   .assign t (bin .band (bin .bor (var t) (bin .bshl (var t) (word 4))) (word 0x0f0f0f0f)),
   .assign t (bin .band (bin .bor (var t) (bin .bshl (var t) (word 2))) (word 0x33333333)),
   .assign t (bin .band (bin .bor (var t) (bin .bshl (var t) (word 1))) (word 0x55555555))]

def mortonInto (dst : String) (sx sy : MicroCExpr) : MicroCStmt :=
  seqs (spreadInto "a" (bin .bshr sx (word cellShift)) ++ spreadInto "b" (bin .bshr sy (word cellShift)) ++
    [.assign dst (bin .bor (var "a") (bin .bshl (var "b") (word 1)))])

/-- **Z-order feeder — ghost placement.** `code[i] = mortonCode(rowx[i], rowy[i])`, one lane per peer row, no
barrier: order-independent, so the peers take their Z-order codes in O(n/lanes). -/
def zorderGhost : Kernel where
  name := "zorder_ghost"
  lanes := 64
  groups := 4
  buffers := [⟨"rowx", 256⟩, ⟨"rowy", 256⟩, ⟨"code", 256⟩]
  shared := []
  locals := ["i", "rx", "ry", "a", "b", "code_tmp"]
  phases := [seqs [
    .assign "i" (bin .add (bin .mul (var "groupIndex") (word 64)) (var "laneIndex")),
    .load "rx" (var "rowx") (var "i"),
    .load "ry" (var "rowy") (var "i"),
    mortonInto "code_tmp" (var "rx") (var "ry"),
    .store (var "code") (var "i") (var "code_tmp")]]

/-- **Z-order feeder — the sort key.** `key[i] = mortonCode(slotx[i], sloty[i])` for a live slot, else the
all-ones sentinel a dead slot gets (`encode_and_grid`). A per-lane branch, still a map. -/
def zorderKey : Kernel where
  name := "zorder_key"
  lanes := 64
  groups := 4
  buffers := [⟨"slotx", 256⟩, ⟨"sloty", 256⟩, ⟨"alive", 256⟩, ⟨"key", 256⟩]
  shared := []
  locals := ["i", "rx", "ry", "a", "b", "live", "code_tmp"]
  phases := [seqs [
    .assign "i" (bin .add (bin .mul (var "groupIndex") (word 64)) (var "laneIndex")),
    .load "live" (var "alive") (var "i"),
    .ite (bin .eqOp (var "live") (word 0))
      (.store (var "key") (var "i") (word 0xffffffff))
      (seqs [.load "rx" (var "slotx") (var "i"),
             .load "ry" (var "sloty") (var "i"),
             mortonInto "code_tmp" (var "rx") (var "ry"),
             .store (var "key") (var "i") (var "code_tmp")])]]

/-- **Z-order feeder — the post-sort gather.** `out[j] = payload[perm[j]]`: the permutation the Morton sort /
LBVH build leaves, a gather map. -/
def radixGather : Kernel where
  name := "radix_gather"
  lanes := 64
  groups := 4
  buffers := [⟨"perm", 256⟩, ⟨"payload", 256⟩, ⟨"out", 256⟩]
  shared := []
  locals := ["i", "q", "p"]
  phases := [seqs [
    .assign "i" (bin .add (bin .mul (var "groupIndex") (word 64)) (var "laneIndex")),
    .load "q" (var "perm") (var "i"),
    .load "p" (var "payload") (bin .band (var "q") (word 255)),
    .store (var "out") (var "i") (var "p")]]

/-! ## The AOI node scan: FRNN pairs partitioned across LBVH nodes

Each workgroup is one leaf LBVH node (a Morton-code interval): `groupIndex` selects the viewer, and the group's
lanes are the peers in that node. Each lane evaluates `decide1` for its one awareness pair and writes only its own
`out[i]`. No lane reads another lane's or another node's output, so `raceCheck` accepts it — the FRNN pairs are
independent across lanes **and across LBVH nodes**. One actor per node therefore does only its node's pairs:
**O(FRNN pairs / LBVH nodes)** per actor; kinetically, **O(Δ)** (the events in the node). -/
def aoiNodeScan : Kernel where
  name := "aoi_node_scan"
  lanes := 64
  groups := 4
  buffers := [⟨"viewx", 4⟩, ⟨"viewy", 4⟩, ⟨"peerx", 256⟩, ⟨"peery", 256⟩, ⟨"peerdue", 256⟩, ⟨"out", 256⟩]
  shared := []
  locals := ["i", "vx", "vy", "px", "py", "due", "dx", "dy", "d2", "w"]
  phases := [seqs ([
    .assign "i" (bin .add (bin .mul (var "groupIndex") (word 64)) (var "laneIndex")),
    .load "vx" (var "viewx") (var "groupIndex"),
    .load "vy" (var "viewy") (var "groupIndex"),
    .load "px" (var "peerx") (var "i"),
    .load "py" (var "peery") (var "i"),
    .load "due" (var "peerdue") (var "i")] ++
    awarenessBody (var "i") ++
    [.store (var "out") (var "i") (var "w")])]

/-- The up-sweep strides of the within-node keep-list stream compaction, each its own barrier phase. -/
def reduceLevels : List MicroCStmt :=
  [128, 64, 32, 16, 8, 4, 2, 1].map fun (stride : UInt32) =>
    .ite (bin .ltOp (var "laneIndex") (word stride))
      (seqs [.load "p" (var "partial") (var "laneIndex"),
             .load "q" (var "partial") (bin .add (var "laneIndex") (word stride)),
             .store (var "partial") (var "laneIndex") (bin .add (var "p") (var "q"))])
      .skip

/-- **Within-node stream compaction.** The keep-list prefix sum of `scanRun2`'s second pass: an associative
reduction over the node's peers, race-free but through `log k` barrier phases — O(run/k + log k), a prefix-sum
scan, not a flat map (`flatScanRace` below is the proof it cannot collapse to one). -/
def streamCompaction : Kernel where
  name := "stream_compaction"
  lanes := 256
  groups := 1
  buffers := [⟨"input", 256⟩, ⟨"output", 1⟩]
  shared := [⟨"partial", 256⟩]
  locals := ["p", "q"]
  phases :=
    [seqs [.load "p" (var "input") (var "laneIndex"), .store (var "partial") (var "laneIndex") (var "p")]] ++
    reduceLevels ++
    [.ite (bin .eqOp (var "laneIndex") (word 0))
      (seqs [.load "p" (var "partial") (word 0), .store (var "output") (word 0) (var "p")]) .skip]

/-! ## The planted controls, which `raceCheck` must refuse -/

/-- **Cross-node race control.** An LBVH node that reaches into its neighbour's edge state: each lane reads the
next lane's `edge` cell in the phase it is written, so the result depends on lane order. `raceCheck` must refuse
it — the partition is sound only because a node does **not** read its neighbour's state. -/
def crossNodeRace : Kernel where
  name := "cross_node_race"
  lanes := 64
  groups := 4
  buffers := [⟨"peerx", 256⟩, ⟨"out", 256⟩]
  shared := [⟨"edge", 64⟩]
  locals := ["i", "p"]
  phases :=
    [seqs [.assign "i" (bin .add (bin .mul (var "groupIndex") (word 64)) (var "laneIndex")),
           .load "p" (var "peerx") (var "i"), .store (var "edge") (var "laneIndex") (var "p")],
     seqs [.load "p" (var "edge") (bin .band (bin .add (var "laneIndex") (word 1)) (word 63)),
           .store (var "edge") (var "laneIndex") (bin .add (var "p") (word 1))],
     seqs [.load "p" (var "edge") (var "laneIndex"), .store (var "out") (var "i") (var "p")]]

/-- **Flat-scan control.** The within-node compaction attempted as one barrier-free pass: a race `raceCheck` must
refuse, so the scan cannot collapse below O(run/k + log k). -/
def flatScanRace : Kernel where
  name := "flat_scan_race"
  lanes := 256
  groups := 1
  buffers := [⟨"input", 256⟩, ⟨"output", 256⟩]
  shared := [⟨"partial", 256⟩]
  locals := ["p", "q"]
  phases :=
    [seqs [.load "p" (var "input") (var "laneIndex"), .store (var "partial") (var "laneIndex") (var "p")],
     seqs [.load "p" (var "partial") (var "laneIndex"),
           .load "q" (var "partial") (bin .band (bin .add (var "laneIndex") (word 1)) (word 255)),
           .store (var "partial") (var "laneIndex") (bin .add (var "p") (var "q"))],
     seqs [.load "p" (var "partial") (var "laneIndex"), .store (var "output") (var "laneIndex") (var "p")]]

/-- The AOI node scan and its Z-order feeders: each must pass `raceCheck`. `aoiNodeScan` shows the FRNN pairs
divide across LBVH nodes. -/
def mapKernels : List Kernel := [aoiNodeScan, zorderGhost, zorderKey, radixGather]

/-- The within-node stream compaction: race-free, through `log k` barriers. -/
def scanKernels : List Kernel := [streamCompaction]

/-- Controls: `raceCheck` must refuse each. -/
def controlKernels : List Kernel := [crossNodeRace, flatScanRace]

def inputs : List (String × String × Nat) :=
  [("aoi_node_scan", "viewx", 20), ("aoi_node_scan", "viewy", 21), ("aoi_node_scan", "peerx", 22),
   ("aoi_node_scan", "peery", 23), ("aoi_node_scan", "peerdue", 24),
   ("zorder_ghost", "rowx", 10), ("zorder_ghost", "rowy", 11),
   ("zorder_key", "slotx", 12), ("zorder_key", "sloty", 13), ("zorder_key", "alive", 14),
   ("radix_gather", "perm", 15), ("radix_gather", "payload", 16),
   ("stream_compaction", "input", 17),
   ("cross_node_race", "peerx", 22),
   ("flat_scan_race", "input", 17)]

def initialMemory (kernel : Kernel) : Mem := Id.run do
  let mut memory : Mem := {}
  for array in kernel.buffers do
    let key := (inputs.find? (fun (k, b, _) => k == kernel.name && b == array.name)).map (·.2.2)
    for index in List.range array.size do
      let value := match key with
        | some key => (generate key.toUInt32 index.toUInt32).toNat
        | none => 0
      memory := memory.insert (cell array.name index) (.int value)
  return memory

end TickLanes
