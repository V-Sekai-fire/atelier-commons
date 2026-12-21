/-
 * VisCheck.lean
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
import TrustLean.MicroC.FuncEval

/-!
# The halo-0 vis-check, specified and proved (the VIS_GATE)

The specification of `fdbserver/netphys/NetphysVisCheck.h`: the area-of-interest correctness property of the one
shared world (CORE.md "What every player sees"; PRD.md section 5). A viewer sees every peer within 50 m by
world-space distance, and keeps a peer it already sees out to 52 m — the 2 m hysteresis band against flicker.
Distance is world-space and crosses layers, so an under-layer peer inside the bubble is seen.

This is the awareness relation of the aura/nimbus model (Benford & Fahlén 1993): the hysteresis band is a
**kinetic-data-structure certificate** (Basch, Guibas & Hershberger 1999) — a peer's membership is certified
stable until it crosses the band. The proofs here are the facts `FLOW_LANES.md` leans on (`decide1`'s fixed-point
cousin is `morton/lean/GarrisonScan.lean`; this is the canonical int64-micrometre, 3D, cross-layer form).

The theorems: `sees_enter` (within 50 m is seen), `sees_far` (beyond 52 m is not), `sees_band` (in the band, seen
iff seen-last — the certificate), `sees_ignores_layer` (cross-layer: the layer never gates). Then the two planted
controls of `vischeck_differential.cpp` are proved to change the answer: hysteresis-off drops a band peer, and
per-layer distance hides an under-layer peer. `vectorHash` reproduces the C differential's 4096-vector FNV-1a and
is pinned to its constant by `native_decide` — the cross-language reconciliation the tool asks for.

The distance core is then given as a **32-bit MicroC function** `visWithin` (Trust-Lean MicroC, `evalFuncS32`):
the ~53-bit squared distance is carried through the 3× precision ladder (per-axis `d < 2^26` split into 13-bit
limbs, squared into a base-`2^26` pair, summed with carry, compared to `lim²`), so the 32-bit evaluator is
bit-exact with the int64 reference — `visWithin_wf`, `visWithin_roundtrip` (it is well-formed, emittable C), and
`visWithin_matches_spec_corpus` (it equals the `Int` spec on every corpus vector). The vis-check's own lower bound
is not here: it is proved upstream in `V-Sekai-fire/contract-spatial-oracle` (`PredictiveBvh/core/LowerBound.lean`).
-/
namespace VisCheck

/-- Halo-0 radii, micrometres (core.json `vis`). -/
def ENTER : Int := 50000000   -- 50 m
def KEEP : Int := 52000000    -- 52 m (2 m hysteresis)

structure Point where
  x : Int
  y : Int
  z : Int
deriving DecidableEq

def absI (a : Int) : Int := if a < 0 then -a else a

/-- `withinUm` of `NetphysVisCheck.h`: each axis within the limit (the overflow-safe early-outs) and the squared
distance within the squared limit. As a `Prop` with a decidable instance, matching the C bytes. -/
def within (a b : Point) (lim : Int) : Prop :=
  absI (a.x - b.x) ≤ lim ∧ absI (a.y - b.y) ≤ lim ∧ absI (a.z - b.z) ≤ lim ∧
    (a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y) + (a.z - b.z) * (a.z - b.z) ≤ lim * lim

instance (a b : Point) (lim : Int) : Decidable (within a b lim) := by unfold within; infer_instance

def withinUm (a b : Point) (lim : Int) : Bool := decide (within a b lim)

structure Peer where
  id : UInt32
  point : Point
  layer : UInt32
  seenLast : Bool

/-- `sees` of `NetphysVisCheck.h`: enter at 50 m; once seen, kept to 52 m under hysteresis; layer gates only when
cross-layer visibility is turned off (the per-layer control). -/
def sees (viewer : Point) (pe : Peer) (viewerLayer : UInt32) (hyst crossLayers : Bool) : Bool :=
  if !crossLayers && pe.layer != viewerLayer then false
  else if withinUm viewer pe.point ENTER then true
  else hyst && pe.seenLast && withinUm viewer pe.point KEEP

/-- The viewer's halo-0 set: the ids it sees, in order. -/
def halo0 (viewer : Point) (viewerLayer : UInt32) (peers : List Peer) (hyst crossLayers : Bool) : List UInt32 :=
  peers.filterMap (fun pe => if sees viewer pe viewerLayer hyst crossLayers then some pe.id else none)

/-! ## The correctness property -/

/-- `within` is monotone in the radius: inside the enter ball implies inside the (larger) keep ball. -/
theorem within_mono (a b : Point) (h : within a b ENTER) : within a b KEEP := by
  obtain ⟨hx, hy, hz, hsq⟩ := h
  refine ⟨?_, ?_, ?_, ?_⟩
  · exact Int.le_trans hx (by decide)
  · exact Int.le_trans hy (by decide)
  · exact Int.le_trans hz (by decide)
  · exact Int.le_trans hsq (by decide)

/-- **Enter.** A peer within 50 m is seen (cross-layer), whatever its seen-last bit. -/
theorem sees_enter (viewer : Point) (pe : Peer) (viewerLayer : UInt32) (hyst : Bool)
    (he : within viewer pe.point ENTER) : sees viewer pe viewerLayer hyst true = true := by
  simp [sees, withinUm, he]

/-- **Leave.** A peer beyond 52 m is not seen (cross-layer), whatever its seen-last bit. -/
theorem sees_far (viewer : Point) (pe : Peer) (viewerLayer : UInt32) (hyst : Bool)
    (hf : ¬ within viewer pe.point KEEP) : sees viewer pe viewerLayer hyst true = false := by
  have hne : ¬ within viewer pe.point ENTER := fun h => hf (within_mono _ _ h)
  simp [sees, withinUm, hne, hf]

/-- **Hysteresis (the certificate).** In the band (past 50 m, within 52 m) the peer is seen iff it was seen last
tick. This is the KDS certificate: membership is stable — no event — until a boundary is crossed. -/
theorem sees_band (viewer : Point) (pe : Peer) (viewerLayer : UInt32)
    (hout : ¬ within viewer pe.point ENTER) (hin : within viewer pe.point KEEP) :
    sees viewer pe viewerLayer true true = pe.seenLast := by
  simp [sees, withinUm, hout, hin]

/-- **Cross-layer.** With cross-layer visibility on, the layer never gates: `sees` does not depend on the
viewer's layer. An under-layer peer inside the bubble is seen. -/
theorem sees_ignores_layer (viewer : Point) (pe : Peer) (l l' : UInt32) (hyst : Bool) :
    sees viewer pe l hyst true = sees viewer pe l' hyst true := by
  simp [sees]

/-! ## Named cases (vischeck_differential.cpp), by decision -/

def peerAtX (um : Int) (layer : UInt32) (seenLast : Bool) : Peer := ⟨1, ⟨um, 0, 0⟩, layer, seenLast⟩
def origin : Point := ⟨0, 0, 0⟩

example : sees origin (peerAtX 49000000 0 false) 0 true true = true := by decide
example : sees origin (peerAtX 50000000 0 false) 0 true true = true := by decide          -- 50 m exactly
example : sees origin (peerAtX 51000000 0 false) 0 true true = false := by decide          -- unseen stays unseen
example : sees origin (peerAtX 51000000 0 true) 0 true true = true := by decide             -- kept (hysteresis)
example : sees origin (peerAtX 52000000 0 true) 0 true true = true := by decide             -- 52 m exactly, kept
example : sees origin (peerAtX 53000000 0 true) 0 true true = false := by decide            -- dropped
example : sees origin (peerAtX 10000000 3 false) 0 true true = true := by decide            -- under-layer, seen

/-! ## The planted controls must change the answer -/

/-- Control: with hysteresis off, a band peer that was seen last flips from seen to unseen. -/
theorem control_hysteresis_off_differs :
    sees origin (peerAtX 51000000 0 true) 0 true true = true ∧
      sees origin (peerAtX 51000000 0 true) 0 false true = false := by decide

/-- Control: with per-layer distance, an under-layer peer inside the bubble flips from seen to hidden. -/
theorem control_per_layer_differs :
    sees origin (peerAtX 10000000 3 false) 0 true true = true ∧
      sees origin (peerAtX 10000000 3 false) 0 true false = false := by decide

/-! ## The quiet-pair fixpoint: a motionless peer raises no event

`scaling_differential.cpp`'s quiet control asserts that a motionless world emits zero steady messages. The
per-pair content: with the peer's position fixed, feeding this tick's membership back as next tick's `seenLast`
reproduces the same membership, so the enter/leave delta is empty and the message count is zero. This is the
kinetic-data-structure certificate of `sees_band` turned into the fixpoint the scaling count rests on. -/

theorem sees_fixpoint (viewer p0 : Point) (id layer vl : UInt32) (s0 : Bool) :
    sees viewer ⟨id, p0, layer, sees viewer ⟨id, p0, layer, s0⟩ vl true true⟩ vl true true
      = sees viewer ⟨id, p0, layer, s0⟩ vl true true := by
  by_cases he : within viewer p0 ENTER
  · simp [sees, withinUm, he]
  · by_cases hk : within viewer p0 KEEP
    · simp [sees, withinUm, he, hk]
    · simp [sees, withinUm, he, hk]

/-! ## Cross-language reconciliation: the 4096-vector hash

Reproduces `vischeck_differential.cpp`'s seeded stream (Knuth MMIX 64-bit LCG), its peers (one to five at ±60 m on
random layers with random seen-last bits), `halo0`, and the FNV-1a fold, then pins the result to the C constant.
A match means the Lean spec and the C check agree on who-sees-whom across 4096 vectors. -/

def P64 : UInt64 := 1099511628211
def spread (v range : UInt64) : Int := Int.ofNat (v % range).toNat - Int.ofNat (range / 2).toNat
def fold (h b : UInt64) : UInt64 := (h ^^^ (b &&& 0xff)) * P64

def vectorHash (hyst crossLayers : Bool) : UInt64 := Id.run do
  let mut s : UInt64 := 1
  let mut hash : UInt64 := 14695981039346656037
  for _ in [0:4096] do
    s := s * 6364136223846793005 + 1442695040888963407
    let viewerLayer : UInt32 := UInt32.ofNat ((s >>> 16) % 4).toNat
    s := s * 6364136223846793005 + 1442695040888963407
    let count : Nat := ((s >>> 16) % 5).toNat + 1
    let mut seen : List UInt32 := []
    for peer in [0:count] do
      s := s * 6364136223846793005 + 1442695040888963407
      let x := spread (s >>> 16) 120000000
      s := s * 6364136223846793005 + 1442695040888963407
      let y := spread (s >>> 16) 120000000
      s := s * 6364136223846793005 + 1442695040888963407
      let z := spread (s >>> 16) 120000000
      s := s * 6364136223846793005 + 1442695040888963407
      let layer : UInt32 := UInt32.ofNat ((s >>> 16) % 4).toNat
      s := s * 6364136223846793005 + 1442695040888963407
      let seenLast : Bool := ((s >>> 16) % 2) == 1
      let id : UInt32 := UInt32.ofNat (peer + 1)
      if sees origin ⟨id, ⟨x, y, z⟩, layer, seenLast⟩ viewerLayer hyst crossLayers then
        seen := seen ++ [id]
    hash := fold hash (UInt64.ofNat seen.length)
    for id in seen do
      for b in [0:4] do
        hash := fold hash (id.toUInt64 >>> (UInt64.ofNat (8 * b)))
  return hash

/-- The C differential's `VISCHECK_VECTOR_HASH`. The Lean spec reproduces it exactly. -/
def VISCHECK_VECTOR_HASH : UInt64 := 15741601225996403194

theorem vectorHash_matches_C : vectorHash true true = VISCHECK_VECTOR_HASH := by native_decide

/-- The controls change the hash, as the C differential asserts. -/
theorem vectorHash_hysteresis_off_differs : vectorHash false true ≠ VISCHECK_VECTOR_HASH := by native_decide
theorem vectorHash_per_layer_differs : vectorHash true false ≠ VISCHECK_VECTOR_HASH := by native_decide

/-! ## Cross-language reconciliation: the scaling fold

`scaling_differential.cpp` steps a canonical N=64 world (the same Knuth LCG, integer velocities with edge
reflection) for 8 ticks and folds each tick's per-viewer halo0 sizes into one FNV-1a constant. Reproducing it from
the spec and pinning it to the C constant means Lean and the C differential agree on who-sees-whom across a moving,
multi-tick world, not only the single snapshot `vectorHash` checks. The fold folds sizes only (no ids), matching
the C tool, so it is integer-only and identical on every machine. -/

/-- `fixedDensitySide(64)` of the C tool: `round(sqrt(64 / 1e-3) * 1e6)`, the IEEE-`sqrt` side in micrometres. -/
def SCALING_SIDE : Int := 252982213
def SCALING_VMAX : Int := 500000

/-- One draw of the shared LCG in `[0, range)`, returning the advanced state and the value, as the C tool's
`SeededStream::inRange`. -/
def scalingDraw (s range : UInt64) : UInt64 × Int :=
  let s := s * 6364136223846793005 + 1442695040888963407
  (s, Int.ofNat ((s >>> 16) % range).toNat)

/-- `reflect` of the C tool: a position past an edge folds back and flips its velocity. -/
def scalingReflect (pos vel side : Int) : Int × Int :=
  if pos < 0 then (-pos, -vel)
  else if side ≤ pos then (2 * side - pos - 1, -vel)
  else (pos, vel)

def scalingFold : UInt64 := Id.run do
  let n : Nat := 64
  let side := SCALING_SIDE
  let mut s : UInt64 := 0x5ca11 ^^^ 64
  let mut px : Array Int := Array.mkArray n 0
  let mut py : Array Int := Array.mkArray n 0
  let mut vx : Array Int := Array.mkArray n 0
  let mut vy : Array Int := Array.mkArray n 0
  for i in [0:n] do
    let (s1, drawVx) := scalingDraw s 1000001
    let (s2, drawVy) := scalingDraw s1 1000001
    let (s3, x) := scalingDraw s2 (UInt64.ofNat side.toNat)
    let (s4, y) := scalingDraw s3 (UInt64.ofNat side.toNat)
    s := s4
    px := px.set! i x
    py := py.set! i y
    vx := vx.set! i (drawVx - SCALING_VMAX)
    vy := vy.set! i (drawVy - SCALING_VMAX)
  let mut seenPrev : Array (Array Bool) := Array.mkArray n (Array.mkArray n false)
  let mut hash : UInt64 := 14695981039346656037
  for tick in [0:8] do
    if tick > 0 then
      for i in [0:n] do
        let (nx, nvx) := scalingReflect (px.get! i + vx.get! i) (vx.get! i) side
        let (ny, nvy) := scalingReflect (py.get! i + vy.get! i) (vy.get! i) side
        px := px.set! i nx; vx := vx.set! i nvx
        py := py.set! i ny; vy := vy.set! i nvy
    let mut newSeen : Array (Array Bool) := Array.mkArray n (Array.mkArray n false)
    for viewer in [0:n] do
      let viewerPoint : Point := ⟨px.get! viewer, py.get! viewer, 0⟩
      let prevRow := seenPrev.get! viewer
      let mut row : Array Bool := Array.mkArray n false
      let mut seenCount : Nat := 0
      for candidate in [0:n] do
        if candidate ≠ viewer then
          let peer : Peer := ⟨UInt32.ofNat candidate, ⟨px.get! candidate, py.get! candidate, 0⟩, 0, prevRow.get! candidate⟩
          if sees viewerPoint peer 0 true true then
            row := row.set! candidate true
            seenCount := seenCount + 1
      newSeen := newSeen.set! viewer row
      hash := (hash ^^^ ((UInt64.ofNat seenCount) &&& 0xff)) * 1099511628211
    seenPrev := newSeen
  return hash

/-- The C differential's `SCALING_FOLD`. The Lean spec reproduces it exactly. -/
def SCALING_FOLD : UInt64 := 4314917571088352825

theorem scalingFold_matches_C : scalingFold = SCALING_FOLD := by native_decide

/-! ## The within-check as a 32-bit MicroC function (the precision ladder)

`NetphysVisCheck.h`'s `withinUm` needs a ~53-bit squared distance (52 m = 5.2e7 µm, squared ≈ 2.7e15), but
Trust-Lean `MicroCFunc` evaluates in 32-bit (`evalFuncS32`). The 3× precision-ladder trick keeps it exact: each
per-axis difference is `< 2^26`, so `d² = u²·2^26 + 2uw·2^13 + w²` (with `d = u·2^13 + w`, `u,w < 2^13`) is carried
as a base-`2^26` pair `(hi, lo)` whose limbs all fit a 32-bit word. The three axes' pairs are summed with carry
and compared to `lim²`'s pair. `visWithin(dx, dy, dz, lim)` returns 1 iff each axis is `≤ lim` and
`dx²+dy²+dz² ≤ lim²` — the emittable C of the halo-0 distance test, bit-exact with the int64 reference. -/

open TrustLean

private def vv (s : String) : MicroCExpr := .varRef s
private def kk (n : UInt32) : MicroCExpr := .litU32 n
private def bin (op : MicroCBinOp) (a b : MicroCExpr) : MicroCExpr := .binOp op a b
/-- `a ≤ b`, as `¬ (b < a)`. -/
private def leq (a b : MicroCExpr) : MicroCExpr := .unaryOp .lnot (bin .ltOp b a)
private def seqs : List MicroCStmt → MicroCStmt
  | [] => .skip
  | [s] => s
  | s :: rest => .seq s (seqs rest)

/-- The base of the limb pair: `2^26`. A per-axis difference below `2^26` has its square fit this base in two
limbs; the axis guard (`> lim` reject) guarantees the inputs stay below it for `lim ≤ KEEP`. -/
private def BASE : UInt32 := 67108864  -- 2^26

/-- Square `d` into the base-`2^26` pair `(hi, lo)`, `lo < 2^26`. Scratch: `u`, `w`, `m`. -/
private def sqInto (hi lo d : String) : List MicroCStmt :=
  [ .assign "u" (bin .bshr (vv d) (kk 13)),
    .assign "w" (bin .band (vv d) (kk 8191)),
    .assign "m" (bin .mul (kk 2) (bin .mul (vv "u") (vv "w"))),
    .assign lo (bin .add (bin .bshl (bin .band (vv "m") (kk 8191)) (kk 13)) (bin .mul (vv "w") (vv "w"))),
    .assign hi (bin .add (bin .mul (vv "u") (vv "u")) (bin .bshr (vv "m") (kk 13))),
    .ite (leq (kk BASE) (vv lo))
      (seqs [ .assign hi (bin .add (vv hi) (kk 1)), .assign lo (bin .sub (vv lo) (kk BASE)) ])
      .skip ]

/-- `visWithin(dx, dy, dz, lim)`: 1 iff each axis `≤ lim` and `dx²+dy²+dz² ≤ lim²`, all in 32-bit via the ladder. -/
def visWithin : MicroCFunc where
  name := "vis_within"
  ret := .u32
  params := [("dx", .u32), ("dy", .u32), ("dz", .u32), ("lim", .u32)]
  locals := [("u", .u32), ("w", .u32), ("m", .u32),
    ("hX", .u32), ("lX", .u32), ("hY", .u32), ("lY", .u32), ("hZ", .u32), ("lZ", .u32),
    ("hL", .u32), ("lL", .u32), ("lo", .u32), ("hi", .u32), ("ok", .u32)]
  body := seqs (
    sqInto "hX" "lX" "dx" ++ sqInto "hY" "lY" "dy" ++ sqInto "hZ" "lZ" "dz" ++ sqInto "hL" "lL" "lim" ++
    [ .assign "lo" (bin .add (bin .add (vv "lX") (vv "lY")) (vv "lZ")),
      .assign "hi" (bin .add (bin .add (vv "hX") (vv "hY")) (vv "hZ")),
      .while_ (leq (kk BASE) (vv "lo"))
        (seqs [ .assign "lo" (bin .sub (vv "lo") (kk BASE)), .assign "hi" (bin .add (vv "hi") (kk 1)) ]),
      .assign "ok" (kk 0),
      .ite (bin .land (bin .land (leq (vv "dx") (vv "lim")) (leq (vv "dy") (vv "lim"))) (leq (vv "dz") (vv "lim")))
        (.ite (bin .lor (bin .ltOp (vv "hi") (vv "hL"))
                (bin .land (bin .eqOp (vv "hi") (vv "hL")) (leq (vv "lo") (vv "lL"))))
          (.assign "ok" (kk 1)) .skip)
        .skip,
      .return_ (some (vv "ok")) ])

theorem visWithin_wf : WFFunc visWithin := by decide

theorem visWithin_roundtrip : parseMicroCFunc (microCFuncToString visWithin) = some visWithin :=
  master_func_roundtrip visWithin visWithin_wf

/-- Evaluate the MicroC `visWithin` on 32-bit word arguments, returning its 0/1 result. -/
def visWithinEval (dx dy dz lim : UInt32) : Option UInt32 :=
  match evalFuncS32 100000 visWithin [.val (.w dx), .val (.w dy), .val (.w dz), .val (.w lim)] with
  | some (.w r, _) => some r
  | _ => none

/-- Validate the MicroC ladder against the `Int` spec `within` over the differential's 4096-vector corpus (origin
viewer, per-axis `|coord|`, at both the enter and keep radii): the ladder's 0/1 answer equals `decide (within …)`
on every peer. The corpus stays within ±60 m, so each `|coord| < 2^26` and `lim ≤ 2^26` — the ladder's domain. -/
def ladderAgreesCorpus : Bool := Id.run do
  let mut s : UInt64 := 1
  let mut okAll : Bool := true
  for _ in [0:4096] do
    s := s * 6364136223846793005 + 1442695040888963407          -- viewerLayer (unused here)
    s := s * 6364136223846793005 + 1442695040888963407          -- count
    let count : Nat := ((s >>> 16) % 5).toNat + 1
    for _ in [0:count] do
      s := s * 6364136223846793005 + 1442695040888963407
      let x := spread (s >>> 16) 120000000
      s := s * 6364136223846793005 + 1442695040888963407
      let y := spread (s >>> 16) 120000000
      s := s * 6364136223846793005 + 1442695040888963407
      let z := spread (s >>> 16) 120000000
      s := s * 6364136223846793005 + 1442695040888963407          -- layer (unused here)
      s := s * 6364136223846793005 + 1442695040888963407          -- seenLast (unused here)
      let dxU : UInt32 := UInt32.ofNat (absI x).toNat
      let dyU : UInt32 := UInt32.ofNat (absI y).toNat
      let dzU : UInt32 := UInt32.ofNat (absI z).toNat
      let p : Point := ⟨x, y, z⟩
      for lp in [(ENTER, (50000000 : UInt32)), (KEEP, (52000000 : UInt32))] do
        let want : UInt32 := if within origin p lp.1 then 1 else 0
        match visWithinEval dxU dyU dzU lp.2 with
        | some r => if r != want then okAll := false
        | none => okAll := false
  return okAll

/-- **The MicroC ladder is bit-exact with the `Int` within-check** across all 4096 corpus vectors (both radii).
This is the house-style validation (cf. `morton/lean/ScanVectors.lean`): the 32-bit limb arithmetic reproduces the
int64 reference exactly, so `visWithin` is a correct, emittable MicroC form of the halo-0 distance test. -/
theorem visWithin_matches_spec_corpus : ladderAgreesCorpus = true := by native_decide

end VisCheck
