/-
 * MapProcedures.lean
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
import MapObjects

/-!
# The stock procedures, the physical and the celestial slice

Each Socket.IO action as a function from the map, the session's persona and the request's members to the new
map, the acknowledgement and the events. Written from `design/stock/physical.md`, `celestial.md`, `root.md`,
`search.md` and `service.md`; nothing else is a source of behaviour.

Modelled: the eleven `RMPObject:*` actions, the twenty `RMCObject:*` actions, `RMRoot:update`, `:name`,
`:owner`, `:rmpobject_open`, `:rmpobject_close`, `:rmcobject_open`, `:rmcobject_close`, and `subscribe` and
`unsubscribe` as far as the database is concerned.

A terrestrial object is in the map only as `RMCObject:rmtobject_open` makes one under a surface. No
`RMTObject:*` action is modelled, and `RMRoot:rmtobject_open` is not, so no terrestrial object has a
terrestrial parent or a root for a parent. Two things the model does not answer, and says so by giving no
outcome: `RMCObject:rmtobject_open` with cylindrical or geographic coordinates once it is validated, because
its matrix needs a sine and a cosine, which `MapNumbers` does not have; and `subscribe` to a terrestrial object
that is there.

An action is one transaction: an answer other than success leaves the map as it was.

## Where a rule of `design/stock/README.md` decided

| Rule | What the model does | Where |
| --- | --- | --- |
| 1 | `RMPObject:owner` succeeds: owner stored, log row, no event, counter unmoved | `physical.md` 6.5, 8 B1 |
| 1 | `RMRoot:owner` the same | `root.md` 6.3, 9 B1 and B2 |
| 1, 6 | A string is stored as sent: no doubled apostrophe, no added backslash, nothing removed | `physical.md` 8 B2; `service.md` 8 V5 |
| 1 | A re-parent that cannot advance a parent's counter answers one error row and -2 | `physical.md` 8 B3 |
| 1 | `subscribe` to a class outside 70 to 73 answers `{"nResult":-1}` | `service.md` 8 V2 |
| 1, 5 | `unsubscribe` is acknowledged | `service.md` 8 V1 |
| 1 | The `~prefix:` resource name is measured in characters | `root.md` 3.11, 9 D2 |
| 2 | A root shows parent class 0, index 0, where the seed row holds 52 and 1 | `root.md` 11.3 item 1 |
| 2, 7 | Numbers and spacing are JavaScript's, where the database writes `1.5e+2` and spaces | `physical.md` 11.2 D6 |
| 3 | A close through an object that is not the parent succeeds, with the event on the object named | `physical.md` 6.8, 8 U1 |
| 3 | A re-parent under the object itself or its descendant succeeds | `physical.md` 6.9, 8 U2 |
| 4 | Type order under a physical parent, no children under an attachment point, type ranges: not enforced | `physical.md` 11.2 D1, D2; `root.md` 11.3 items 14, 15 |
| 1 | `RMCObject:owner` succeeds as the other two owner changes do | `celestial.md` 4.5, 6 C4 |
| 1 | `RMCObject:search` searches a known object, answers 0 or -2, and finds only what is under the object | `celestial.md` 4.3, 6 C1 to C3; `search.md` 7 |
| 1 | A terrestrial object's stored transform is read from its matrix as it is, with no two cells exchanged | `root.md` 5.5, 9 B4 |
| 3 | A close through an object that is not the parent, or of the object the action names itself, succeeds | `celestial.md` 4.16, 8 item 6 |
| 3 | A colour that is exactly a half rounds to the even whole number, as the stock engine does | `celestial.md` 2.2, 8 item 2 |
| 4 | A celestial type from 0 to 20: not enforced | `celestial.md` 9.3 item 11 |

Rule 2 was not applied where the vendor's pages disagree among themselves and the stock files settle on the
code: the `twEventIz` an event carries is the counter before the increment (`physical.md` 11.2 D3), event names
and error numbers are the code's (D4, D5), and a close queues one event (`root.md` 11.3 item 4). Nor was it
applied to the search's order: the vendor's page ranks by a distance that neither it nor the code says how to
work, and the code's own note says it is still to come, so the order is the code's, by type and then by name,
and the types found end at 18 as the code has it (`celestial.md` 9.3 items 1 and 2; `search.md` 5 S7).
-/
namespace SpatialFabric.Map

/-- The switches a planted control turns. `stock` is the model; any other value is a deliberate defect. -/
structure Variant where
  checksRights : Bool := true
  refusesCloseOfNonEmpty : Bool := true
  advancesCounter : Bool := true
  eventCarriesAdvancedCounter : Bool := false
  openFlags : Nat := eventFlagsOpen
  childFlags : Nat := flagsPartial
  unknownSuffix : String := " is unknown"
  ownerChangeQueuesEvent : Bool := false
  ownerChangeFailsAtPush : Bool := false
  queuesCloseEvent : Bool := true
  doublesApostrophes : Bool := false
  reparentOpensBeforeClosing : Bool := false
  deletesDescendants : Bool := true
  accumulatesErrors : Bool := true
  celestial_text : CelestialTextDefect := {}
  surface_lists_terrestrial_children : Bool := true
  search_descendants_only : Bool := true
  search_type_ceiling : Nat := celestial_type_satellite
  celestial_info_result : Int := -2
  refuses_negative_bound : Bool := true
  refuses_empty_name : Bool := false
  resource_event_follows_subtype : Bool := true
  properties_rounded_to_single : Bool := true
  properties_keep_orbit_axis : Bool := true
  leaving_orbit_resets_axis : Bool := true
  orbit_axis_stored_single : Bool := true
  precession_requires_body : Bool := true
  rotation_requires_unit_length : Bool := false
  refuses_negative_scale : Bool := false
  celestial_type_refused : Bool := true
  checks_placement_on_open : Bool := true
  checks_parent_type_on_open : Bool := true
  close_counts_terrestrial_children : Bool := true
  terrestrial_requires_surface : Bool := true
  terrestrial_transform_rewritten : Bool := true
  terrestrial_matrix_exchanges_cells : Bool := false
  terrestrial_close_event_type : String := "RMTOBJECT_CLOSE"

def stock : Variant := {}

/-- What an action gives back. `recover` is the payload `subscribe` pushes before it acknowledges. -/
structure Outcome where
  map : Map
  result : Int
  acknowledgement : String
  events : List String
  recover : Option String := none

/-! ## From the request to the procedure's parameters -/

/-- The type of a procedure's parameter. -/
inductive Kind where
  | bigInteger
  | smallInteger
  | tinyInteger
  | double
  | single
  | text (limit : Nat)

inductive Value where
  | null
  | integer (value : Int)
  | real (value : Double)
  | text (value : String)

/-- A request read by `JSON.parse` keeps the last of two members with one name. -/
def lastMember (data : List (String × Json)) (name : String) : Option Json :=
  (data.reverse.find? (·.1 == name)).map (·.2)

def integerWithin (low high : Int) (number : Double) : Option Value :=
  -- 5, 5.0 and 5e0 are one integer; anything else rounds as MySQL assigns a number to an integer parameter.
  let rounded := if number.isSafeInteger then number.value.num else number.rounded
  if low ≤ rounded ∧ rounded ≤ high then some (.integer rounded) else none

def convertNumber (kind : Kind) (number : Double) : Option Value :=
  match kind with
  | .bigInteger => integerWithin (-9223372036854775808) 9223372036854775807 number
  | .smallInteger => integerWithin (-32768) 32767 number
  | .tinyInteger => integerWithin 0 255 number
  | .double => some (.real number)
  | .single => number.to_single.map .real
  | .text limit => if number.toJavaScript.length ≤ limit then some (.text number.toJavaScript) else none

/-- One member as one parameter. `none` is a call that is not made or that the database refuses before the
procedure runs; both are answered -1 with no result set, so they are not told apart. A number, a string and
`null` are accepted; a missing member, a boolean, an array and an object are not. A number too large for a
single is refused by the database. -/
def convert (variant : Variant) (kind : Kind) : Json → Option Value
  | .null => some .null
  | .number number =>
    match kind with
    | .single => if variant.properties_rounded_to_single then convertNumber kind number else some (.real number)
    | _ => convertNumber kind number
  | .string text =>
    match kind with
    | .text limit =>
      let stored := if variant.doublesApostrophes then text.replace "'" "''" else text
      if stored.length ≤ limit then some (.text stored) else none
    | _ => (Double.ofDecimal text).bind (convertNumber kind)
  | _ => none

/-- The parameters of one call, by name, or `none` when the answer is -1. -/
def call (variant : Variant) (data : List (String × Json)) (signature : List (String × Kind)) :
    Option (List (String × Value)) :=
  signature.mapM fun (name, kind) => ((lastMember data name).bind (convert variant kind)).map fun value => (name, value)

/-- A parameter's value, `none` for NULL. -/
def integerOf (values : List (String × Value)) (name : String) : Option Int :=
  match values.lookup name with
  | some (.integer value) => some value
  | _ => none

def realOf (values : List (String × Value)) (name : String) : Option Double :=
  match values.lookup name with
  | some (.real value) => some value
  | _ => none

def textOf (values : List (String × Value)) (name : String) : Option String :=
  match values.lookup name with
  | some (.text value) => some value
  | _ => none

/-! ## Answers -/

abbrev Failure := Int × String

def notRun (map : Map) : Outcome :=
  { map, result := -1, acknowledgement := acknowledgementText (-1) [], events := [] }

/-- The procedure ran and reported errors: nothing is kept. -/
def refused (variant : Variant) (map : Map) (failures : List Failure) : Outcome :=
  let reported := if variant.accumulatesErrors then failures else failures.take 1
  let result : Int := -1 - reported.length
  { map, result, acknowledgement := acknowledgementText result [reported.map fun (code, message) => .error code message],
    events := [] }

def answered (map : Map) (sets : List (List Row)) (events : List Event) : Outcome :=
  { map, result := 0, acknowledgement := acknowledgementText 0 sets, events := events.map Event.text }

/-! ## Shared steps -/

def Map.changeRoot (map : Map) (index : Nat) (change : Root → Root) : Map :=
  { map with roots := map.roots.map fun root => if root.index == index then change root else root }

def Map.changePhysical (map : Map) (index : Nat) (change : Physical → Physical) : Map :=
  { map with physicals := map.physicals.map fun object => if object.index == index then change object else object }

def Map.change_celestial (map : Map) (index : Nat) (change : Celestial → Celestial) : Map :=
  { map with celestials := map.celestials.map fun object => if object.index == index then change object else object }

def Map.change_terrestrial (map : Map) (index : Nat) (change : Terrestrial → Terrestrial) : Map :=
  { map with
    terrestrials := map.terrestrials.map fun object => if object.index == index then change object else object }

def Map.counter (map : Map) (objectClass index : Nat) : Option Nat :=
  if objectClass == classRoot then (map.root? index).map (·.eventCounter)
  else if objectClass == classCelestial then (map.celestial? index).map (·.event_counter)
  else if objectClass == classTerrestrial then (map.terrestrial? index).map (·.event_counter)
  else if objectClass == classPhysical then (map.physical? index).map (·.eventCounter)
  else none

def Map.logged (map : Map) (objectClass operation : Nat) (persona index : Int) : Map :=
  if objectClass == classRoot then { map with rootLog := map.rootLog ++ [{ operation, persona, index }] }
  else if objectClass == classCelestial then
    { map with celestial_log := map.celestial_log ++ [{ operation, persona, index }] }
  else { map with physicalLog := map.physicalLog ++ [{ operation, persona, index }] }

/-- `call_<Class>_Event`: the counter an event carries is the one read before the increment. `none` when the
object is not there. -/
def advance (variant : Variant) (map : Map) (objectClass index : Nat) : Option (Nat × Map) :=
  (map.counter objectClass index).map fun counter =>
    let step := if variant.advancesCounter then 1 else 0
    let carried := if variant.eventCarriesAdvancedCounter then counter + 1 else counter
    (carried,
      if objectClass == classRoot then
        map.changeRoot index fun root => { root with eventCounter := root.eventCounter + step }
      else if objectClass == classCelestial then
        map.change_celestial index fun object => { object with event_counter := object.event_counter + step }
      else if objectClass == classTerrestrial then
        map.change_terrestrial index fun object => { object with event_counter := object.event_counter + step }
      else map.changePhysical index fun object => { object with eventCounter := object.eventCounter + step })

/-- `call_<Class>_Validate`: the first of four checks that fails. -/
def writerFailure (variant : Variant) (map : Map) (persona index : Int) (objectClass : Nat) (parameter : String) :
    Option Failure :=
  let found :=
    if objectClass == classRoot then (map.root? index).isSome
    else if objectClass == classCelestial then (map.celestial? index).isSome
    else (map.physical? index).isSome
  if persona ≤ 0 then some (1, "twRPersonaIx is invalid")
  else if index ≤ 0 then some (2, parameter ++ " is invalid")
  else if !found then some (3, parameter ++ variant.unknownSuffix)
  else if variant.checksRights && !map.administrators.contains persona then some (4, "Invalid rights")
  else none

/-- One error row when the condition holds. -/
def failing (condition : Bool) (code : Int) (message : String) : List Failure :=
  if condition then [(code, message)] else []

/-- The two checks of a read. Both can fire; a persona of 0 reads. -/
def readFailures (persona index : Int) (noun : String) : List Failure :=
  failing (persona < 0) 1 "Session is invalid" ++ failing (index ≤ 0) 2 (noun ++ " is invalid")

/-! ## The attribute validators. Every error is number 21, and errors accumulate. -/

def nameFailures (parameter : String) (name : Option String) : List Failure :=
  if name.isNone then [(21, parameter ++ " is NULL")] else []

def ownerFailures (owner : Option Int) : List Failure :=
  match owner with
  | none => [(21, "Owner_twRPersonaIx is NULL")]
  | some value => if value < 1 ∨ value > 281474976710652 then [(21, "Owner_twRPersonaIx is invalid")] else []

def flagFailures (parameter : String) (flag : Option Int) : List Failure :=
  match flag with
  | none => [(21, parameter ++ " is NULL")]
  | some value => if value != 0 && value != 1 then [(21, parameter ++ " is invalid")] else []

/-- `storedSubtype` is the object's own subtype, and `none` for an object being opened. The rule that a
terrestrial parent be a parcel is left out: this slice's map has no terrestrial object to be a parent. -/
def typeFailures (storedSubtype : Option Nat) (values : List (String × Value)) : List Failure :=
  failing (integerOf values "Type_bType").isNone 21 "Type_bType is NULL" ++
  (match integerOf values "Type_bSubtype", storedSubtype with
   | none, _ => failing true 21 "Type_bSubtype is NULL"
   | some subtype, some stored =>
     failing ((subtype == 255) != (stored == subtypeAttachment)) 21 "Type_bSubtype can't change to or from 255"
   | some _, none => []) ++
  flagFailures "Type_bFiction" (integerOf values "Type_bFiction") ++
  flagFailures "Type_bMovable" (integerOf values "Type_bMovable")

def resourceFailures (values : List (String × Value)) : List Failure :=
  failing (integerOf values "Resource_qwResource").isNone 21 "Resource_qwResource is NULL" ++
  failing (textOf values "Resource_sName").isNone 21 "Resource_sName is NULL" ++
  failing (textOf values "Resource_sReference").isNone 21 "Resource_sReference is NULL"

def transformNames : List String :=
  ["Transform_Position_dX", "Transform_Position_dY", "Transform_Position_dZ", "Transform_Rotation_dX",
   "Transform_Rotation_dY", "Transform_Rotation_dZ", "Transform_Rotation_dW", "Transform_Scale_dX",
   "Transform_Scale_dY", "Transform_Scale_dZ"]

def boundNames : List String := ["Bound_dX", "Bound_dY", "Bound_dZ"]

def transformFailures (values : List (String × Value)) : List Failure :=
  transformNames.filterMap fun name =>
    if (realOf values name).isNone then some (21, name ++ " is NULL or NaN") else none

def boundFailures (values : List (String × Value)) : List Failure :=
  boundNames.filterMap fun name =>
    match realOf values name with
    | none => some (21, name ++ " is NULL or NaN")
    | some value => if value.isNegative then some (21, name ++ " is invalid") else none

/-! ## Signatures -/

def typeSignature : List (String × Kind) :=
  [("Type_bType", .tinyInteger), ("Type_bSubtype", .tinyInteger), ("Type_bFiction", .tinyInteger),
   ("Type_bMovable", .tinyInteger)]

def resourceSignature : List (String × Kind) :=
  [("Resource_qwResource", .bigInteger), ("Resource_sName", .text 48), ("Resource_sReference", .text 128)]

def transformSignature : List (String × Kind) := transformNames.map fun name => (name, .double)

def boundSignature : List (String × Kind) := boundNames.map fun name => (name, .double)

/-- The 22 values of a new physical object, in the order every open action sends them. -/
def physicalSignature : List (String × Kind) :=
  [("Name_wsRMPObjectId", .text 48)] ++ typeSignature ++ [("Owner_twRPersonaIx", .bigInteger)] ++
  resourceSignature ++ transformSignature ++ boundSignature

def real (values : List (String × Value)) (name : String) : Double := (realOf values name).getD (Double.ofInt 0)

def tripleOf (values : List (String × Value)) (stem : String) : Triple :=
  { x := real values (stem ++ "X"), y := real values (stem ++ "Y"), z := real values (stem ++ "Z") }

def rotationOf (values : List (String × Value)) : Quadruple :=
  { x := real values "Transform_Rotation_dX", y := real values "Transform_Rotation_dY",
    z := real values "Transform_Rotation_dZ", w := real values "Transform_Rotation_dW" }

def natural (values : List (String × Value)) (name : String) : Nat := ((integerOf values name).getD 0).toNat

/-! ## Reads -/

/-- `RMRoot:update`: the root, then its celestial, terrestrial and physical children. -/
def rootUpdate (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  match call variant data [("twRMRootIx", .bigInteger)] with
  | none => notRun map
  | some values =>
    let index := (integerOf values "twRMRootIx").getD 0
    let failures := readFailures persona index "Root"
    if !failures.isEmpty then refused variant map failures
    else
      match map.root? index with
      | none => refused variant map [(3, "Root does not exist")]
      | some root =>
        answered map
          [[.object (rootText root flagsFull)],
           (map.celestial_children classRoot root.index).map fun child =>
             .object (celestial_text variant.celestial_text map child variant.childFlags),
           (map.terrestrial_children classRoot root.index).map fun child =>
             .object (terrestrial_text map child variant.childFlags),
           (map.physicalChildren classRoot root.index).map fun child =>
             .object (physicalText map child variant.childFlags)] []

/-- `RMPObject:update`: the object, then its physical children in rising index order. -/
def physicalUpdate (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  match call variant data [("twRMPObjectIx", .bigInteger)] with
  | none => notRun map
  | some values =>
    let index := (integerOf values "twRMPObjectIx").getD 0
    let failures := readFailures persona index "PObject"
    if !failures.isEmpty then refused variant map failures
    else
      match map.physical? index with
      | none => refused variant map [(3, "PObject does not exist")]
      | some object =>
        answered map
          [[.object (physicalText map object flagsFull)],
           (map.physicalChildren classPhysical object.index).map fun child =>
             .object (physicalText map child variant.childFlags)] []

/-- The read of a class this slice holds no object of: the checks, then "does not exist". -/
def absentUpdate (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json))
    (parameter noun : String) : Outcome :=
  match call variant data [(parameter, .bigInteger)] with
  | none => notRun map
  | some values =>
    let failures := readFailures persona ((integerOf values parameter).getD 0) noun
    refused variant map (if failures.isEmpty then [(3, noun ++ " does not exist")] else failures)

/-! ## Attribute setters -/

/-- The six `set_RMPObject_<Attribute>` procedures but for the owner: validate the object, validate the values,
advance the counter, change the row, log, queue one event built from the arguments. -/
def physicalSetter (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json))
    (signature : List (String × Kind)) (operation : Nat)
    (failuresOf : Physical → List (String × Value) → List Failure)
    (change : List (String × Value) → Physical → Physical)
    (eventOf : Physical → List (String × Value) → String × List (String × Json)) : Outcome :=
  match call variant data (("twRMPObjectIx", .bigInteger) :: signature) with
  | none => notRun map
  | some values =>
    let index := (integerOf values "twRMPObjectIx").getD 0
    match writerFailure variant map persona index classPhysical "twRMPObjectIx", map.physical? index with
    | some failure, _ => refused variant map [failure]
    | none, none => refused variant map [(3, "twRMPObjectIx" ++ variant.unknownSuffix)]
    | none, some object =>
      let failures := failuresOf object values
      if !failures.isEmpty then refused variant map failures
      else
        match advance variant map classPhysical object.index with
        | none => refused variant map [(-1, "Failed to update RMPObject")]
        | some (counter, advanced) =>
          let (type, members) := eventOf object values
          answered ((advanced.changePhysical object.index (change values)).logged classPhysical operation persona index) []
            [{ type, selfClass := classPhysical, selfIndex := object.index, childClass := 0, childIndex := 0,
               flags := eventFlagsChange, counter, object := members, child := [] }]

def physicalName (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  physicalSetter variant map persona data [("Name_wsRMPObjectId", .text 48)] 1
    (fun _ values => nameFailures "Name_wsRMPObjectId" (textOf values "Name_wsRMPObjectId"))
    (fun values object => { object with name := (textOf values "Name_wsRMPObjectId").getD "" })
    (fun _ values => ("NAME", [("wsName", .string ((textOf values "Name_wsRMPObjectId").getD ""))]))

def physicalType (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  physicalSetter variant map persona data typeSignature 2
    (fun object values => typeFailures (some object.subtype) values)
    (fun values object =>
      { object with type := natural values "Type_bType", subtype := natural values "Type_bSubtype",
                    fiction := natural values "Type_bFiction", movable := natural values "Type_bMovable" })
    (fun _ values =>
      ("TYPE", typeMembers (natural values "Type_bType") (natural values "Type_bSubtype")
        (natural values "Type_bFiction") (natural values "Type_bMovable")))

/-- The event's form follows the subtype the object already has: an attachment point sends `sAttachment`. -/
def physicalResource (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  physicalSetter variant map persona data resourceSignature 4
    (fun _ values => resourceFailures values)
    (fun values object =>
      { object with resource := (integerOf values "Resource_qwResource").getD 0,
                    resourceName := (textOf values "Resource_sName").getD "",
                    resourceReference := (textOf values "Resource_sReference").getD "" })
    (fun object values =>
      ("RESOURCE", resourceMembers object.subtype ((integerOf values "Resource_qwResource").getD 0)
        ((textOf values "Resource_sName").getD "") ((textOf values "Resource_sReference").getD "")))

def physicalTransform (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  physicalSetter variant map persona data transformSignature 5
    (fun _ values => transformFailures values)
    (fun values object =>
      { object with position := tripleOf values "Transform_Position_d", rotation := rotationOf values,
                    scale := tripleOf values "Transform_Scale_d" })
    (fun _ values =>
      ("TRANSFORM", transformMembers (tripleOf values "Transform_Position_d") (rotationOf values)
        (tripleOf values "Transform_Scale_d")))

def physicalBound (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  physicalSetter variant map persona data boundSignature 8
    (fun _ values => boundFailures values)
    (fun values object => { object with bound := tripleOf values "Bound_d" })
    (fun _ values => ("BOUND", [("dd3Bound", tripleJson (tripleOf values "Bound_d"))]))

/-- What a change of owner does once it is validated, for either class. As written the stock procedure cannot
succeed; this is what its text and the vendor's pages mean: the owner is stored and logged, no event is queued
and the counter stays. The two variants are the defects a control plants. -/
def ownerChange (variant : Variant) (map : Map) (persona index : Int) (objectClass : Nat) (owner : Int)
    (stored : Map) : Outcome :=
  if variant.ownerChangeFailsAtPush then refused variant map [(-9, "Failed to push events")]
  else if variant.ownerChangeQueuesEvent then
    match advance variant stored objectClass index.toNat with
    | none => refused variant map [(-1, "Failed to update owner")]
    | some (counter, advanced) =>
      answered (advanced.logged objectClass 3 persona index) []
        [{ type := "OWNER", selfClass := objectClass, selfIndex := index.toNat, childClass := 0, childIndex := 0,
           flags := eventFlagsChange, counter, object := [("twRPersonaIx", .ofInt owner)], child := [] }]
  else answered (stored.logged objectClass 3 persona index) [] []

def physicalOwner (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  match call variant data [("twRMPObjectIx", .bigInteger), ("Owner_twRPersonaIx", .bigInteger)] with
  | none => notRun map
  | some values =>
    let index := (integerOf values "twRMPObjectIx").getD 0
    match writerFailure variant map persona index classPhysical "twRMPObjectIx" with
    | some failure => refused variant map [failure]
    | none =>
      let failures := ownerFailures (integerOf values "Owner_twRPersonaIx")
      if !failures.isEmpty then refused variant map failures
      else
        let owner := (integerOf values "Owner_twRPersonaIx").getD 0
        ownerChange variant map persona index classPhysical owner
          (map.changePhysical index.toNat fun object => { object with owner })

def rootName (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  match call variant data [("twRMRootIx", .bigInteger), ("Name_wsRMRootId", .text 48)] with
  | none => notRun map
  | some values =>
    let index := (integerOf values "twRMRootIx").getD 0
    match writerFailure variant map persona index classRoot "twRMRootIx" with
    | some failure => refused variant map [failure]
    | none =>
      match textOf values "Name_wsRMRootId", advance variant map classRoot index.toNat with
      | none, _ => refused variant map [(21, "Name_wsRMRootId is NULL")]
      | some _, none => refused variant map [(-1, "Failed to update RMRoot")]
      | some name, some (counter, advanced) =>
        answered ((advanced.changeRoot index.toNat fun root => { root with name }).logged classRoot 1 persona index) []
          [{ type := "NAME", selfClass := classRoot, selfIndex := index.toNat, childClass := 0, childIndex := 0,
             flags := eventFlagsChange, counter, object := [("wsName", .string name)], child := [] }]

def rootOwner (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  match call variant data [("twRMRootIx", .bigInteger), ("Owner_twRPersonaIx", .bigInteger)] with
  | none => notRun map
  | some values =>
    let index := (integerOf values "twRMRootIx").getD 0
    match writerFailure variant map persona index classRoot "twRMRootIx" with
    | some failure => refused variant map [failure]
    | none =>
      let failures := ownerFailures (integerOf values "Owner_twRPersonaIx")
      if !failures.isEmpty then refused variant map failures
      else
        let owner := (integerOf values "Owner_twRPersonaIx").getD 0
        ownerChange variant map persona index classRoot owner (map.changeRoot index.toNat fun root => { root with owner })

/-! ## Open and close -/

/-- `set_RMRoot_RMPObject_Open` and `set_RMPObject_RMPObject_Open`: all six validators run and their errors
accumulate; then the parent's counter advances, the row is made, and one open event names the new child. -/
def physicalOpen (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json))
    (parentClass : Nat) (parameter : String) : Outcome :=
  match call variant data ((parameter, .bigInteger) :: physicalSignature) with
  | none => notRun map
  | some values =>
    let parent := (integerOf values parameter).getD 0
    match writerFailure variant map persona parent parentClass parameter with
    | some failure => refused variant map [failure]
    | none =>
      let failures :=
        nameFailures "Name_wsRMPObjectId" (textOf values "Name_wsRMPObjectId") ++ typeFailures none values ++
        ownerFailures (integerOf values "Owner_twRPersonaIx") ++ resourceFailures values ++
        transformFailures values ++ boundFailures values
      if !failures.isEmpty then refused variant map failures
      else
        match advance variant map parentClass parent.toNat with
        | none => refused variant map [(-1, "Failed to insert RMPObject")]
        | some (counter, advanced) =>
          let object : Physical :=
            { parentClass, parentIndex := parent.toNat, index := advanced.nextPhysicalIndex, eventCounter := 0,
              flags := flagsFull, name := (textOf values "Name_wsRMPObjectId").getD "",
              type := natural values "Type_bType", subtype := natural values "Type_bSubtype",
              fiction := natural values "Type_bFiction", movable := natural values "Type_bMovable",
              owner := (integerOf values "Owner_twRPersonaIx").getD 0,
              resource := (integerOf values "Resource_qwResource").getD 0,
              resourceName := (textOf values "Resource_sName").getD "",
              resourceReference := (textOf values "Resource_sReference").getD "",
              position := tripleOf values "Transform_Position_d", rotation := rotationOf values,
              scale := tripleOf values "Transform_Scale_d", bound := tripleOf values "Bound_d" }
          let inserted :=
            { advanced with physicals := advanced.physicals ++ [object],
                            nextPhysicalIndex := advanced.nextPhysicalIndex + 1 }
          answered (inserted.logged parentClass 16 persona parent) [[.opened object.index]]
            [{ type := "RMPOBJECT_OPEN", selfClass := parentClass, selfIndex := parent.toNat,
               childClass := classPhysical, childIndex := object.index, flags := variant.openFlags, counter,
               object := [], child := physicalMembers object }]

/-- An object and every physical object under it. A set, so a map with a cycle still ends. -/
def subtree (map : Map) : Nat → List Nat → List Nat
  | 0, members => members
  | fuel + 1, members =>
    let more := (map.physicals.filter fun object =>
      object.parentClass == classPhysical && members.contains object.parentIndex && !members.contains object.index).map
        (·.index)
    if more.isEmpty then members else subtree map fuel (members ++ more)

/-- `set_RMRoot_RMPObject_Close` and `set_RMPObject_RMPObject_Close`. Nothing checks that the closed object is
a child of the object the action names, and the stock behaviour is kept: any physical object closes, with its
subtree, and the one event is on the object named. -/
def physicalClose (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json))
    (parentClass : Nat) (parameter : String) : Outcome :=
  match call variant data [(parameter, .bigInteger), ("twRMPObjectIx_Close", .bigInteger), ("bDeleteAll", .tinyInteger)] with
  | none => notRun map
  | some values =>
    let parent := (integerOf values parameter).getD 0
    let closed := (integerOf values "twRMPObjectIx_Close").getD 0
    let deleteAll := (integerOf values "bDeleteAll").getD 0
    match writerFailure variant map persona parent parentClass parameter with
    | some failure => refused variant map [failure]
    | none =>
      if closed ≤ 0 then refused variant map [(5, "twRMPObjectIx_Close is invalid")]
      else if variant.refusesCloseOfNonEmpty && deleteAll == 0 &&
          !(map.physicalChildren classPhysical closed.toNat).isEmpty then
        refused variant map [(6, "twRMPObjectIx_Close is not empty")]
      else
        match advance variant map parentClass parent.toNat, map.physical? closed with
        | some (counter, advanced), some _ =>
          let doomed :=
            if variant.deletesDescendants then subtree advanced advanced.physicals.length [closed.toNat]
            else [closed.toNat]
          let deleted := { advanced with physicals := advanced.physicals.filter fun object => !doomed.contains object.index }
          answered (deleted.logged parentClass 17 persona parent) []
            (if variant.queuesCloseEvent then
              [{ type := "RMPOBJECT_CLOSE", selfClass := parentClass, selfIndex := parent.toNat,
                 childClass := classPhysical, childIndex := closed.toNat, flags := eventFlagsClose, counter,
                 object := [], child := [] }]
             else [])
        | _, _ => refused variant map [(-1, "Failed to delete RMPObject")]

/-- The one terrestrial type under which a physical object may be put. -/
def terrestrial_type_parcel : Nat := 11

/-- `set_RMPObject_Parent`: a close on the old parent, the move, an open on the new parent, in that order.
Nothing checks for a cycle, and the stock behaviour is kept: an object may be moved under itself or under its
own descendant. The object's own counter, transform and descendants are untouched. A terrestrial parent must be
a parcel. -/
def physicalParent (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  match call variant data [("twRMPObjectIx", .bigInteger), ("wClass", .smallInteger), ("twObjectIx", .bigInteger)] with
  | none => notRun map
  | some values =>
    let index := (integerOf values "twRMPObjectIx").getD 0
    let newClass := integerOf values "wClass"
    let newIndex := integerOf values "twObjectIx"
    match writerFailure variant map persona index classPhysical "twRMPObjectIx", map.physical? index with
    | some failure, _ => refused variant map [failure]
    | none, none => refused variant map [(3, "twRMPObjectIx" ++ variant.unknownSuffix)]
    | none, some object =>
      let known (found : Int → Bool) : Bool := match newIndex with | some value => found value | none => false
      let failure : Option String :=
        if newClass == some (object.parentClass : Int) && newIndex == some (object.parentIndex : Int) then
          some "The new parent is the same as the current parent"
        else if newClass == some (classRoot : Int) then
          if known fun value => (map.root? value).isSome then none else some "twObjectIx is invalid"
        else if newClass == some (classTerrestrial : Int) then
          if known fun value => (map.terrestrial? value).isSome then none else some "twObjectIx is invalid"
        else if newClass == some (classPhysical : Int) then
          if known fun value => (map.physical? value).isSome then none else some "twObjectIx is invalid"
        else some "wClass is invalid"
      match failure, newClass, newIndex with
      | some message, _, _ => refused variant map [(99, message)]
      | none, some parentClass, some parentIndex =>
        if parentClass == (classTerrestrial : Int) &&
            (map.terrestrial? parentIndex).map (·.type) != some terrestrial_type_parcel then
          refused variant map
            [(21, "Parent's Type_bType must be equal to PARCEL when its parent's class is RMTOBJECT")]
        else
        match advance variant map object.parentClass object.parentIndex with
        | none => refused variant map [(-1, "Failed to update old parent")]
        | some (closeCounter, closed) =>
          let moved := closed.changePhysical object.index fun row =>
            { row with parentClass := parentClass.toNat, parentIndex := parentIndex.toNat }
          match advance variant moved parentClass.toNat parentIndex.toNat with
          | none => refused variant map [(-3, "Failed to update new parent")]
          | some (openCounter, opened) =>
            let close : Event :=
              { type := "RMPOBJECT_CLOSE", selfClass := object.parentClass, selfIndex := object.parentIndex,
                childClass := classPhysical, childIndex := object.index, flags := eventFlagsClose,
                counter := closeCounter, object := [], child := [] }
            let «open» : Event :=
              { type := "RMPOBJECT_OPEN", selfClass := parentClass.toNat, selfIndex := parentIndex.toNat,
                childClass := classPhysical, childIndex := object.index, flags := variant.openFlags,
                counter := openCounter, object := [], child := physicalMembers object }
            answered (opened.logged classPhysical 18 persona index) []
              (if variant.reparentOpensBeforeClosing then [«open», close] else [close, «open»])
      | none, _, _ => refused variant map [(99, "wClass is invalid")]

/-! ## Celestial objects: validators

Every error is number 21 unless it says otherwise, and errors accumulate between the groups. A value that is
NULL makes a comparison false, so only its own "is NULL" error is reported. -/

def celestial_type_signature : List (String × Kind) :=
  [("Type_bType", .tinyInteger), ("Type_bSubtype", .tinyInteger), ("Type_bFiction", .tinyInteger)]

def orbit_spin_signature : List (String × Kind) :=
  [("Orbit_Spin_dttxPeriod", .bigInteger), ("Orbit_Spin_dttxOrigin", .bigInteger), ("Orbit_Spin_dA", .double),
   ("Orbit_Spin_dB", .double)]

def celestial_properties_names : List String :=
  ["Properties_fMass", "Properties_fGravity", "Properties_fColor", "Properties_fBrightness",
   "Properties_fReflectivity"]

def celestial_properties_signature : List (String × Kind) :=
  celestial_properties_names.map fun name => (name, .single)

/-- The 30 values of a new celestial object, in the order both open actions send them. -/
def celestial_signature : List (String × Kind) :=
  [("Name_wsRMCObjectId", .text 48)] ++ celestial_type_signature ++ [("Owner_twRPersonaIx", .bigInteger)] ++
  resourceSignature ++ transformSignature ++ orbit_spin_signature ++ boundSignature ++ celestial_properties_signature

def position_names : List String := ["Transform_Position_dX", "Transform_Position_dY", "Transform_Position_dZ"]
def rotation_names : List String :=
  ["Transform_Rotation_dX", "Transform_Rotation_dY", "Transform_Rotation_dZ", "Transform_Rotation_dW"]
def scale_names : List String := ["Transform_Scale_dX", "Transform_Scale_dY", "Transform_Scale_dZ"]
def precession_names : List String := ["Precession_dX", "Precession_dY", "Precession_dZ"]
def orbit_precession_names : List String := ["Orbit_Precession_dX", "Orbit_Precession_dY", "Orbit_Precession_dZ"]
def orbit_axis_names : List String := ["Orbit_Axis_dX", "Orbit_Axis_dY"]

def doubles (names : List String) : List (String × Kind) := names.map fun name => (name, .double)

def triple_of_names (values : List (String × Value)) (names : List String) : Triple :=
  { x := real values (names.getD 0 ""), y := real values (names.getD 1 ""), z := real values (names.getD 2 "") }

def holds (value : Option Int) (test : Int → Bool) : Bool :=
  match value with
  | some number => test number
  | none => false

def missing_failures (names : List String) (values : List (String × Value)) : List Failure :=
  names.filterMap fun name => if (realOf values name).isNone then some (21, name ++ " is NULL or NaN") else none

def not_negative_failures (name : String) (value : Option Double) : List Failure :=
  match value with
  | none => [(21, name ++ " is NULL or NaN")]
  | some number => failing number.isNegative 21 (name ++ " is invalid")

def positive_failures (name : String) (value : Option Double) : List Failure :=
  match value with
  | none => [(21, name ++ " is NULL or NaN")]
  | some number => failing (!number.is_positive) 21 (name ++ " is invalid")

/-- A period that turns: any whole number but zero, a negative one turning the other way. -/
def period_failures (name : String) (period : Option Int) : List Failure :=
  match period with
  | none => [(21, name ++ " is NULL")]
  | some value => failing (value == 0) 21 (name ++ " is invalid")

/-- An origin lies from zero to the size of the period. With no period it is not compared. -/
def origin_failures (name : String) (period origin : Option Int) : List Failure :=
  match origin, period with
  | none, _ => [(21, name ++ " is NULL")]
  | some value, some turn => failing (value < 0 || value > (turn.natAbs : Int)) 21 (name ++ " is invalid")
  | some _, none => []

def orbit_spin_failures (values : List (String × Value)) : List Failure :=
  let period := integerOf values "Orbit_Spin_dttxPeriod"
  failing period.isNone 21 "Orbit_Spin_dttxPeriod is NULL" ++
  origin_failures "Orbit_Spin_dttxOrigin" period (integerOf values "Orbit_Spin_dttxOrigin") ++
  not_negative_failures "Orbit_Spin_dA" (realOf values "Orbit_Spin_dA") ++
  not_negative_failures "Orbit_Spin_dB" (realOf values "Orbit_Spin_dB")

/-- The brightness and the reflectivity may have any sign: a negative one is not sent. -/
def properties_failures (values : List (String × Value)) : List Failure :=
  not_negative_failures "Properties_fMass" (realOf values "Properties_fMass") ++
  not_negative_failures "Properties_fGravity" (realOf values "Properties_fGravity") ++
  not_negative_failures "Properties_fColor" (realOf values "Properties_fColor") ++
  missing_failures ["Properties_fBrightness", "Properties_fReflectivity"] values

/-- `call_RMCObject_Validate_Type` for a new object. Under a root no rule ties the type to the parent. -/
def new_celestial_type_failures (variant : Variant) (above : Option Celestial) (values : List (String × Value)) :
    List Failure :=
  let type := integerOf values "Type_bType"
  let subtype := integerOf values "Type_bSubtype"
  failing type.isNone 21 "Type_bType is NULL" ++ failing subtype.isNone 21 "Type_bSubtype is NULL" ++
  flagFailures "Type_bFiction" (integerOf values "Type_bFiction") ++
  (match above with
   | none => []
   | some parent =>
     if !variant.checks_parent_type_on_open then []
     else if parent.type == celestial_type_surface then [(21, "A surface can't have celestial children")]
     else if holds type fun value => value < (parent.type : Int) then
       [(21, "Type_bType must be greater than or equal to its parent's Type_bType")]
     else if type == some (parent.type : Int) && holds subtype fun value => value ≤ (parent.subtype : Int) then
       [(21, "Type_bSubtype must be greater than its parent's Type_bType")]
     else [])

/-- Whether two numbers reach past the unit circle, in doubles. `none` when a square is not finite, which the
database refuses. -/
def axis_outside (axis_x axis_y : Double) : Option Bool := do
  let x_squared ← axis_x.multiply axis_x
  let y_squared ← axis_y.multiply axis_y
  let sum ← x_squared.add y_squared
  pure (sum.compare (Double.ofInt 1) == .gt)

/-- `call_RMCObject_Validate_Placement`: a new object's placement must be the one form its type allows. It runs
only when no validator before it found anything, so every value here is there and in its own range. -/
def new_placement_failures (values : List (String × Value)) : List Failure :=
  let type := natural values "Type_bType"
  let period := (integerOf values "Orbit_Spin_dttxPeriod").getD 0
  let first := real values "Orbit_Spin_dA"
  let second := real values "Orbit_Spin_dB"
  let position := triple_of_names values position_names
  let placed := !position.x.is_zero || !position.y.is_zero || !position.z.is_zero
  if type == celestial_type_debris && natural values "Type_bSubtype" == celestial_subtype_ring then
    if period != 0 || placed then [(21, "A ring has no orbit, spin or position")]
    else if !second.is_positive || first.compare second != .gt then
      [(21, "A ring needs 0 < Orbit_Spin_dB < Orbit_Spin_dA")]
    else []
  else if is_body_type type then
    failing (period != 0 || !first.is_zero || !second.is_zero) 21 "A body has no orbit or spin"
  else if period != 0 && first.is_positive && second.is_positive then
    failing (axis_outside (real values "Properties_fBrightness") (real values "Properties_fReflectivity") != some false)
      21 "An orbit's axis (Properties_fBrightness, Properties_fReflectivity) is invalid"
  else if period != 0 then
    failing (!first.is_zero || !second.is_zero) 21 "An orbit needs Orbit_Spin_dA and Orbit_Spin_dB, a spin neither"
  else failing (!first.is_zero || !second.is_zero) 21 "A position has no Orbit_Spin_dA or Orbit_Spin_dB"

def ring_placement_message : String := "A ring's placement is set by set_RMCObject_Ring"
def body_placement_message : String := "A body's placement is set by set_RMCObject_Precession"

/-- A ring is placed by `ring` alone and any other body by `precession` alone. -/
def placement_class_failures (object : Celestial) : List Failure :=
  if object.is_ring then [(21, ring_placement_message)]
  else if object.is_body then [(21, body_placement_message)]
  else []

/-! ## Celestial objects: reads -/

/-- `RMCObject:update`: the object, then its children in rising index order. A surface lists its terrestrial
children and nothing else does; any other object lists its celestial children. -/
def celestial_update (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  match call variant data [("twRMCObjectIx", .bigInteger)] with
  | none => notRun map
  | some values =>
    let index := (integerOf values "twRMCObjectIx").getD 0
    let failures := readFailures persona index "CObject"
    if !failures.isEmpty then refused variant map failures
    else
      match map.celestial? index with
      | none => refused variant map [(3, "CObject does not exist")]
      | some object =>
        answered map
          [[.object (celestial_text variant.celestial_text map object flagsFull)],
           if object.type == celestial_type_surface && variant.surface_lists_terrestrial_children then
             (map.terrestrial_children classCelestial object.index).map fun child =>
               .object (terrestrial_text map child variant.childFlags)
           else
             (map.celestial_children classCelestial object.index).map fun child =>
               .object (celestial_text variant.celestial_text map child variant.childFlags)] []

/-- `RMCObject:info` reads a file the stock settings do not name, and never the database. -/
def celestial_info (variant : Variant) (map : Map) : Outcome :=
  { map, result := variant.celestial_info_result,
    acknowledgement := (Json.object [("nResult", .ofInt variant.celestial_info_result)]).render, events := [] }

/-- The celestial objects above an object, nearest first. -/
def celestial_ancestors (map : Map) : Nat → Celestial → List Celestial
  | 0, _ => []
  | fuel + 1, object =>
    if object.parent_class == classCelestial then
      match map.celestial? object.parent_index with
      | some above => above :: celestial_ancestors map fuel above
      | none => []
    else []

def same_letter (left right : Char) : Bool := left.toLower == right.toLower

/-- The database's `LIKE`: `%` stands for any run of characters, `_` for any one, and a backslash takes the
character after it as itself. Letters from `A` to `Z` match in either case. The stock collation also matches
letters that differ in an accent, and that is left out. -/
def like_matches : List Char → List Char → Bool
  | [], text => text.isEmpty
  | '%' :: rest, text => (List.range (text.length + 1)).any fun skipped => like_matches rest (text.drop skipped)
  | '_' :: rest, text =>
    match text with
    | [] => false
    | _ :: tail => like_matches rest tail
  | '\\' :: escaped :: rest, text =>
    match text with
    | [] => false
    | head :: tail => same_letter escaped head && like_matches rest tail
  | character :: rest, text =>
    match text with
    | [] => false
    | head :: tail => same_letter character head && like_matches rest tail

/-- A text without the spaces at its two ends. -/
def without_end_spaces (text : String) : String :=
  String.ofList ((text.toList.dropWhile (· == ' ')).reverse.dropWhile (· == ' ')).reverse

/-- The ten columns a search row and an ancestor row share. The flags are the stored ones. -/
def search_columns (object : Celestial) : List (String × Json) :=
  [("ObjectHead_wClass_Parent", .ofNat object.parent_class), ("ObjectHead_twParentIx", .ofNat object.parent_index),
   ("ObjectHead_wClass_Object", .ofNat classCelestial), ("ObjectHead_twObjectIx", .ofNat object.index),
   ("ObjectHead_wFlags", .ofNat object.flags), ("ObjectHead_twEventIz", .ofNat object.event_counter),
   ("Name_wsRMCObjectId", .string object.name), ("Type_bType", .ofNat object.type),
   ("Type_bSubtype", .ofNat object.subtype), ("Type_bFiction", .ofNat object.fiction)]

def ancestor_rows (number : Nat) : List Celestial → List Row
  | [] => []
  | above :: rest => .columns (search_columns above ++ [("nAncestor", .ofNat number)]) :: ancestor_rows (number + 1) rest

/-- `RMCObject:search`, as it was meant: the celestial objects under the object named whose name starts with the
text and whose type is above the object's and at most a satellite's, the first ten by rising type and then by
name, and then the celestial objects above each of them. No persona and no right is needed, and the three
coordinates are read by nothing. Names are put in order by their characters with `A` to `Z` taken as `a` to
`z`, and two objects of one type and one name by rising index: the stock collation's own order is not modelled. -/
def celestial_search (variant : Variant) (map : Map) (data : List (String × Json)) : Outcome :=
  match call variant data (("twRMCObjectIx", .bigInteger) :: doubles ["dX", "dY", "dZ"] ++ [("sText", .text 48)]) with
  | none => notRun map
  | some values =>
    match (integerOf values "twRMCObjectIx").bind map.celestial? with
    | none => refused variant map [(1, "twRMCObjectIx is invalid")]
    | some top =>
      let text := without_end_spaces ((textOf values "sText").getD "")
      if text.isEmpty then answered map [[], []] []
      else
        let pattern := text.toList ++ ['%']
        let fuel := map.celestials.length
        let candidates := map.celestials.filter fun object =>
          like_matches pattern object.name.toList && top.type < object.type &&
          object.type ≤ variant.search_type_ceiling &&
          (!variant.search_descendants_only ||
            (celestial_ancestors map fuel object).any fun above => above.index == top.index)
        let folded (object : Celestial) : String := String.ofList (object.name.toList.map Char.toLower)
        let found := (candidates.mergeSort fun left right =>
          left.type < right.type || (left.type == right.type && folded left ≤ folded right)).take 10
        answered map
          [found.map fun object =>
             .columns (search_columns object ++
               [("dFactor", .number ((Double.round (twoToThe (2 * ((object.type : Int) - 7)))).getD Double.zero)),
                ("dDistance", .ofInt (-1))]),
           found.flatMap fun object => ancestor_rows 1 (celestial_ancestors map fuel object)] []

/-! ## Celestial objects: attribute setters -/

/-- The thirteen `set_RMCObject_<Attribute>` procedures but for the owner and the type: validate the object,
validate the values, advance the counter, change the row, log, queue one event read from the row as changed.
`failures_of` gives `none` where the database itself refuses the call. -/
def celestial_setter (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json))
    (signature : List (String × Kind)) (operation : Nat)
    (failures_of : Celestial → List (String × Value) → Option (List Failure))
    (change : List (String × Value) → Celestial → Celestial)
    (event_of : Celestial → String × List (String × Json)) : Outcome :=
  match call variant data (("twRMCObjectIx", .bigInteger) :: signature) with
  | none => notRun map
  | some values =>
    let index := (integerOf values "twRMCObjectIx").getD 0
    match writerFailure variant map persona index classCelestial "twRMCObjectIx", map.celestial? index with
    | some failure, _ => refused variant map [failure]
    | none, none => refused variant map [(3, "twRMCObjectIx" ++ variant.unknownSuffix)]
    | none, some object =>
      match failures_of object values with
      | none => notRun map
      | some failures =>
        if !failures.isEmpty then refused variant map failures
        else
          match advance variant map classCelestial object.index with
          | none => refused variant map [(-1, "Failed to update RMCObject")]
          | some (counter, advanced) =>
            let (type, members) := event_of (change values object)
            answered ((advanced.change_celestial object.index (change values)).logged classCelestial operation persona index)
              []
              [{ type, selfClass := classCelestial, selfIndex := object.index, childClass := 0, childIndex := 0,
                 flags := eventFlagsChange, counter, object := members, child := [] }]

def celestial_name (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  celestial_setter variant map persona data [("Name_wsRMCObjectId", .text 48)] 1
    (fun _ values =>
      some (nameFailures "Name_wsRMCObjectId" (textOf values "Name_wsRMCObjectId") ++
        failing (variant.refuses_empty_name && textOf values "Name_wsRMCObjectId" == some "") 21
          "Name_wsRMCObjectId is invalid"))
    (fun values object => { object with name := (textOf values "Name_wsRMCObjectId").getD "" })
    (fun object => ("NAME", [("wsName", .string object.name)]))

/-- The event's form follows the subtype the object has: an attachment point sends `sAttachment`. -/
def celestial_resource (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  celestial_setter variant map persona data resourceSignature 4
    (fun _ values => some (resourceFailures values))
    (fun values object =>
      { object with resource := (integerOf values "Resource_qwResource").getD 0,
                    resource_name := (textOf values "Resource_sName").getD "",
                    resource_reference := (textOf values "Resource_sReference").getD "" })
    (fun object =>
      ("RESOURCE", resourceMembers (if variant.resource_event_follows_subtype then object.subtype else 0)
        object.resource object.resource_name object.resource_reference))

def celestial_bound (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  celestial_setter variant map persona data boundSignature 7
    (fun _ values =>
      some (if variant.refuses_negative_bound then boundFailures values else missing_failures boundNames values))
    (fun values object => { object with bound := tripleOf values "Bound_d" })
    (fun object => ("BOUND", [("dd3Bound", tripleJson object.bound)]))

/-- The brightness and the reflectivity of an object in orbit are its orbit's axis, and stay. The event carries
the mass, the gravity, the colour and the whole placement. -/
def celestial_properties (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  celestial_setter variant map persona data celestial_properties_signature 8
    (fun _ values =>
      let failures := properties_failures values
      if failures.isEmpty && color_whole (real values "Properties_fColor") > color_limit then none else some failures)
    (fun values object =>
      let keeps := object.in_orbit && variant.properties_keep_orbit_axis
      { object with mass := real values "Properties_fMass", gravity := real values "Properties_fGravity",
                    color := real values "Properties_fColor",
                    brightness := if keeps then object.brightness else real values "Properties_fBrightness",
                    reflectivity := if keeps then object.reflectivity else real values "Properties_fReflectivity" })
    (fun object =>
      ("PROPERTIES", celestial_property_members variant.celestial_text object.type object.mass object.gravity object.color ++
        celestial_placement_members variant.celestial_text object))

/-- What four of the five placement actions do to a row before they write their own columns: an orbit's axis is
no brightness and no reflectivity, so both go to zero when the orbit goes. -/
def leaving_orbit (variant : Variant) (object : Celestial) : Celestial :=
  if object.in_orbit && variant.leaving_orbit_resets_axis then
    { object with brightness := Double.zero, reflectivity := Double.zero }
  else object

def placement_event (variant : Variant) (type : String) (object : Celestial) : String × List (String × Json) :=
  (type, celestial_placement_members variant.celestial_text object)

def celestial_position (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  celestial_setter variant map persona data (doubles position_names) 17
    (fun object values => some (placement_class_failures object ++ missing_failures position_names values))
    (fun values object =>
      { leaving_orbit variant object with period := 0, origin := 0, orbit_spin_a := Double.zero,
                                          orbit_spin_b := Double.zero,
                                          position := triple_of_names values position_names })
    (placement_event variant "POSITION")

def celestial_spin (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  celestial_setter variant map persona data
    ([("Spin_dttxPeriod", .bigInteger), ("Spin_dttxOrigin", .bigInteger)] ++ doubles position_names) 19
    (fun object values =>
      let period := integerOf values "Spin_dttxPeriod"
      some (placement_class_failures object ++ period_failures "Spin_dttxPeriod" period ++
        origin_failures "Spin_dttxOrigin" period (integerOf values "Spin_dttxOrigin") ++
        missing_failures position_names values))
    (fun values object =>
      { leaving_orbit variant object with period := (integerOf values "Spin_dttxPeriod").getD 0,
                                          origin := (integerOf values "Spin_dttxOrigin").getD 0,
                                          orbit_spin_a := Double.zero, orbit_spin_b := Double.zero,
                                          position := triple_of_names values position_names })
    (placement_event variant "SPIN")

/-- An orbit keeps its precession where a position is kept and its axis, as two singles, where the brightness
and the reflectivity are kept: what those two held is lost. The axis is tested as the doubles sent. -/
def celestial_orbit (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  celestial_setter variant map persona data
    ([("Orbit_dttxPeriod", .bigInteger), ("Orbit_dttxOrigin", .bigInteger), ("Orbit_dA", .double),
      ("Orbit_dB", .double)] ++ doubles orbit_precession_names ++ doubles orbit_axis_names) 18
    (fun object values =>
      let period := integerOf values "Orbit_dttxPeriod"
      let failures :=
        placement_class_failures object ++ period_failures "Orbit_dttxPeriod" period ++
        origin_failures "Orbit_dttxOrigin" period (integerOf values "Orbit_dttxOrigin") ++
        positive_failures "Orbit_dA" (realOf values "Orbit_dA") ++
        positive_failures "Orbit_dB" (realOf values "Orbit_dB") ++
        missing_failures (orbit_precession_names ++ orbit_axis_names) values
      if !failures.isEmpty then some failures
      else
        (axis_outside (real values "Orbit_Axis_dX") (real values "Orbit_Axis_dY")).map fun outside =>
          failing outside 21 "Orbit_Axis is invalid")
    (fun values object =>
      let stored (name : String) : Double :=
        if variant.orbit_axis_stored_single then (real values name).to_single.getD Double.zero else real values name
      { object with brightness := stored "Orbit_Axis_dX", reflectivity := stored "Orbit_Axis_dY",
                    period := (integerOf values "Orbit_dttxPeriod").getD 0,
                    origin := (integerOf values "Orbit_dttxOrigin").getD 0,
                    orbit_spin_a := real values "Orbit_dA", orbit_spin_b := real values "Orbit_dB",
                    position := triple_of_names values orbit_precession_names })
    (placement_event variant "ORBIT")

def celestial_precession (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  celestial_setter variant map persona data (doubles precession_names) 23
    (fun object values =>
      some ((if object.is_ring then [(21, ring_placement_message)]
             else failing (!object.is_body && variant.precession_requires_body) 21 "The object isn't a body") ++
        missing_failures precession_names values))
    (fun values object =>
      { leaving_orbit variant object with period := 0, origin := 0, orbit_spin_a := Double.zero,
                                          orbit_spin_b := Double.zero,
                                          position := triple_of_names values precession_names })
    (placement_event variant "PRECESSION")

/-- A ring's outer radius is kept where an orbit's first semi-axis is kept, and its inner radius where the
second is. -/
def celestial_ring (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  celestial_setter variant map persona data (doubles ["Ring_dInner", "Ring_dOuter"]) 20
    (fun object values =>
      let inner := realOf values "Ring_dInner"
      some (failing (!object.is_ring) 21 "The object isn't a ring" ++ positive_failures "Ring_dInner" inner ++
        (match realOf values "Ring_dOuter", inner with
         | none, _ => [(21, "Ring_dOuter is NULL or NaN")]
         | some outer, some within => failing (outer.compare within != .gt) 21 "Ring_dOuter is invalid"
         | some _, none => [])))
    (fun values object =>
      { leaving_orbit variant object with period := 0, origin := 0, orbit_spin_a := real values "Ring_dOuter",
                                          orbit_spin_b := real values "Ring_dInner",
                                          position := { x := Double.zero, y := Double.zero, z := Double.zero } })
    (placement_event variant "RING")

/-- Any four numbers are a rotation: nothing asks for a length of one. -/
def celestial_rotation (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  celestial_setter variant map persona data (doubles rotation_names) 21
    (fun _ values =>
      let missing := missing_failures rotation_names values
      let squares := (rotation_names.map fun name => (real values name).value * (real values name).value).foldl (· + ·) 0
      some (missing ++ failing (variant.rotation_requires_unit_length && missing.isEmpty && squares != 1) 21
        "Transform_Rotation is invalid"))
    (fun values object =>
      { object with rotation := { x := real values "Transform_Rotation_dX", y := real values "Transform_Rotation_dY",
                                  z := real values "Transform_Rotation_dZ", w := real values "Transform_Rotation_dW" } })
    (fun object => ("ROTATION", [("dq4Rotation", quadrupleJson object.rotation)]))

/-- Any three numbers are a scale: nothing asks for a sign. -/
def celestial_scale (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  celestial_setter variant map persona data (doubles scale_names) 22
    (fun _ values =>
      some (scale_names.flatMap fun name =>
        match realOf values name with
        | none => [(21, name ++ " is NULL or NaN")]
        | some number => failing (variant.refuses_negative_scale && number.isNegative) 21 (name ++ " is invalid")))
    (fun values object => { object with scale := triple_of_names values scale_names })
    (fun object => ("SCALE", [("dd3Scale", tripleJson object.scale)]))

def celestial_owner (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  match call variant data [("twRMCObjectIx", .bigInteger), ("Owner_twRPersonaIx", .bigInteger)] with
  | none => notRun map
  | some values =>
    let index := (integerOf values "twRMCObjectIx").getD 0
    match writerFailure variant map persona index classCelestial "twRMCObjectIx" with
    | some failure => refused variant map [failure]
    | none =>
      let failures := ownerFailures (integerOf values "Owner_twRPersonaIx")
      if !failures.isEmpty then refused variant map failures
      else
        let owner := (integerOf values "Owner_twRPersonaIx").getD 0
        ownerChange variant map persona index classCelestial owner
          (map.change_celestial index.toNat fun object => { object with owner })

/-- `RMCObject:type` always refuses: several columns mean other things for other types, so a new type would
misread them. The values are converted and the object validated first, and then nothing is looked at. -/
def celestial_type (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  if variant.celestial_type_refused then
    match call variant data (("twRMCObjectIx", .bigInteger) :: celestial_type_signature) with
    | none => notRun map
    | some values =>
      match writerFailure variant map persona ((integerOf values "twRMCObjectIx").getD 0) classCelestial "twRMCObjectIx" with
      | some failure => refused variant map [failure]
      | none => refused variant map [(21, "A celestial object's type can't be changed")]
  else
    celestial_setter variant map persona data celestial_type_signature 2 (fun _ _ => some [])
      (fun values object =>
        { object with type := natural values "Type_bType", subtype := natural values "Type_bSubtype",
                      fiction := natural values "Type_bFiction" })
      (fun object => ("TYPE", celestial_type_members object.type object.subtype object.fiction))

/-! ## Celestial objects: open and close -/

/-- `set_RMRoot_RMCObject_Open` and `set_RMCObject_RMCObject_Open`: the eight validators all run and their
errors accumulate, and the placement is checked when they found nothing; then the parent's counter advances,
the row is made, and one open event names the new child. A colour too large for the text of the event to be
made is refused by the database. -/
def celestial_open (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json))
    (parent_class : Nat) (parameter : String) : Outcome :=
  match call variant data ((parameter, .bigInteger) :: celestial_signature) with
  | none => notRun map
  | some values =>
    let parent := (integerOf values parameter).getD 0
    match writerFailure variant map persona parent parent_class parameter with
    | some failure => refused variant map [failure]
    | none =>
      let above : Option Celestial := if parent_class == classCelestial then map.celestial? parent else none
      let value_failures :=
        nameFailures "Name_wsRMCObjectId" (textOf values "Name_wsRMCObjectId") ++
        new_celestial_type_failures variant above values ++ ownerFailures (integerOf values "Owner_twRPersonaIx") ++
        resourceFailures values ++ transformFailures values ++ orbit_spin_failures values ++ boundFailures values ++
        properties_failures values
      let failures :=
        if value_failures.isEmpty && variant.checks_placement_on_open then new_placement_failures values
        else value_failures
      if !failures.isEmpty then refused variant map failures
      else if color_whole (real values "Properties_fColor") > color_limit then notRun map
      else
        match advance variant map parent_class parent.toNat with
        | none => refused variant map [(-1, "Failed to insert RMCObject")]
        | some (counter, advanced) =>
          let object : Celestial :=
            { parent_class, parent_index := parent.toNat, index := advanced.next_celestial_index, event_counter := 0,
              flags := flagsFull, name := (textOf values "Name_wsRMCObjectId").getD "",
              type := natural values "Type_bType", subtype := natural values "Type_bSubtype",
              fiction := natural values "Type_bFiction", owner := (integerOf values "Owner_twRPersonaIx").getD 0,
              resource := (integerOf values "Resource_qwResource").getD 0,
              resource_name := (textOf values "Resource_sName").getD "",
              resource_reference := (textOf values "Resource_sReference").getD "",
              position := tripleOf values "Transform_Position_d", rotation := rotationOf values,
              scale := tripleOf values "Transform_Scale_d",
              period := (integerOf values "Orbit_Spin_dttxPeriod").getD 0,
              origin := (integerOf values "Orbit_Spin_dttxOrigin").getD 0,
              orbit_spin_a := real values "Orbit_Spin_dA", orbit_spin_b := real values "Orbit_Spin_dB",
              bound := tripleOf values "Bound_d", mass := real values "Properties_fMass",
              gravity := real values "Properties_fGravity", color := real values "Properties_fColor",
              brightness := real values "Properties_fBrightness",
              reflectivity := real values "Properties_fReflectivity" }
          let inserted :=
            { advanced with celestials := advanced.celestials ++ [object],
                            next_celestial_index := advanced.next_celestial_index + 1 }
          answered (inserted.logged parent_class (if parent_class == classRoot then 12 else 11) persona parent)
            [[.columns [("twRMCObjectIx", .ofNat object.index)]]]
            [{ type := "RMCOBJECT_OPEN", selfClass := parent_class, selfIndex := parent.toNat,
               childClass := classCelestial, childIndex := object.index, flags := variant.openFlags, counter,
               object := [], child := celestial_members variant.celestial_text object }]

/-- A celestial object and every celestial object under it. -/
def celestial_subtree (map : Map) : Nat → List Nat → List Nat
  | 0, members => members
  | fuel + 1, members =>
    let more := (map.celestials.filter fun object =>
      object.parent_class == classCelestial && members.contains object.parent_index && !members.contains object.index).map
        (·.index)
    if more.isEmpty then members else celestial_subtree map fuel (members ++ more)

/-- Terrestrial objects and every terrestrial object under them. -/
def terrestrial_subtree (map : Map) : Nat → List Nat → List Nat
  | 0, members => members
  | fuel + 1, members =>
    let more := (map.terrestrials.filter fun object =>
      object.parent_class == classTerrestrial && members.contains object.parent_index &&
        !members.contains object.index).map (·.index)
    if more.isEmpty then members else terrestrial_subtree map fuel (members ++ more)

/-- The map without these terrestrial objects, the terrestrial objects under them, and every physical object
under any of those. No event and no log row is made for them. -/
def without_terrestrials (variant : Variant) (map : Map) (first : List Nat) : Map :=
  if !variant.deletesDescendants then
    { map with terrestrials := map.terrestrials.filter fun object => !first.contains object.index }
  else
    let doomed := terrestrial_subtree map map.terrestrials.length first
    let held := (map.physicals.filter fun object =>
      object.parentClass == classTerrestrial && doomed.contains object.parentIndex).map (·.index)
    let physical_doomed := subtree map map.physicals.length held
    { map with terrestrials := map.terrestrials.filter fun object => !doomed.contains object.index,
               physicals := map.physicals.filter fun object => !physical_doomed.contains object.index }

/-- `set_RMRoot_RMCObject_Close` and `set_RMCObject_RMCObject_Close`. Nothing checks that the closed object is a
child of the object the action names, or that it is not that object itself, and the stock behaviour is kept:
any celestial object closes, with everything under it, and the one event is on the object named. An object
that holds a celestial or a terrestrial child closes only when all is to be deleted. -/
def celestial_close (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json))
    (parent_class : Nat) (parameter : String) : Outcome :=
  match call variant data [(parameter, .bigInteger), ("twRMCObjectIx_Close", .bigInteger), ("bDeleteAll", .tinyInteger)] with
  | none => notRun map
  | some values =>
    let parent := (integerOf values parameter).getD 0
    let closed := (integerOf values "twRMCObjectIx_Close").getD 0
    let delete_all := (integerOf values "bDeleteAll").getD 0
    match writerFailure variant map persona parent parent_class parameter with
    | some failure => refused variant map [failure]
    | none =>
      let held := (map.celestial_children classCelestial closed.toNat).length +
        (if variant.close_counts_terrestrial_children then (map.terrestrial_children classCelestial closed.toNat).length
         else 0)
      if closed ≤ 0 then refused variant map [(5, "twRMCObjectIx_Close is invalid")]
      else if variant.refusesCloseOfNonEmpty && delete_all == 0 && held > 0 then
        refused variant map [(6, "twRMCObjectIx_Close is not empty")]
      else
        match advance variant map parent_class parent.toNat, map.celestial? closed with
        | some (counter, advanced), some _ =>
          let doomed :=
            if variant.deletesDescendants then celestial_subtree advanced advanced.celestials.length [closed.toNat]
            else [closed.toNat]
          let under := (advanced.terrestrials.filter fun object =>
            object.parent_class == classCelestial && doomed.contains object.parent_index).map (·.index)
          let deleted := without_terrestrials variant
            { advanced with celestials := advanced.celestials.filter fun object => !doomed.contains object.index }
            (if variant.deletesDescendants then under else [])
          answered (deleted.logged parent_class (if parent_class == classRoot then 14 else 12) persona parent) []
            (if variant.queuesCloseEvent then
              [{ type := "RMCOBJECT_CLOSE", selfClass := parent_class, selfIndex := parent.toNat,
                 childClass := classCelestial, childIndex := closed.toNat, flags := eventFlagsClose, counter,
                 object := [], child := [] }]
             else [])
        | _, _ => refused variant map [(-1, "Failed to delete RMCObject")]

/-! ## Terrestrial objects under a celestial object -/

def terrestrial_properties_names : List String :=
  ["Properties_bLockToGround", "Properties_bYouth", "Properties_bAdult", "Properties_bAvatar"]

/-- The 29 values of a new terrestrial object, in the order the open action sends them. -/
def terrestrial_signature : List (String × Kind) :=
  [("Name_wsRMTObjectId", .text 48)] ++ celestial_type_signature ++ [("Owner_twRPersonaIx", .bigInteger)] ++
  resourceSignature ++ transformSignature ++ boundSignature ++
  terrestrial_properties_names.map (fun name => (name, Kind.tinyInteger)) ++
  [("bCoord", .tinyInteger), ("dA", .double), ("dB", .double), ("dC", .double)]

def coordinate_null : Int := 0
def coordinate_cartesian : Int := 1
def coordinate_cylindrical : Int := 2
def coordinate_geographic : Int := 3

def missing_coordinate (name : String) (value : Option Double) : List Failure :=
  failing value.isNone 21 (name ++ " is NULL or NaN")

/-- An angle in degrees from -180 to 180. The latitude has that range too, as written. -/
def degrees_failures (name : String) (value : Option Double) : List Failure :=
  match value with
  | none => [(21, name ++ " is NULL or NaN")]
  | some number =>
    failing (number.compare (Double.ofInt (-180)) == .lt || number.compare (Double.ofInt 180) == .gt) 21
      (name ++ " is invalid")

def radius_failures (value : Option Double) : List Failure :=
  match value with
  | none => [(21, "dRadius is NULL or NaN")]
  | some number => failing number.is_zero 21 "dRadius is invalid"

/-- The validator the coordinate kind picks. Only the kind with no coordinates looks at the transform. -/
def coordinate_failures (values : List (String × Value)) : List Failure :=
  let first := realOf values "dA"
  let second := realOf values "dB"
  let third := realOf values "dC"
  let kind := integerOf values "bCoord"
  if kind == some coordinate_null then transformFailures values
  else if kind == some coordinate_cartesian then
    missing_coordinate "dX" first ++ missing_coordinate "dY" second ++ missing_coordinate "dZ" third
  else if kind == some coordinate_cylindrical then
    degrees_failures "dTheta" first ++ missing_coordinate "dY" second ++ radius_failures third
  else if kind == some coordinate_geographic then
    degrees_failures "dLatitude" first ++ degrees_failures "dLongitude" second ++ radius_failures third
  else [(99, "bCoord is invalid")]

/-- The matrix of an object with no coordinates: its translation, then its rotation, then its scale. Each cell
is worked in doubles in the order the stock text writes it. `none` when a step is not finite. -/
def matrix_of_transform (position : Triple) (rotation : Quadruple) (scale : Triple) : Option (List Double) := do
  let one := Double.ofInt 1
  let zero := Double.zero
  let twice (left right : Double) : Option Double := ((Double.ofInt 2).multiply left).bind (·.multiply right)
  let less (left right : Option Double) : Option Double := do (← left).subtract (← right)
  let more (left right : Option Double) : Option Double := do (← left).add (← right)
  let x := rotation.x
  let y := rotation.y
  let z := rotation.z
  let w := rotation.w
  let turn_00 ← less (less (some one) (twice y y)) (twice z z)
  let turn_01 ← less (twice x y) (twice z w)
  let turn_02 ← more (twice x z) (twice y w)
  let turn_10 ← more (twice x y) (twice z w)
  let turn_11 ← less (less (some one) (twice x x)) (twice z z)
  let turn_12 ← less (twice y z) (twice x w)
  let turn_20 ← less (twice x z) (twice y w)
  let turn_21 ← more (twice y z) (twice x w)
  let turn_22 ← less (less (some one) (twice x x)) (twice y y)
  pure [← turn_00.multiply scale.x, ← turn_01.multiply scale.y, ← turn_02.multiply scale.z, position.x,
        ← turn_10.multiply scale.x, ← turn_11.multiply scale.y, ← turn_12.multiply scale.z, position.y,
        ← turn_20.multiply scale.x, ← turn_21.multiply scale.y, ← turn_22.multiply scale.z, position.z,
        zero, zero, zero, one]

/-- The matrix of an object at three Cartesian coordinates: a translation and nothing else. -/
def matrix_of_cartesian (first second third : Double) : List Double :=
  let one := Double.ofInt 1
  let zero := Double.zero
  [one, zero, zero, first, zero, one, zero, second, zero, zero, one, third, zero, zero, zero, one]

/-- `call_RMTMatrix_Relative` for a parent that is no terrestrial object: the transform read back from the
object's own matrix. The rotation is taken with the scale still in the matrix and the scale is the length of
each column, so the transform stored is not in general the one sent: a negative scale comes back positive.
`none` when a division is by zero, a root is of a negative number, or a step is not finite; the database then
refuses the call. -/
def transform_of_matrix (cells : List Double) : Option (Triple × Quadruple × Triple) := do
  let cell (row column : Nat) : Double := cells.getD (4 * row + column) Double.zero
  let one := Double.ofInt 1
  let two := Double.ofInt 2
  let four := Double.ofInt 4
  let cell_00 := cell 0 0
  let cell_01 := cell 0 1
  let cell_02 := cell 0 2
  let cell_10 := cell 1 0
  let cell_11 := cell 1 1
  let cell_12 := cell 1 2
  let cell_20 := cell 2 0
  let cell_21 := cell 2 1
  let cell_22 := cell 2 2
  let trace ← (← cell_00.add cell_11).add cell_22
  let greater (left right : Double) : Bool := left.compare right == .gt
  let turned : Double × Double × Double × Double ←
    if trace.is_positive then do
      let step ← one.divide (← (← (← trace.add one).squareRoot).multiply two)
      pure (← (← cell_21.subtract cell_12).multiply step, ← (← cell_02.subtract cell_20).multiply step,
            ← (← cell_10.subtract cell_01).multiply step, ← one.divide (← step.multiply four))
    else if greater cell_00 cell_11 && greater cell_00 cell_22 then do
      let step ← two.multiply (← (← (← (← one.add cell_00).subtract cell_11).subtract cell_22).squareRoot)
      pure (← step.divide four, ← (← cell_01.add cell_10).divide step, ← (← cell_02.add cell_20).divide step,
            ← (← cell_21.subtract cell_12).divide step)
    else if greater cell_11 cell_22 then do
      let step ← two.multiply (← (← (← (← one.add cell_11).subtract cell_00).subtract cell_22).squareRoot)
      pure (← (← cell_01.add cell_10).divide step, ← step.divide four, ← (← cell_12.add cell_21).divide step,
            ← (← cell_02.subtract cell_20).divide step)
    else do
      let step ← two.multiply (← (← (← (← one.add cell_22).subtract cell_00).subtract cell_11).squareRoot)
      pure (← (← cell_02.add cell_20).divide step, ← (← cell_12.add cell_21).divide step, ← step.divide four,
            ← (← cell_10.subtract cell_01).divide step)
  let (x, y, z, w) := turned
  let squares (first second third : Double) : Option Double := do
    (← (← first.multiply first).add (← second.multiply second)).add (← third.multiply third)
  let length ← (← (← squares x y z).add (← w.multiply w)).squareRoot
  let rotation : Quadruple :=
    { x := ← x.divide length, y := ← y.divide length, z := ← z.divide length, w := ← w.divide length }
  let scale : Triple :=
    { x := ← (← squares cell_00 cell_10 cell_20).squareRoot, y := ← (← squares cell_01 cell_11 cell_21).squareRoot,
      z := ← (← squares cell_02 cell_12 cell_22).squareRoot }
  pure ({ x := cell 0 3, y := cell 1 3, z := cell 2 3 }, rotation, scale)

/-- The stock text as written reads two cells of the matrix into each other's place. The model does not; a
planted control does. -/
def with_cells_exchanged (cells : List Double) : List Double :=
  (List.range cells.length).map fun place =>
    cells.getD (if place == 10 then 11 else if place == 11 then 10 else place) Double.zero

/-- `set_RMCObject_RMTObject_Open`: the parent must be a surface. All validators run and their errors accumulate.
The open event carries the transform as sent; the row then keeps the transform read back from its matrix.
With coordinates the ten transform values are checked by nothing, and one that is NULL is refused by the
database. `none` for cylindrical and geographic coordinates that are valid: their matrix is not modelled. -/
def terrestrial_open (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Option Outcome :=
  match call variant data (("twRMCObjectIx", .bigInteger) :: terrestrial_signature) with
  | none => some (notRun map)
  | some values =>
    let parent := (integerOf values "twRMCObjectIx").getD 0
    match writerFailure variant map persona parent classCelestial "twRMCObjectIx", map.celestial? parent with
    | some failure, _ => some (refused variant map [failure])
    | none, none => some (refused variant map [(3, "twRMCObjectIx" ++ variant.unknownSuffix)])
    | none, some above =>
      let failures :=
        nameFailures "Name_wsRMTObjectId" (textOf values "Name_wsRMTObjectId") ++
        failing (integerOf values "Type_bType").isNone 21 "Type_bType is NULL" ++
        failing (integerOf values "Type_bSubtype").isNone 21 "Type_bSubtype is NULL" ++
        flagFailures "Type_bFiction" (integerOf values "Type_bFiction") ++
        failing (variant.terrestrial_requires_surface && above.type != celestial_type_surface) 21
          "Parent's Type_bType must be equal to SURFACE when its parent's class is RMCOBJECT" ++
        ownerFailures (integerOf values "Owner_twRPersonaIx") ++ resourceFailures values ++ boundFailures values ++
        terrestrial_properties_names.flatMap (fun name => flagFailures name (integerOf values name)) ++
        coordinate_failures values
      let kind := (integerOf values "bCoord").getD 0
      if !failures.isEmpty then some (refused variant map failures)
      else if !(missing_failures transformNames values).isEmpty then some (notRun map)
      else if kind == coordinate_cylindrical || kind == coordinate_geographic then none
      else
        let position := tripleOf values "Transform_Position_d"
        let scale := tripleOf values "Transform_Scale_d"
        let cells : Option (List Double) :=
          if kind == coordinate_null then matrix_of_transform position (rotationOf values) scale
          else some (matrix_of_cartesian (real values "dA") (real values "dB") (real values "dC"))
        let read (matrix : List Double) : Option (Triple × Quadruple × Triple) :=
          transform_of_matrix (if variant.terrestrial_matrix_exchanges_cells then with_cells_exchanged matrix else matrix)
        match cells, cells.bind read, advance variant map classCelestial above.index with
        | some matrix, some (kept_position, kept_rotation, kept_scale), some (counter, advanced) =>
          let sent : Terrestrial :=
            { parent_class := classCelestial, parent_index := above.index, index := advanced.next_terrestrial_index,
              event_counter := 0, flags := flagsFull, name := (textOf values "Name_wsRMTObjectId").getD "",
              type := natural values "Type_bType", subtype := natural values "Type_bSubtype",
              fiction := natural values "Type_bFiction", owner := (integerOf values "Owner_twRPersonaIx").getD 0,
              resource := (integerOf values "Resource_qwResource").getD 0,
              resource_name := (textOf values "Resource_sName").getD "",
              resource_reference := (textOf values "Resource_sReference").getD "", position,
              rotation := rotationOf values, scale, bound := tripleOf values "Bound_d",
              lock_to_ground := natural values "Properties_bLockToGround", youth := natural values "Properties_bYouth",
              adult := natural values "Properties_bAdult", avatar := natural values "Properties_bAvatar",
              coordinate := kind.toNat,
              coordinate_a := if kind == coordinate_null then Double.zero else real values "dA",
              coordinate_b := if kind == coordinate_null then Double.zero else real values "dB",
              coordinate_c := if kind == coordinate_null then Double.zero else real values "dC", matrix }
          let kept : Terrestrial :=
            if variant.terrestrial_transform_rewritten then
              { sent with position := kept_position, rotation := kept_rotation, scale := kept_scale }
            else sent
          let inserted :=
            { advanced with terrestrials := advanced.terrestrials ++ [kept],
                            next_terrestrial_index := advanced.next_terrestrial_index + 1 }
          some (answered (inserted.logged classCelestial 13 persona parent)
            [[.columns [("twRMTObjectIx", .ofNat sent.index)]]]
            [{ type := "RMTOBJECT_OPEN", selfClass := classCelestial, selfIndex := above.index,
               childClass := classTerrestrial, childIndex := sent.index, flags := variant.openFlags, counter,
               object := [], child := terrestrial_members sent }])
        | _, _, _ => some (notRun map)

/-- `set_RMCObject_RMTObject_Close`. As with every close, nothing checks that the closed object is a child of
the object the action names, or that the object named is a surface. -/
def terrestrial_close (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  match call variant data [("twRMCObjectIx", .bigInteger), ("twRMTObjectIx_Close", .bigInteger), ("bDeleteAll", .tinyInteger)] with
  | none => notRun map
  | some values =>
    let parent := (integerOf values "twRMCObjectIx").getD 0
    let closed := (integerOf values "twRMTObjectIx_Close").getD 0
    let delete_all := (integerOf values "bDeleteAll").getD 0
    match writerFailure variant map persona parent classCelestial "twRMCObjectIx" with
    | some failure => refused variant map [failure]
    | none =>
      let held := (map.terrestrial_children classTerrestrial closed.toNat).length +
        (map.physicalChildren classTerrestrial closed.toNat).length
      if closed ≤ 0 then refused variant map [(5, "twRMTObjectIx_Close is invalid")]
      else if variant.refusesCloseOfNonEmpty && delete_all == 0 && held > 0 then
        refused variant map [(6, "twRMTObjectIx_Close is not empty")]
      else
        match advance variant map classCelestial parent.toNat, map.terrestrial? closed with
        | some (counter, advanced), some _ =>
          answered ((without_terrestrials variant advanced [closed.toNat]).logged classCelestial 14 persona parent) []
            (if variant.queuesCloseEvent then
              [{ type := variant.terrestrial_close_event_type, selfClass := classCelestial, selfIndex := parent.toNat,
                 childClass := classTerrestrial, childIndex := closed.toNat, flags := eventFlagsClose, counter,
                 object := [], child := [] }]
             else [])
        | _, _ => refused variant map [(-1, "Failed to delete RMTObject")]

/-! ## The service's own actions -/

/-- `RMPObject:info` reads a file the stock settings do not name, and never the database. -/
def physicalInfo (map : Map) : Outcome :=
  { map, result := -2, acknowledgement := (Json.object [("nResult", .ofInt (-2))]).render, events := [] }

def unanswerable (map : Map) : Outcome :=
  { map, result := -1, acknowledgement := (Json.object [("nResult", .ofInt (-1))]).render, events := [] }

/-- `subscribe` runs the class's `update` with `twObjectIx` as its index. On success the result sets go out as
`recover` and the acknowledgement is empty; on failure the acknowledgement is the procedure's. The class may be
the number or its text. Which objects a session is subscribed to is the session's, not the map's. `none` for a
terrestrial object that is there: its read is not modelled. -/
def subscribe (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Option Outcome :=
  let key :=
    match lastMember data "wClass_Object" with
    | some (.number value) => value.toJavaScript
    | some (.string value) => value
    | _ => ""
  let renamed (parameter : String) : List (String × Json) :=
    match lastMember data "twObjectIx" with
    | some value => [(parameter, value)]
    | none => []
  let read : Option Outcome :=
    if key == "70" then some (rootUpdate variant map persona (renamed "twRMRootIx"))
    else if key == "71" then some (celestial_update variant map persona (renamed "twRMCObjectIx"))
    else if key == "72" then some (absentUpdate variant map persona (renamed "twRMTObjectIx") "twRMTObjectIx" "TObject")
    else if key == "73" then some (physicalUpdate variant map persona (renamed "twRMPObjectIx"))
    else none
  let terrestrial_there : Bool :=
    match (call variant (renamed "twRMTObjectIx") [("twRMTObjectIx", .bigInteger)]).bind (integerOf · "twRMTObjectIx") with
    | some index => persona ≥ 0 && (map.terrestrial? index).isSome
    | none => false
  if key == "72" && terrestrial_there then none
  else
    match read with
    | none => some (unanswerable map)
    | some outcome =>
      if outcome.result == 0 then
        some { outcome with acknowledgement := acknowledgementText 0 [], recover := some outcome.acknowledgement }
      else some outcome

/-- `unsubscribe` ends the subscription, which the session holds, and reads nothing. -/
def unsubscribe (map : Map) : Outcome := answered map [] []

/-! ## Every stock action -/

/-- The 56 handler actions with `login` and `logout`, and whether this model runs each. -/
def actions : List (String × Bool) :=
  [("subscribe", true), ("unsubscribe", true),
   ("RMRoot:update", true), ("RMRoot:name", true), ("RMRoot:owner", true), ("RMRoot:rmcobject_close", true),
   ("RMRoot:rmcobject_open", true), ("RMRoot:rmpobject_close", true), ("RMRoot:rmpobject_open", true),
   ("RMRoot:rmtobject_close", false), ("RMRoot:rmtobject_open", false),
   ("RMCObject:update", true), ("RMCObject:search", true), ("RMCObject:info", true), ("RMCObject:bound", true),
   ("RMCObject:name", true), ("RMCObject:orbit", true), ("RMCObject:owner", true),
   ("RMCObject:properties", true), ("RMCObject:resource", true), ("RMCObject:rmcobject_close", true),
   ("RMCObject:rmcobject_open", true), ("RMCObject:rmtobject_close", true), ("RMCObject:rmtobject_open", true),
   ("RMCObject:position", true), ("RMCObject:precession", true), ("RMCObject:ring", true),
   ("RMCObject:rotation", true), ("RMCObject:scale", true), ("RMCObject:spin", true), ("RMCObject:type", true),
   ("RMTObject:update", false), ("RMTObject:search", false), ("RMTObject:info", false), ("RMTObject:bound", false),
   ("RMTObject:name", false), ("RMTObject:owner", false), ("RMTObject:properties", false),
   ("RMTObject:resource", false), ("RMTObject:rmpobject_close", false), ("RMTObject:rmpobject_open", false),
   ("RMTObject:rmtobject_close", false), ("RMTObject:rmtobject_open", false), ("RMTObject:transform", false),
   ("RMTObject:type", false),
   ("RMPObject:update", true), ("RMPObject:info", true), ("RMPObject:bound", true), ("RMPObject:name", true),
   ("RMPObject:owner", true), ("RMPObject:resource", true), ("RMPObject:rmpobject_close", true),
   ("RMPObject:rmpobject_open", true), ("RMPObject:parent", true), ("RMPObject:transform", true),
   ("RMPObject:type", true),
   ("login", false), ("logout", false)]

/-- One action. `none` is a stock action this model does not run yet, or one of the two cases of a modelled action
it does not answer. A name that is no stock action is answered as the service answers an unknown event. -/
def run (variant : Variant) (map : Map) (persona : Int) (action : String) (data : List (String × Json)) :
    Option Outcome :=
  match action with
  | "subscribe" => subscribe variant map persona data
  | "unsubscribe" => some (unsubscribe map)
  | "RMRoot:update" => some (rootUpdate variant map persona data)
  | "RMRoot:name" => some (rootName variant map persona data)
  | "RMRoot:owner" => some (rootOwner variant map persona data)
  | "RMRoot:rmcobject_open" => some (celestial_open variant map persona data classRoot "twRMRootIx")
  | "RMRoot:rmcobject_close" => some (celestial_close variant map persona data classRoot "twRMRootIx")
  | "RMCObject:update" => some (celestial_update variant map persona data)
  | "RMCObject:search" => some (celestial_search variant map data)
  | "RMCObject:info" => some (celestial_info variant map)
  | "RMCObject:bound" => some (celestial_bound variant map persona data)
  | "RMCObject:name" => some (celestial_name variant map persona data)
  | "RMCObject:orbit" => some (celestial_orbit variant map persona data)
  | "RMCObject:owner" => some (celestial_owner variant map persona data)
  | "RMCObject:properties" => some (celestial_properties variant map persona data)
  | "RMCObject:resource" => some (celestial_resource variant map persona data)
  | "RMCObject:rmcobject_close" => some (celestial_close variant map persona data classCelestial "twRMCObjectIx")
  | "RMCObject:rmcobject_open" => some (celestial_open variant map persona data classCelestial "twRMCObjectIx")
  | "RMCObject:rmtobject_close" => some (terrestrial_close variant map persona data)
  | "RMCObject:rmtobject_open" => terrestrial_open variant map persona data
  | "RMCObject:position" => some (celestial_position variant map persona data)
  | "RMCObject:precession" => some (celestial_precession variant map persona data)
  | "RMCObject:ring" => some (celestial_ring variant map persona data)
  | "RMCObject:rotation" => some (celestial_rotation variant map persona data)
  | "RMCObject:scale" => some (celestial_scale variant map persona data)
  | "RMCObject:spin" => some (celestial_spin variant map persona data)
  | "RMCObject:type" => some (celestial_type variant map persona data)
  | "RMRoot:rmpobject_open" => some (physicalOpen variant map persona data classRoot "twRMRootIx")
  | "RMRoot:rmpobject_close" => some (physicalClose variant map persona data classRoot "twRMRootIx")
  | "RMPObject:update" => some (physicalUpdate variant map persona data)
  | "RMPObject:info" => some (physicalInfo map)
  | "RMPObject:bound" => some (physicalBound variant map persona data)
  | "RMPObject:name" => some (physicalName variant map persona data)
  | "RMPObject:owner" => some (physicalOwner variant map persona data)
  | "RMPObject:resource" => some (physicalResource variant map persona data)
  | "RMPObject:rmpobject_close" => some (physicalClose variant map persona data classPhysical "twRMPObjectIx")
  | "RMPObject:rmpobject_open" => some (physicalOpen variant map persona data classPhysical "twRMPObjectIx")
  | "RMPObject:parent" => some (physicalParent variant map persona data)
  | "RMPObject:transform" => some (physicalTransform variant map persona data)
  | "RMPObject:type" => some (physicalType variant map persona data)
  | _ => if actions.any (·.1 == action) then none else some (unanswerable map)

end SpatialFabric.Map
