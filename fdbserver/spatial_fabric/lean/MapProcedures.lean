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
# The stock procedures, first slice

Each Socket.IO action as a total function from the map, the session's persona and the request's members to
the new map, the acknowledgement and the events. Written from `design/stock/physical.md`, `root.md` and
`service.md`; nothing else is a source of behaviour.

Modelled: the eleven `RMPObject:*` actions, `RMRoot:update`, `:name`, `:owner`, `:rmpobject_open`,
`:rmpobject_close`, and `subscribe` and `unsubscribe` as far as the database is concerned. The map of this slice
holds no celestial or terrestrial object, so a read or a parent of class 71 or 72 finds nothing.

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

Rule 2 was not applied where the vendor's pages disagree among themselves and the stock files settle on the
code: the `twEventIz` an event carries is the counter before the increment (`physical.md` 11.2 D3), event names
and error numbers are the code's (D4, D5), and a close queues one event (`root.md` 11.3 item 4).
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
  | .text limit => if number.toJavaScript.length ≤ limit then some (.text number.toJavaScript) else none

/-- One member as one parameter. `none` is a call that is not made or that the database refuses before the
procedure runs; both are answered -1 with no result set, so they are not told apart. A number, a string and
`null` are accepted; a missing member, a boolean, an array and an object are not. -/
def convert (variant : Variant) (kind : Kind) : Json → Option Value
  | .null => some .null
  | .number number => convertNumber kind number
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

def Map.counter (map : Map) (objectClass index : Nat) : Option Nat :=
  if objectClass == classRoot then (map.root? index).map (·.eventCounter)
  else if objectClass == classPhysical then (map.physical? index).map (·.eventCounter)
  else none

def Map.logged (map : Map) (objectClass operation : Nat) (persona index : Int) : Map :=
  if objectClass == classRoot then { map with rootLog := map.rootLog ++ [{ operation, persona, index }] }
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
      else map.changePhysical index fun object => { object with eventCounter := object.eventCounter + step })

/-- `call_<Class>_Validate`: the first of four checks that fails. -/
def writerFailure (variant : Variant) (map : Map) (persona index : Int) (objectClass : Nat) (parameter : String) :
    Option Failure :=
  let found := if objectClass == classRoot then (map.root? index).isSome else (map.physical? index).isSome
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
          [[.object (rootText root flagsFull)], [], [],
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

/-- `set_RMPObject_Parent`: a close on the old parent, the move, an open on the new parent, in that order.
Nothing checks for a cycle, and the stock behaviour is kept: an object may be moved under itself or under its
own descendant. The object's own counter, transform and descendants are untouched. -/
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
        else if newClass == some (classTerrestrial : Int) then some "twObjectIx is invalid"
        else if newClass == some (classPhysical : Int) then
          if known fun value => (map.physical? value).isSome then none else some "twObjectIx is invalid"
        else some "wClass is invalid"
      match failure, newClass, newIndex with
      | some message, _, _ => refused variant map [(99, message)]
      | none, some parentClass, some parentIndex =>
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

/-! ## The service's own actions -/

/-- `RMPObject:info` reads a file the stock settings do not name, and never the database. -/
def physicalInfo (map : Map) : Outcome :=
  { map, result := -2, acknowledgement := (Json.object [("nResult", .ofInt (-2))]).render, events := [] }

def unanswerable (map : Map) : Outcome :=
  { map, result := -1, acknowledgement := (Json.object [("nResult", .ofInt (-1))]).render, events := [] }

/-- `subscribe` runs the class's `update` with `twObjectIx` as its index. On success the result sets go out as
`recover` and the acknowledgement is empty; on failure the acknowledgement is the procedure's. The class may be
the number or its text. Which objects a session is subscribed to is the session's, not the map's. -/
def subscribe (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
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
    else if key == "71" then some (absentUpdate variant map persona (renamed "twRMCObjectIx") "twRMCObjectIx" "CObject")
    else if key == "72" then some (absentUpdate variant map persona (renamed "twRMTObjectIx") "twRMTObjectIx" "TObject")
    else if key == "73" then some (physicalUpdate variant map persona (renamed "twRMPObjectIx"))
    else none
  match read with
  | none => unanswerable map
  | some outcome =>
    if outcome.result == 0 then
      { outcome with acknowledgement := acknowledgementText 0 [], recover := some outcome.acknowledgement }
    else outcome

/-- `unsubscribe` ends the subscription, which the session holds, and reads nothing. -/
def unsubscribe (map : Map) : Outcome := answered map [] []

/-! ## Every stock action -/

/-- The 56 handler actions with `login` and `logout`, and whether this model runs each. -/
def actions : List (String × Bool) :=
  [("subscribe", true), ("unsubscribe", true),
   ("RMRoot:update", true), ("RMRoot:name", true), ("RMRoot:owner", true), ("RMRoot:rmcobject_close", false),
   ("RMRoot:rmcobject_open", false), ("RMRoot:rmpobject_close", true), ("RMRoot:rmpobject_open", true),
   ("RMRoot:rmtobject_close", false), ("RMRoot:rmtobject_open", false),
   ("RMCObject:update", false), ("RMCObject:search", false), ("RMCObject:info", false), ("RMCObject:bound", false),
   ("RMCObject:name", false), ("RMCObject:orbit", false), ("RMCObject:owner", false),
   ("RMCObject:properties", false), ("RMCObject:resource", false), ("RMCObject:rmcobject_close", false),
   ("RMCObject:rmcobject_open", false), ("RMCObject:rmtobject_close", false), ("RMCObject:rmtobject_open", false),
   ("RMCObject:position", false), ("RMCObject:precession", false), ("RMCObject:ring", false),
   ("RMCObject:rotation", false), ("RMCObject:scale", false), ("RMCObject:spin", false), ("RMCObject:type", false),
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

/-- One action. `none` is a stock action this model does not run yet. A name that is no stock action is
answered as the service answers an unknown event. -/
def run (variant : Variant) (map : Map) (persona : Int) (action : String) (data : List (String × Json)) :
    Option Outcome :=
  match action with
  | "subscribe" => some (subscribe variant map persona data)
  | "unsubscribe" => some (unsubscribe map)
  | "RMRoot:update" => some (rootUpdate variant map persona data)
  | "RMRoot:name" => some (rootName variant map persona data)
  | "RMRoot:owner" => some (rootOwner variant map persona data)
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
