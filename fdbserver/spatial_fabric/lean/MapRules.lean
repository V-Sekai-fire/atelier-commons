/-
 * MapRules.lean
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
import LogicLanguage

/-!
# The map's rules

What the stock map database decides in stored procedures, written once in the logic language. The rows the
cluster holds and the C++ header the host seeds them from are printed from this file; nothing else writes a
rule.

Each type rule follows `call_RM{C,T,P}Object_Validate_Type.sql` (MetaversalCorp/MSF_Map_Db at 2bbea1a0,
Apache-2.0) and carries that procedure's own message as the constant in its head, so several broken rules come
back as several answers.

Numbers are fixed-width decimal text: a class in three digits in a fact (`"071"`), a type in three, an index
in twenty. An object is named `<class>:<index>`, as `73:00000000000000000005`.
-/
namespace SpatialFabric.MapRules
open SpatialFabric.Logic

def messageTypeBelowParent := "Type_bType must be greater than or equal to its parent's Type_bType"
def messageSubtypeNotGreater := "Type_bSubtype must be greater than its parent's Type_bType"
def messageParentNotSurface := "Parent's Type_bType must be equal to SURFACE when its parent's class is RMCOBJECT"
def messageParentNotParcel := "Parent's Type_bType must be equal to PARCEL when its parent's class is RMTOBJECT"

/-- The two types a bridge names, as version-003 numbers them (MSF_Map_Db at 8fd13614:
`MVO_RMCOBJECT_TYPE_SURFACE` and `MVO_RMTOBJECT_TYPE_PARCEL`). -/
def typeSurface := 20
def typeParcel := 11

def objectName (objectClass index : Nat) : String := padded objectClass 2 ++ ":" ++ padded index 20

def v (index : Nat) : Term := .var index
def c (text : String) : Term := .const text
def lit (predicate : String) (arguments : List Term) : Literal := { predicate, arguments }

/-- `msf_may_write(Persona, "yes")`: the stock `Admin` table, as a rule so that the right is a rule's to give. -/
def mayWrite : Rule :=
  { head := lit "msf_may_write" [v 0, c "yes"], body := [lit "msf_admin" [v 0, c "yes"]] }

/- `msf_type_violation(ParentClass, Parent, ChildClass, Type, Subtype, Message)`. Every argument but the last
is asked bound: the type and subtype are the ones proposed, which are not stored yet.
Variables: 0 parent, 1 type, 2 subtype, 3 the parent's type, 4 the parent's subtype. -/

/-- A celestial under a celestial, and a terrestrial under a terrestrial, may not rank above its parent. -/
def typeOrder (sameClass : String) : List Rule :=
  [{ head := lit "msf_type_violation" [c sameClass, v 0, c sameClass, v 1, v 2, c messageTypeBelowParent],
     body := [lit "msf_type" [v 0, v 3], lit "lt" [v 1, v 3]] },
   { head := lit "msf_type_violation" [c sameClass, v 0, c sameClass, v 1, v 2, c messageSubtypeNotGreater],
     body := [lit "msf_type" [v 0, v 1], lit "msf_subtype" [v 0, v 4], lit "le" [v 2, v 4]] }]

/-- The two bridges between classes: land sits only on a surface, a thing only on a parcel. -/
def bridge (parentClass childClass : String) (bridgeType : Nat) (message : String) : Rule :=
  { head := lit "msf_type_violation" [c parentClass, v 0, c childClass, v 1, v 2, c message],
    body := [lit "msf_type" [v 0, v 3], lit "ne" [v 3, c (padded bridgeType 3)]] }

/-- `msf_lists(Parent, ChildClass)`: which class of child a read of Parent returns. -/
def lists : List Rule :=
  ["071", "072", "073"].map (fun childClass =>
    { head := lit "msf_lists" [v 0, c childClass], body := [lit "msf_class" [v 0, c "070"]] }) ++
  [("071", typeSurface, "072"), ("072", typeParcel, "073")].flatMap (fun (parentClass, bridgeType, across) =>
    [{ head := lit "msf_lists" [v 0, c across],
       body := [lit "msf_class" [v 0, c parentClass], lit "msf_type" [v 0, c (padded bridgeType 3)]] },
     { head := lit "msf_lists" [v 0, c parentClass],
       body := [lit "msf_class" [v 0, c parentClass], lit "msf_type" [v 0, v 3],
                lit "ne" [v 3, c (padded bridgeType 3)]] }]) ++
  [{ head := lit "msf_lists" [v 0, c "073"], body := [lit "msf_class" [v 0, c "073"]] }]

/-- `msf_descendant(Ancestor, Object)`, right-recursive: the fact is asked first, with the ancestor bound, so
each level is one index scan. Variables: 0 ancestor, 1 object, 2 the object between. -/
def descendant : List Rule :=
  [{ head := lit "msf_descendant" [v 0, v 1], body := [lit "msf_parent" [v 1, v 0]] },
   { head := lit "msf_descendant" [v 0, v 1], body := [lit "msf_parent" [v 2, v 0], lit "msf_descendant" [v 2, v 1]] }]

/-- `directory_open(Zone, Now, Address)`: where a zone is joined, while whoever holds it says so. Asked with the
zone and the time bound. Variables: 0 zone, 1 now, 2 address, 3 the time the announcement holds until. -/
def directoryOpen : Rule :=
  { head := lit "directory_open" [v 0, v 1, v 2],
    body := [lit "directory_until" [v 0, v 3], lit "lt" [v 1, v 3], lit "directory_at" [v 0, v 2]] }

/-- `inventory_may(Account, Entry, Act)`: an entry of an inventory is read, and taken out, by the account it is
on. Variables: 0 account, 1 entry. -/
def inventoryMay : List Rule :=
  ["read", "take"].map fun act =>
    { head := lit "inventory_may" [v 0, v 1, c act], body := [lit "inventory_owner" [v 1, v 0]] }

/-- Every rule of the map, in the order their ids are given. -/
def rules : List Rule :=
  [mayWrite] ++ typeOrder "071" ++ typeOrder "072" ++
  [bridge "071" "072" typeSurface messageParentNotSurface, bridge "072" "073" typeParcel messageParentNotParcel] ++
  lists ++ descendant ++ [directoryOpen] ++ inventoryMay

/-- Which class may sit under which. Root takes all three; a thing takes only things. -/
def mayContain : List Fact :=
  [("070", "071"), ("070", "072"), ("070", "073"), ("071", "071"), ("071", "072"), ("072", "072"), ("072", "073"),
   ("073", "073")].map fun (parentClass, childClass) =>
    { relation := "msf_may_contain", first := parentClass, second := childClass }

/-- The facts one object contributes. A root has no parent and no type. -/
def objectFacts (objectClass index : Nat) (parent : Option (Nat × Nat)) (type subtype : Nat) : List Fact :=
  let name := objectName objectClass index
  [{ relation := "msf_class", first := name, second := padded objectClass 3 }] ++
  match parent with
  | none => []
  | some (parentClass, parentIndex) =>
    [{ relation := "msf_parent", first := name, second := objectName parentClass parentIndex },
     { relation := "msf_type", first := name, second := padded type 3 },
     { relation := "msf_subtype", first := name, second := padded subtype 3 }]

/-! ## A world small enough to check on paper

    root R1
    +- celestial C1  type 12 (Planet)
       +- celestial C2  type 20 (Surface)
          +- terrestrial T1  type 3 (Land)
             +- terrestrial T2  type 11 (Parcel)
                +- physical P1
                   +- physical P2
-/

/-- Zone 7777 is announced until time 2000, and zone 7778 was until time 1000. -/
def directoryFacts : List Fact :=
  [("7777", "gate.test:4433", 2000), ("7778", "late.test:4433", 1000)].flatMap fun (zone, address, holdsUntil) =>
    [{ relation := "directory_at", first := zone, second := address },
     { relation := "directory_until", first := zone, second := padded holdsUntil 20 }]

def worldFacts : List Fact :=
  mayContain ++ objectFacts 70 1 none 0 0 ++ objectFacts 71 1 (some (70, 1)) 12 0 ++
  objectFacts 71 2 (some (71, 1)) typeSurface 0 ++ objectFacts 72 1 (some (71, 2)) 3 0 ++
  objectFacts 72 2 (some (72, 1)) typeParcel 0 ++ objectFacts 73 1 (some (72, 2)) 1 0 ++
  objectFacts 73 2 (some (73, 1)) 2 0 ++ [{ relation := "msf_admin", first := padded 1 20, second := "yes" }] ++
  directoryFacts ++ [{ relation := "inventory_owner", first := "chair", second := "ada" }]

def world : Program := { rules := rules, facts := worldFacts }

/-- The same world with a chain of forty things under thing 100: deeper than the depth bound. -/
def deepWorld : Program :=
  { world with facts := worldFacts ++ (List.range 40).flatMap fun step =>
      objectFacts 73 (101 + step) (some (73, 100 + step)) 0 0 }

end SpatialFabric.MapRules
