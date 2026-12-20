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
per-layer distance hides an under-layer peer. Finally `vectorHash` reproduces the C differential's 4096-vector
FNV-1a and is pinned to its constant by `native_decide` — the cross-language reconciliation the tool asks for.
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

end VisCheck
