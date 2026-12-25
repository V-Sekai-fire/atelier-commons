/-
 * MapLevels.lean
 *
 * This source file is part of the V-Sekai fork of FoundationDB.
 *
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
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
import MapProcedures

/-!
# Trees as deep as a close goes, and one level deeper

A close gathers what goes with an object one level a round, each class by itself, and the round after the last
allowed one refuses it. The trees here are chains, so a tree of `n` objects has `n` levels. They are closed by the
model at its own limit (`ProcedureEmit`), and by the model and the stock procedures side by side at a small one
(`StockCompare`).
-/
namespace SpatialFabric.Map

/-- `count` physical objects, each under the one before, the first under the object named. -/
def physical_chain (count parent_class parent_index : Nat) : List Physical :=
  (List.range count).map fun place =>
    { (default : Physical) with
      index := place + 1, name := "Link", owner := 1,
      parentClass := if place == 0 then parent_class else classPhysical,
      parentIndex := if place == 0 then parent_index else place }

def celestial_chain (count parent_class parent_index : Nat) : List Celestial :=
  (List.range count).map fun place =>
    { (default : Celestial) with
      index := place + 1, name := "Link", owner := 1,
      parent_class := if place == 0 then parent_class else classCelestial,
      parent_index := if place == 0 then parent_index else place }

def terrestrial_chain (count parent_class parent_index : Nat) : List Terrestrial :=
  (List.range count).map fun place =>
    { (default : Terrestrial) with
      index := place + 1, name := "Link", owner := 1,
      matrix := List.replicate 16 Double.zero, inverse := List.replicate 16 Double.zero,
      parent_class := if place == 0 then parent_class else classTerrestrial,
      parent_index := if place == 0 then parent_index else place }

/-- The stock seed with these many objects of each class. The first of a class is under the last of the class
above it that has any, and under the root when none has. -/
def chained_map (celestials terrestrials physicals : Nat) : Map :=
  let under_celestials := if celestials == 0 then (classRoot, 1) else (classCelestial, celestials)
  let under_terrestrials := if terrestrials == 0 then under_celestials else (classTerrestrial, terrestrials)
  { seed with
    celestials := celestial_chain celestials classRoot 1, next_celestial_index := celestials + 1,
    terrestrials := terrestrial_chain terrestrials under_celestials.1 under_celestials.2,
    next_terrestrial_index := terrestrials + 1,
    physicals := physical_chain physicals under_terrestrials.1 under_terrestrials.2,
    nextPhysicalIndex := physicals + 1 }

structure LevelCase where
  name : String
  map : Map
  action : String
  data : List (String × Json)
  /-- The objects left when it closes; `none` when it is refused. -/
  left : Option Nat

/-- The trees on either side of a limit of `rounds` rounds. -/
def level_cases (rounds : Nat) : List LevelCase :=
  let closing (name : String) (index : Nat) : List (String × Json) :=
    [("twRMRootIx", .ofNat 1), (name, .ofNat index), ("bDeleteAll", .ofNat 1)]
  let physical := ("RMRoot:rmpobject_close", closing "twRMPObjectIx_Close")
  let celestial := ("RMRoot:rmcobject_close", closing "twRMCObjectIx_Close")
  let terrestrial := ("RMRoot:rmtobject_close", closing "twRMTObjectIx_Close")
  let case (name : String) (map : Map) (action : String × (Nat → List (String × Json))) (index : Nat)
      (left : Option Nat) : LevelCase := { name, map, action := action.1, data := action.2 index, left }
  [case "physical objects as deep as a close goes" (chained_map 0 0 rounds) physical 1 (some 0),
   case "physical objects a level deeper" (chained_map 0 0 (rounds + 1)) physical 1 none,
   case "the same, from the second one down" (chained_map 0 0 (rounds + 1)) physical 2 (some 1),
   case "celestial objects a level too deep" (chained_map (rounds + 1) 0 0) celestial 1 none,
   case "terrestrial objects a level too deep" (chained_map 0 (rounds + 1) 0) terrestrial 1 none,
   case "every class as deep as a close goes" (chained_map rounds rounds rounds) celestial 1 (some 0),
   case "every class, with the terrestrial objects a level deeper" (chained_map rounds (rounds + 1) 1) celestial 1 none,
   case "every class, with the physical objects a level deeper" (chained_map 1 1 (rounds + 1)) celestial 1 none]

/-- What is wrong with a case under a variant of the model, if anything. -/
def level_fault (variant : Variant) (case : LevelCase) : Option String :=
  match run variant case.map 1 case.action case.data with
  | none => some s!"{case.name}: the model does not run it"
  | some outcome =>
    let objects := outcome.map.celestials.length + outcome.map.terrestrials.length + outcome.map.physicals.length
    let holds :=
      match case.left with
      | some left => outcome.result == 0 && outcome.events.length == 1 && objects == left
      | none => outcome.acknowledgement == acknowledgementText (-1) [] && outcome.events.isEmpty && outcome.map == case.map
    if holds then none else some s!"{case.name}: answered {outcome.acknowledgement}, with {objects} objects left"

/-- The count with a defect. -/
def planted_levels (rounds : Nat) : List (String × Variant) :=
  [("a close that counts no levels", { close_rounds := 1000000 }),
   ("a close that stops a round early", { close_rounds := rounds - 1 }),
   ("a close that goes a round too far", { close_rounds := rounds + 1 })]

end SpatialFabric.Map
