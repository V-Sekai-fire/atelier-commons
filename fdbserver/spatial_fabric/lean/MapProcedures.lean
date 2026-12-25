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
import MapTrigonometry

/-!
# The stock procedures

Each Socket.IO action as a function from the map, the session's persona and the request's members to the new
map, the acknowledgement and the events. Written from `design/stock/physical.md`, `celestial.md`,
`terrestrial.md`, `matrix.md`, `root.md`, `search.md` and `service.md`; nothing else is a source of behaviour.

Modelled: all 58 stock actions. The nine `RMRoot:*`, the twenty `RMCObject:*`, the fourteen `RMTObject:*` and the
eleven `RMPObject:*` actions; `subscribe` and `unsubscribe` as far as the database is concerned; `login` and
`logout` as far as they change who the session is.

One thing the model does not work out, and says so by giving no outcome. A terrestrial object placed by
cylindrical or geographic coordinates needs a sine and a cosine, and a search from a place needs an arcsine. Each
is the host's own operation (`MapTrigonometry`), which the model holds at the arguments of a table and nowhere
else: an action that needs one at another argument is not answered.

An action is one transaction: an answer other than success leaves the map as it was.

## Where a rule of `design/stock/README.md` decided

| Rule | What the model does | Where |
| --- | --- | --- |
| 1 | `RMPObject:owner` succeeds: owner stored, no event, counter unmoved | `physical.md` 6.5, 8 B1 |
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
| 1 | `RMTObject:owner` succeeds as the other three owner changes do | `terrestrial.md` 10.5, 14 item 5 |
| 1 | `RMTObject:rmpobject_close` refuses a physical object that holds another unless all is to be deleted, and one that is not there is `Failed to delete RMPObject` | `terrestrial.md` 10.10, 14 items 6 and 10 |
| 1 | A close through a root queues `RMTOBJECT_CLOSE`, in upper case | `root.md` 6.7, 9 B3 |
| 1 | `RMTObject:search` searches a known object, answers 0 or -2, and its factor is a signed power of four | `terrestrial.md` 12, 14 items 1 to 3; `search.md` 5 S1 to S3, S8 |
| 1 | A search from a place measures the distance along the sphere and reports it; with no place every distance is the radius | `terrestrial.md` 14 item 4; `search.md` 5 S6 |
| 1 | `login` takes the key as a string alone, not whatever JavaScript's `==` turns into it | `service.md` 6 |
| 2 | `RMTObject:search` finds only what is under the object, and not the object itself | `terrestrial.md` D.1 item 4a; `search.md` 10.1 S4 |
| 2 | `RMTObject:search` finds parcels and no sector, where the stock text of the other dialect finds sectors too | `terrestrial.md` D.1 items 4b and 4c; `search.md` 10.2 D2 |
| 3 | The latitude and a cylinder's angle are held to -180 to 180 | `terrestrial.md` 6.9, 6.10, D.2 |
| 3 | Three coordinates of any kind are a place in the top terrestrial object's frame, whatever the parent | `matrix.md` 9 item 2, D.3 items 2 and 3 |
| 3 | The rotation is read from a matrix with its scale still in it | `matrix.md` 9 item 1, D.1 |
| 3 | An event carries the transform sent, and the row keeps the one read back from its matrix | `terrestrial.md` 7.8, 7.9, D.2 |
| 3 | What is under an object does not move when the object is given a new transform | `matrix.md` 6.3, 9 item 6 |
| 3 | A terrestrial close through an object that is not the parent, or of the object the action names itself, succeeds | `terrestrial.md` 10.8, 14 second list item 4 |
| 3 | A search's rows are numbered from 0, as the one stock text that can run numbers them | `search.md` 5 S9 |
| 3 | A search from a place is refused, with -1, when one object it would measure to has a matrix with no origin: the stock mode makes the division by zero an error | `terrestrial.md` 2.9; `search.md` 3.2 |
| 3 | A physical object that is above itself cannot be closed: the call is refused, with -1 | `physical.md` 8 U2 |
| 3 | An object with another 1000 levels below it cannot be closed: the call is refused, with -1. Each class under it is counted by itself | `measured.md`, Where the model was wrong, item 5 |
| 3 | A celestial open refused for its colour has used the index it would have been given | `celestial.md` 2.2 |
| 8 | A string given for a number, and a number given for a text, are refused with -1: nothing is converted | `service.md` 4.3; `root.md` 0.3 |
| 8 | `subscribe` takes the class as a number alone, not as its text | `service.md` 3.2 |
| 9 | No row is written to a log of changes | `root.md`, `physical.md`, `celestial.md` and `terrestrial.md`, wherever a log is named |
| 4 | A parcel holding only physical objects, an attachment point holding nothing, a terrestrial type from 0 to 11, finite coordinates: not enforced | `terrestrial.md` D.3 items 10 to 13 |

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
  trigonometry : Trigonometry := host_trigonometry
  terrestrial_under_root_needs_surface : Bool := false
  terrestrial_type_held_to_parent : Bool := true
  terrestrial_composes_with_parent : Bool := true
  coordinates_in_parent_frame : Bool := false
  transform_relative_to_parent : Bool := true
  transform_event_carries_kept : Bool := false
  parcel_lists_physical_children : Bool := true
  terrestrial_properties_checked : Bool := true
  subtype_attachment_fixed : Bool := true
  physical_requires_parcel : Bool := true
  physical_close_counts_physical_children : Bool := true
  physical_close_failure_message : String := "Failed to delete RMPObject"
  terrestrial_info_result : Int := -2
  terrestrial_search_takes_sectors : Bool := false
  terrestrial_search_takes_parcels : Bool := true
  search_order_base : Nat := 0
  search_distance_exchanged : Bool := false
  close_of_cycle_refused : Bool := true
  close_rounds : Nat := 1000
  failed_open_consumes_index : Bool := true
  search_refuses_no_origin : Bool := true
  numeric_string_taken_as_number : Bool := false
  number_taken_as_text : Bool := false
  transform_writes_inverse : Bool := true
  login_sends_token : Bool := true
  failed_login_ends_session : Bool := false
  logout_ends_session : Bool := true

def stock : Variant := {}

/-- What an action gives back. `recover` is the payload `subscribe` pushes before it acknowledges. `persona` is
the persona the session has after a `login` or a `logout` that sets it; no other action does. -/
structure Outcome where
  map : Map
  result : Int
  acknowledgement : String
  events : List String
  recover : Option String := none
  persona : Option Int := none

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
procedure runs; both are answered -1 with no result set, so they are not told apart. A member is of the type
JavaScript's `typeof` gives it and nothing is converted: a number is taken for a number, a string for a text,
and `null` for either. A string for a number, a number for a text, a missing member, a boolean, an array and an
object are not taken. A number too large for a single is refused by the database. -/
def convert (variant : Variant) (kind : Kind) : Json → Option Value
  | .null => some .null
  | .number number =>
    match kind with
    | .single => if variant.properties_rounded_to_single then convertNumber kind number else some (.real number)
    -- The service sends a number as JavaScript writes it, and it writes the double -2^63 as
    -- -9223372036854776000, which no parameter holds (measured).
    | .bigInteger => if number.rounded ≤ -9223372036854775808 then none else convertNumber kind number
    | .text _ => if variant.number_taken_as_text then convertNumber kind number else none
    | _ => convertNumber kind number
  | .string text =>
    match kind with
    | .text limit =>
      let stored := if variant.doublesApostrophes then text.replace "'" "''" else text
      if stored.length ≤ limit then some (.text stored) else none
    | _ => if variant.numeric_string_taken_as_number then (Double.ofDecimal text).bind (convertNumber kind) else none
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
    else if objectClass == classTerrestrial then (map.terrestrial? index).isSome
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

/-- The one terrestrial type under which a physical object may be put. -/
def terrestrial_type_parcel : Nat := 11

/-- `storedSubtype` is the object's own subtype, and `none` for an object being opened. `parent` is the object's
parent, or the one it is opened under: a terrestrial parent must be a parcel, and one that is not there is held
to nothing. -/
def typeFailures (variant : Variant) (map : Map) (parent : Nat × Nat) (storedSubtype : Option Nat)
    (values : List (String × Value)) : List Failure :=
  failing (integerOf values "Type_bType").isNone 21 "Type_bType is NULL" ++
  (match integerOf values "Type_bSubtype", storedSubtype with
   | none, _ => failing true 21 "Type_bSubtype is NULL"
   | some subtype, some stored =>
     failing ((subtype == 255) != (stored == subtypeAttachment)) 21 "Type_bSubtype can't change to or from 255"
   | some _, none => []) ++
  flagFailures "Type_bFiction" (integerOf values "Type_bFiction") ++
  flagFailures "Type_bMovable" (integerOf values "Type_bMovable") ++
  (match if parent.1 == classTerrestrial then map.terrestrial? parent.2 else none with
   | some above =>
     failing (variant.physical_requires_parcel && above.type != terrestrial_type_parcel) 21
       "Parent's Type_bType must be equal to PARCEL when its parent's class is RMTOBJECT"
   | none => [])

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

/-! ## Attribute setters -/

/-- The six `set_RMPObject_<Attribute>` procedures but for the owner: validate the object, validate the values,
advance the counter, change the row, queue one event built from the arguments. -/
def physicalSetter (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json))
    (signature : List (String × Kind))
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
          answered (advanced.changePhysical object.index (change values)) []
            [{ type, selfClass := classPhysical, selfIndex := object.index, childClass := 0, childIndex := 0,
               flags := eventFlagsChange, counter, object := members, child := [] }]

def physicalName (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  physicalSetter variant map persona data [("Name_wsRMPObjectId", .text 48)]
    (fun _ values => nameFailures "Name_wsRMPObjectId" (textOf values "Name_wsRMPObjectId"))
    (fun values object => { object with name := (textOf values "Name_wsRMPObjectId").getD "" })
    (fun _ values => ("NAME", [("wsName", .string ((textOf values "Name_wsRMPObjectId").getD ""))]))

def physicalType (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  physicalSetter variant map persona data typeSignature
    (fun object values =>
      typeFailures variant map (object.parentClass, object.parentIndex) (some object.subtype) values)
    (fun values object =>
      { object with type := natural values "Type_bType", subtype := natural values "Type_bSubtype",
                    fiction := natural values "Type_bFiction", movable := natural values "Type_bMovable" })
    (fun _ values =>
      ("TYPE", typeMembers (natural values "Type_bType") (natural values "Type_bSubtype")
        (natural values "Type_bFiction") (natural values "Type_bMovable")))

/-- The event's form follows the subtype the object already has: an attachment point sends `sAttachment`. -/
def physicalResource (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  physicalSetter variant map persona data resourceSignature
    (fun _ values => resourceFailures values)
    (fun values object =>
      { object with resource := (integerOf values "Resource_qwResource").getD 0,
                    resourceName := (textOf values "Resource_sName").getD "",
                    resourceReference := (textOf values "Resource_sReference").getD "" })
    (fun object values =>
      ("RESOURCE", resourceMembers object.subtype ((integerOf values "Resource_qwResource").getD 0)
        ((textOf values "Resource_sName").getD "") ((textOf values "Resource_sReference").getD "")))

def physicalTransform (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  physicalSetter variant map persona data transformSignature
    (fun _ values => transformFailures values)
    (fun values object =>
      { object with position := tripleOf values "Transform_Position_d", rotation := rotationOf values,
                    scale := tripleOf values "Transform_Scale_d" })
    (fun _ values =>
      ("TRANSFORM", transformMembers (tripleOf values "Transform_Position_d") (rotationOf values)
        (tripleOf values "Transform_Scale_d")))

def physicalBound (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  physicalSetter variant map persona data boundSignature
    (fun _ values => boundFailures values)
    (fun values object => { object with bound := tripleOf values "Bound_d" })
    (fun _ values => ("BOUND", [("dd3Bound", tripleJson (tripleOf values "Bound_d"))]))

/-- What a change of owner does once it is validated, for either class. As written the stock procedure cannot
succeed; this is what its text and the vendor's pages mean: the owner is stored, no event is queued
and the counter stays. The two variants are the defects a control plants. -/
def ownerChange (variant : Variant) (map : Map) (index : Int) (objectClass : Nat) (owner : Int)
    (stored : Map) : Outcome :=
  if variant.ownerChangeFailsAtPush then refused variant map [(-9, "Failed to push events")]
  else if variant.ownerChangeQueuesEvent then
    match advance variant stored objectClass index.toNat with
    | none => refused variant map [(-1, "Failed to update owner")]
    | some (counter, advanced) =>
      answered advanced []
        [{ type := "OWNER", selfClass := objectClass, selfIndex := index.toNat, childClass := 0, childIndex := 0,
           flags := eventFlagsChange, counter, object := [("twRPersonaIx", .ofInt owner)], child := [] }]
  else answered stored [] []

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
        ownerChange variant map index classPhysical owner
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
        answered (advanced.changeRoot index.toNat fun root => { root with name }) []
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
        ownerChange variant map index classRoot owner (map.changeRoot index.toNat fun root => { root with owner })

/-! ## Open and close -/

/-- `set_RMRoot_RMPObject_Open`, `set_RMTObject_RMPObject_Open` and `set_RMPObject_RMPObject_Open`: all six
validators run and their errors accumulate; then the parent's counter advances, the row is made, and one open
event names the new child. A terrestrial parent must be a parcel. -/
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
        nameFailures "Name_wsRMPObjectId" (textOf values "Name_wsRMPObjectId") ++
        typeFailures variant map (parentClass, parent.toNat) none values ++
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
          answered inserted [[.opened object.index]]
            [{ type := "RMPOBJECT_OPEN", selfClass := parentClass, selfIndex := parent.toNat,
               childClass := classPhysical, childIndex := object.index, flags := variant.openFlags, counter,
               object := [], child := physicalMembers object }]

/-- Whether a physical object is above itself, which a move can make it. `fuel` is the number of objects. -/
def above_itself (map : Map) (index : Nat) : Nat → Nat → Bool
  | 0, _ => false
  | fuel + 1, at_index =>
    match map.physical? at_index with
    | some object =>
      object.parentClass == classPhysical &&
        (object.parentIndex == index || above_itself map index fuel object.parentIndex)
    | none => false

/-- An object and every physical object under it. A set, so a map with a cycle still ends. -/
def subtree (map : Map) : Nat → List Nat → List Nat
  | 0, members => members
  | fuel + 1, members =>
    let more := (map.physicals.filter fun object =>
      object.parentClass == classPhysical && members.contains object.parentIndex && !members.contains object.index).map
        (·.index)
    if more.isEmpty then members else subtree map fuel (members ++ more)

/-- Whether gathering what is under these objects ends within `rounds` rounds. Each round of the stock recursive query
finds the children of what the round before it found. The round after the last allowed one refuses the call, and it
does so though it would find nothing. -/
def gathered_within (children : List Nat → List Nat) : Nat → List Nat → Bool
  | _, [] => true
  | 0, _ => false
  | rounds + 1, level => gathered_within children rounds (children level)

def physicals_under (map : Map) (parent_class : Nat) (parents : List Nat) : List Nat :=
  (map.physicals.filter fun object => object.parentClass == parent_class && parents.contains object.parentIndex).map
    (·.index)

/-- `set_RMRoot_RMPObject_Close`, `set_RMTObject_RMPObject_Close` and `set_RMPObject_RMPObject_Close`. Nothing
checks that the closed object is a child of the object the action names, and the stock behaviour is kept: any
physical object closes, with its subtree, and the one event is on the object named. A terrestrial parent counts
the physical children as the others do, where the stock text counts rows of another table and so refuses nothing.

An object that is above itself cannot be closed. The stock text gathers what is under the object by a query that
follows children and never asks whether it has been there, so on a cycle it does not end: the database stops it
after 1000 rounds and refuses the call (`physical.md` 8 U2, measured). It does the same to a tree that ends and is
too deep. -/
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
          (parentClass != classTerrestrial || variant.physical_close_counts_physical_children) &&
          !(map.physicalChildren classPhysical closed.toNat).isEmpty then
        refused variant map [(6, "twRMPObjectIx_Close is not empty")]
      else if (if above_itself map closed.toNat map.physicals.length closed.toNat then variant.close_of_cycle_refused
          else !gathered_within (physicals_under map classPhysical) variant.close_rounds [closed.toNat]) then
        notRun map
      else
        match advance variant map parentClass parent.toNat, map.physical? closed with
        | some (counter, advanced), some _ =>
          let doomed :=
            if variant.deletesDescendants then subtree advanced advanced.physicals.length [closed.toNat]
            else [closed.toNat]
          let deleted := { advanced with physicals := advanced.physicals.filter fun object => !doomed.contains object.index }
          answered deleted []
            (if variant.queuesCloseEvent then
              [{ type := "RMPOBJECT_CLOSE", selfClass := parentClass, selfIndex := parent.toNat,
                 childClass := classPhysical, childIndex := closed.toNat, flags := eventFlagsClose, counter,
                 object := [], child := [] }]
             else [])
        | _, _ =>
          refused variant map
            [(-1, if parentClass == classTerrestrial then variant.physical_close_failure_message
                  else "Failed to delete RMPObject")]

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
            answered opened []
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

/-- An origin lies from zero to the size of the period. With no period it is not compared. The one period that
has no size, the most negative whole number the database holds, reaches no procedure: `convert` refuses it as a
number, and a string is no number. -/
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
validate the values, advance the counter, change the row, queue one event read from the row as changed.
`failures_of` gives `none` where the database itself refuses the call. -/
def celestial_setter (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json))
    (signature : List (String × Kind))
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
            answered (advanced.change_celestial object.index (change values))
              []
              [{ type, selfClass := classCelestial, selfIndex := object.index, childClass := 0, childIndex := 0,
                 flags := eventFlagsChange, counter, object := members, child := [] }]

def celestial_name (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  celestial_setter variant map persona data [("Name_wsRMCObjectId", .text 48)]
    (fun _ values =>
      some (nameFailures "Name_wsRMCObjectId" (textOf values "Name_wsRMCObjectId") ++
        failing (variant.refuses_empty_name && textOf values "Name_wsRMCObjectId" == some "") 21
          "Name_wsRMCObjectId is invalid"))
    (fun values object => { object with name := (textOf values "Name_wsRMCObjectId").getD "" })
    (fun object => ("NAME", [("wsName", .string object.name)]))

/-- The event's form follows the subtype the object has: an attachment point sends `sAttachment`. -/
def celestial_resource (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  celestial_setter variant map persona data resourceSignature
    (fun _ values => some (resourceFailures values))
    (fun values object =>
      { object with resource := (integerOf values "Resource_qwResource").getD 0,
                    resource_name := (textOf values "Resource_sName").getD "",
                    resource_reference := (textOf values "Resource_sReference").getD "" })
    (fun object =>
      ("RESOURCE", resourceMembers (if variant.resource_event_follows_subtype then object.subtype else 0)
        object.resource object.resource_name object.resource_reference))

def celestial_bound (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  celestial_setter variant map persona data boundSignature
    (fun _ values =>
      some (if variant.refuses_negative_bound then boundFailures values else missing_failures boundNames values))
    (fun values object => { object with bound := tripleOf values "Bound_d" })
    (fun object => ("BOUND", [("dd3Bound", tripleJson object.bound)]))

/-- The brightness and the reflectivity of an object in orbit are its orbit's axis, and stay. The event carries
the mass, the gravity, the colour and the whole placement. -/
def celestial_properties (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  celestial_setter variant map persona data celestial_properties_signature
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
  celestial_setter variant map persona data (doubles position_names)
    (fun object values => some (placement_class_failures object ++ missing_failures position_names values))
    (fun values object =>
      { leaving_orbit variant object with period := 0, origin := 0, orbit_spin_a := Double.zero,
                                          orbit_spin_b := Double.zero,
                                          position := triple_of_names values position_names })
    (placement_event variant "POSITION")

def celestial_spin (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  celestial_setter variant map persona data
    ([("Spin_dttxPeriod", .bigInteger), ("Spin_dttxOrigin", .bigInteger)] ++ doubles position_names)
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
      ("Orbit_dB", .double)] ++ doubles orbit_precession_names ++ doubles orbit_axis_names)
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
  celestial_setter variant map persona data (doubles precession_names)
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
  celestial_setter variant map persona data (doubles ["Ring_dInner", "Ring_dOuter"])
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
  celestial_setter variant map persona data (doubles rotation_names)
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
  celestial_setter variant map persona data (doubles scale_names)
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
        ownerChange variant map index classCelestial owner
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
    celestial_setter variant map persona data celestial_type_signature (fun _ _ => some [])
      (fun values object =>
        { object with type := natural values "Type_bType", subtype := natural values "Type_bSubtype",
                      fiction := natural values "Type_bFiction" })
      (fun object => ("TYPE", celestial_type_members object.type object.subtype object.fiction))

/-! ## Celestial objects: open and close -/

/-- `set_RMRoot_RMCObject_Open` and `set_RMCObject_RMCObject_Open`: the eight validators all run and their
errors accumulate, and the placement is checked when they found nothing; then the parent's counter advances,
the row is made, and one open event names the new child. A colour too large for the text of the event to be
made is refused by the database, and by then the row has been given its index: nothing of the object is kept,
but the index is not given out again (`celestial.md` 2.2, measured). -/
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
      else if color_whole (real values "Properties_fColor") > color_limit then
        notRun (if variant.failed_open_consumes_index then
                  { map with next_celestial_index := map.next_celestial_index + 1 }
                else map)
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
          answered inserted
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
under any of those. No event is made for them. -/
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

/-- Whether the stock database gathers these terrestrial objects with all under them: the terrestrial ones, then the
physical ones under any of those, each counted from its own first level. -/
def terrestrials_gathered (variant : Variant) (map : Map) (first : List Nat) : Bool :=
  let below (parents : List Nat) : List Nat :=
    (map.terrestrials.filter fun object =>
      object.parent_class == classTerrestrial && parents.contains object.parent_index).map (·.index)
  gathered_within below variant.close_rounds first &&
    gathered_within (physicals_under map classPhysical) variant.close_rounds
      (physicals_under map classTerrestrial (terrestrial_subtree map map.terrestrials.length first))

/-- Whether it gathers this celestial object with all under it: the celestial ones, then the other two classes. -/
def celestials_gathered (variant : Variant) (map : Map) (closed : Nat) : Bool :=
  let below (parents : List Nat) : List Nat :=
    (map.celestials.filter fun object =>
      object.parent_class == classCelestial && parents.contains object.parent_index).map (·.index)
  gathered_within below variant.close_rounds [closed] &&
    terrestrials_gathered variant map
      (let gathered := celestial_subtree map map.celestials.length [closed]
       (map.terrestrials.filter fun object =>
         object.parent_class == classCelestial && gathered.contains object.parent_index).map (·.index))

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
      else if !celestials_gathered variant map closed.toNat then notRun map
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
          answered deleted []
            (if variant.queuesCloseEvent then
              [{ type := "RMCOBJECT_CLOSE", selfClass := parent_class, selfIndex := parent.toNat,
                 childClass := classCelestial, childIndex := closed.toNat, flags := eventFlagsClose, counter,
                 object := [], child := [] }]
             else [])
        | _, _ => refused variant map [(-1, "Failed to delete RMCObject")]

/-! ## Terrestrial objects: matrices

Every object keeps the matrix that takes its own frame to the frame of the top terrestrial object, and the
inverse of it. Each cell is worked in doubles in the order the stock text writes it, one rounding an operation.
`none` is a step that is not finite: the database then refuses the call. -/

def terrestrial_properties_names : List String :=
  ["Properties_bLockToGround", "Properties_bYouth", "Properties_bAdult", "Properties_bAvatar"]

def coordinate_signature : List (String × Kind) :=
  [("bCoord", .tinyInteger), ("dA", .double), ("dB", .double), ("dC", .double)]

/-- The 29 values of a new terrestrial object, in the order every open action sends them. -/
def terrestrial_signature : List (String × Kind) :=
  [("Name_wsRMTObjectId", .text 48)] ++ celestial_type_signature ++ [("Owner_twRPersonaIx", .bigInteger)] ++
  resourceSignature ++ transformSignature ++ boundSignature ++
  terrestrial_properties_names.map (fun name => (name, Kind.tinyInteger)) ++ coordinate_signature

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

def matrix_cell (cells : List Double) (row column : Nat) : Double := cells.getD (4 * row + column) Double.zero

def identity_matrix : List Double :=
  (List.range 16).map fun place => if place / 4 == place % 4 then Double.ofInt 1 else Double.zero

/-- The product of two matrices. Each cell is four products added from the left. -/
def matrix_product (left right : List Double) : Option (List Double) :=
  (List.range 16).mapM fun place => do
    let row := place / 4
    let column := place % 4
    let first ← (matrix_cell left row 0).multiply (matrix_cell right 0 column)
    let second ← (matrix_cell left row 1).multiply (matrix_cell right 1 column)
    let third ← (matrix_cell left row 2).multiply (matrix_cell right 2 column)
    let fourth ← (matrix_cell left row 3).multiply (matrix_cell right 3 column)
    (← (← first.add second).add third).add fourth

def translation_matrix (position : Triple) : List Double :=
  let one := Double.ofInt 1
  let zero := Double.zero
  [one, zero, zero, position.x, zero, one, zero, position.y, zero, zero, one, position.z, zero, zero, zero, one]

def scale_matrix (scale : Triple) : List Double :=
  let one := Double.ofInt 1
  let zero := Double.zero
  [scale.x, zero, zero, zero, zero, scale.y, zero, zero, zero, zero, scale.z, zero, zero, zero, zero, one]

/-- The matrix of four numbers taken as a rotation. They are used as given, whatever their length. -/
def rotation_matrix (rotation : Quadruple) : Option (List Double) := do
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
  pure [turn_00, turn_01, turn_02, zero, turn_10, turn_11, turn_12, zero, turn_20, turn_21, turn_22, zero,
        zero, zero, zero, one]

/-- `call_RMTMatrix_Nul`: the matrix of an object with no coordinates is its parent's, then its translation, its
rotation and its scale, in that order. `above` is the identity when the parent is no terrestrial object. -/
def matrix_of_transform (above : List Double) (position : Triple) (rotation : Quadruple) (scale : Triple) :
    Option (List Double) := do
  let moved ← matrix_product above (translation_matrix position)
  let turned ← matrix_product moved (← rotation_matrix rotation)
  matrix_product turned (scale_matrix scale)

/-- The side of the axis or of the centre an object faces, and its distance from it: a negative radius faces
inward. -/
def facing (radius : Double) : Double × Double :=
  if radius.isNegative then ((Double.ofInt 1).negate, radius.negate) else (Double.ofInt 1, radius)

/-- `call_RMTMatrix_Cyl`: on a cylinder about the Z axis, at an angle whose cosine and sine these are. The
object's own X runs along the angle, its Y along the axis, its Z away from the axis. -/
def matrix_of_cylindrical (cosine sine height radius : Double) : Option (List Double) := do
  let one := Double.ofInt 1
  let zero := Double.zero
  let (outward, distance) := facing radius
  pure [← outward.multiply sine.negate, zero, ← outward.multiply cosine, ← distance.multiply cosine,
        ← outward.multiply cosine, zero, ← outward.multiply sine, ← distance.multiply sine,
        zero, one, zero, height,
        zero, zero, zero, one]

/-- `call_RMTMatrix_Geo`: on a sphere whose north pole is on the Z axis. The object's own X runs east, its Y
north, its Z up. -/
def matrix_of_geographic (cosine_latitude sine_latitude cosine_longitude sine_longitude radius : Double) :
    Option (List Double) := do
  let one := Double.ofInt 1
  let zero := Double.zero
  let (outward, distance) := facing radius
  let up ← outward.multiply cosine_latitude
  let out ← distance.multiply cosine_latitude
  pure [← outward.multiply sine_longitude.negate, ← sine_latitude.negate.multiply cosine_longitude,
        ← up.multiply cosine_longitude, ← out.multiply cosine_longitude,
        ← outward.multiply cosine_longitude, ← sine_latitude.negate.multiply sine_longitude,
        ← up.multiply sine_longitude, ← out.multiply sine_longitude,
        zero, cosine_latitude, ← outward.multiply sine_latitude, ← distance.multiply sine_latitude,
        zero, zero, zero, one]

/-- `call_RMTMatrix_Inverse`: the inverse by cofactors, each cell multiplied by one over the determinant. A
matrix whose determinant is zero is given the identity for an inverse. -/
def matrix_inverse (cells : List Double) : Option (List Double) := do
  let entry (row column : Nat) : Double := matrix_cell cells row column
  let minor (first second third fourth : Double) : Option Double := do
    (← first.multiply second).subtract (← third.multiply fourth)
  let s0 ← minor (entry 0 0) (entry 1 1) (entry 1 0) (entry 0 1)
  let s1 ← minor (entry 0 0) (entry 1 2) (entry 1 0) (entry 0 2)
  let s2 ← minor (entry 0 0) (entry 1 3) (entry 1 0) (entry 0 3)
  let s3 ← minor (entry 0 1) (entry 1 2) (entry 1 1) (entry 0 2)
  let s4 ← minor (entry 0 1) (entry 1 3) (entry 1 1) (entry 0 3)
  let s5 ← minor (entry 0 2) (entry 1 3) (entry 1 2) (entry 0 3)
  let c5 ← minor (entry 2 2) (entry 3 3) (entry 3 2) (entry 2 3)
  let c4 ← minor (entry 2 1) (entry 3 3) (entry 3 1) (entry 2 3)
  let c3 ← minor (entry 2 1) (entry 3 2) (entry 3 1) (entry 2 2)
  let c2 ← minor (entry 2 0) (entry 3 3) (entry 3 0) (entry 2 3)
  let c1 ← minor (entry 2 0) (entry 3 2) (entry 3 0) (entry 2 2)
  let c0 ← minor (entry 2 0) (entry 3 1) (entry 3 0) (entry 2 1)
  let first_three ← (← (← s0.multiply c5).subtract (← s1.multiply c4)).add (← s2.multiply c3)
  let determinant ← (← (← first_three.add (← s3.multiply c2)).subtract (← s4.multiply c1)).add (← s5.multiply c0)
  if determinant.is_zero then pure identity_matrix
  else
    let reciprocal ← (Double.ofInt 1).divide determinant
    -- One cell: the first product less the second, plus the third, and all of it negated where the cofactor is.
    let cofactor (negated : Bool) (first : Double) (first_minor : Double) (second : Double) (second_minor : Double)
        (third : Double) (third_minor : Double) : Option Double := do
      let sum ← (← (← first.multiply first_minor).subtract (← second.multiply second_minor)).add
        (← third.multiply third_minor)
      (if negated then sum.negate else sum).multiply reciprocal
    pure [← cofactor false (entry 1 1) c5 (entry 1 2) c4 (entry 1 3) c3,
          ← cofactor true (entry 0 1) c5 (entry 0 2) c4 (entry 0 3) c3,
          ← cofactor false (entry 3 1) s5 (entry 3 2) s4 (entry 3 3) s3,
          ← cofactor true (entry 2 1) s5 (entry 2 2) s4 (entry 2 3) s3,
          ← cofactor true (entry 1 0) c5 (entry 1 2) c2 (entry 1 3) c1,
          ← cofactor false (entry 0 0) c5 (entry 0 2) c2 (entry 0 3) c1,
          ← cofactor true (entry 3 0) s5 (entry 3 2) s2 (entry 3 3) s1,
          ← cofactor false (entry 2 0) s5 (entry 2 2) s2 (entry 2 3) s1,
          ← cofactor false (entry 1 0) c4 (entry 1 1) c2 (entry 1 3) c0,
          ← cofactor true (entry 0 0) c4 (entry 0 1) c2 (entry 0 3) c0,
          ← cofactor false (entry 3 0) s4 (entry 3 1) s2 (entry 3 3) s0,
          ← cofactor true (entry 2 0) s4 (entry 2 1) s2 (entry 2 3) s0,
          ← cofactor true (entry 1 0) c3 (entry 1 1) c1 (entry 1 2) c0,
          ← cofactor false (entry 0 0) c3 (entry 0 1) c1 (entry 0 2) c0,
          ← cofactor true (entry 3 0) s3 (entry 3 1) s1 (entry 3 2) s0,
          ← cofactor false (entry 2 0) s3 (entry 2 1) s1 (entry 2 2) s0]

/-- `call_RMTMatrix_Relative`, from its matrix on: the transform read back from a matrix. The rotation is taken
with the scale still in the matrix and the scale is the length of each column, so the transform stored is not in
general the one sent: a negative scale comes back positive. `none` when a division is by zero, a root is of a
negative number, or a step is not finite; the database then refuses the call. -/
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

/-- The stock text as written reads two cells of the matrix into each other's place where the parent is no
terrestrial object. The model does not; a planted control does. -/
def with_cells_exchanged (cells : List Double) : List Double :=
  (List.range cells.length).map fun place =>
    cells.getD (if place == 10 then 11 else if place == 11 then 10 else place) Double.zero

/-- What a placement leaves in an object's rows: its matrix, the inverse, and the transform read back. -/
structure Placement where
  matrix : List Double
  inverse : List Double
  position : Triple
  rotation : Quadruple
  scale : Triple

/-- The matrix the coordinate kind builds, its inverse, and `call_RMTMatrix_Relative`: the transform read back
from the matrix, which under a terrestrial parent is first multiplied by that parent's inverse. Only a transform
with no coordinates is composed with the parent's matrix; three coordinates of any kind are measured in the frame
of the top terrestrial object, whatever the parent. A parent that is gone leaves nothing to multiply by, and the
database refuses.

The outer `none` is a sine or a cosine the model does not hold. The inner `none` is a call the database
refuses. -/
def placement (variant : Variant) (map : Map) (parent_class parent_index : Nat) (values : List (String × Value)) :
    Option (Option Placement) :=
  let kind := (integerOf values "bCoord").getD 0
  let under_terrestrial := parent_class == classTerrestrial && parent_index != 0
  let above : Option Terrestrial := if under_terrestrial then map.terrestrial? parent_index else none
  let frame : List Double := (above.map (·.matrix)).getD identity_matrix
  let first := real values "dA"
  let second := real values "dB"
  let third := real values "dC"
  let built : Option (Option (List Double)) :=
    if kind == coordinate_null then
      some (matrix_of_transform (if variant.terrestrial_composes_with_parent then frame else identity_matrix)
        (tripleOf values "Transform_Position_d") (rotationOf values) (tripleOf values "Transform_Scale_d"))
    else if kind == coordinate_cartesian then some (some (translation_matrix { x := first, y := second, z := third }))
    else if kind == coordinate_cylindrical then
      (cosine_and_sine variant.trigonometry first).map fun (cosine, sine) =>
        matrix_of_cylindrical cosine sine second third
    else do
      let (cosine_latitude, sine_latitude) ← cosine_and_sine variant.trigonometry first
      let (cosine_longitude, sine_longitude) ← cosine_and_sine variant.trigonometry second
      pure (matrix_of_geographic cosine_latitude sine_latitude cosine_longitude sine_longitude third)
  built.map fun cells => do
    let own ← cells
    let matrix ←
      if variant.coordinates_in_parent_frame && kind != coordinate_null then matrix_product frame own else pure own
    let inverse ← matrix_inverse matrix
    let relative ←
      if under_terrestrial && variant.transform_relative_to_parent then do
        matrix_product (← above).inverse matrix
      else pure (if variant.terrestrial_matrix_exchanges_cells then with_cells_exchanged matrix else matrix)
    let (position, rotation, scale) ← transform_of_matrix relative
    pure { matrix, inverse, position, rotation, scale }

/-! ## Terrestrial objects: validators -/

def surface_message : String := "Parent's Type_bType must be equal to SURFACE when its parent's class is RMCOBJECT"

/-- The rule that ties a terrestrial object's type to its parent's: a celestial parent must be a surface, a
terrestrial parent must not rank below the object, and a root asks nothing. A parent that is not there, and a
value that is NULL, break no rule. -/
def terrestrial_parent_failures (variant : Variant) (map : Map) (parent_class parent_index : Nat)
    (type subtype : Option Int) : List Failure :=
  if parent_class == classCelestial then
    match map.celestial? parent_index with
    | some above =>
      failing (variant.terrestrial_requires_surface && above.type != celestial_type_surface) 21 surface_message
    | none => []
  else if parent_class == classTerrestrial then
    match map.terrestrial? parent_index with
    | some above =>
      if !variant.terrestrial_type_held_to_parent then []
      else if holds type fun value => value < (above.type : Int) then
        [(21, "Type_bType must be greater than or equal to its parent's Type_bType")]
      else if type == some (above.type : Int) && holds subtype fun value => value ≤ (above.subtype : Int) then
        [(21, "Type_bSubtype must be greater than its parent's Type_bType")]
      else []
    | none => []
  else failing variant.terrestrial_under_root_needs_surface 21 surface_message

/-- `call_RMTObject_Validate_Type`. `stored_subtype` is the object's own subtype, and `none` for an object being
opened. -/
def terrestrial_type_failures (variant : Variant) (map : Map) (parent : Nat × Nat) (stored_subtype : Option Nat)
    (values : List (String × Value)) : List Failure :=
  let type := integerOf values "Type_bType"
  let subtype := integerOf values "Type_bSubtype"
  failing type.isNone 21 "Type_bType is NULL" ++
  (match subtype, stored_subtype with
   | none, _ => [(21, "Type_bSubtype is NULL")]
   | some sent, some stored =>
     failing (variant.subtype_attachment_fixed && (sent == 255) != (stored == subtypeAttachment)) 21
       "Type_bSubtype can't change to or from 255"
   | some _, none => []) ++
  flagFailures "Type_bFiction" (integerOf values "Type_bFiction") ++
  terrestrial_parent_failures variant map parent.1 parent.2 type subtype

def terrestrial_properties_failures (variant : Variant) (values : List (String × Value)) : List Failure :=
  terrestrial_properties_names.flatMap fun name =>
    if variant.terrestrial_properties_checked then flagFailures name (integerOf values name)
    else failing (integerOf values name).isNone 21 (name ++ " is NULL")

/-! ## Terrestrial objects: open and close -/

/-- `set_RMRoot_RMTObject_Open`, `set_RMCObject_RMTObject_Open` and `set_RMTObject_RMTObject_Open`. All validators
run and their errors accumulate. The open event carries the transform as sent; the row then keeps the transform
read back from its matrix. With coordinates the ten transform values are checked by nothing, and one that is
NULL is refused by the database. `none` where the model does not hold a sine or a cosine the matrix needs. -/
def terrestrial_open (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json))
    (parent_class : Nat) (parameter : String) : Option Outcome :=
  match call variant data ((parameter, .bigInteger) :: terrestrial_signature) with
  | none => some (notRun map)
  | some values =>
    let parent := (integerOf values parameter).getD 0
    match writerFailure variant map persona parent parent_class parameter with
    | some failure => some (refused variant map [failure])
    | none =>
      let failures :=
        nameFailures "Name_wsRMTObjectId" (textOf values "Name_wsRMTObjectId") ++
        terrestrial_type_failures variant map (parent_class, parent.toNat) none values ++
        ownerFailures (integerOf values "Owner_twRPersonaIx") ++ resourceFailures values ++ boundFailures values ++
        terrestrial_properties_failures variant values ++ coordinate_failures values
      let kind := (integerOf values "bCoord").getD 0
      if !failures.isEmpty then some (refused variant map failures)
      else if !(missing_failures transformNames values).isEmpty then some (notRun map)
      else
        match placement variant map parent_class parent.toNat values with
        | none => none
        | some none => some (notRun map)
        | some (some placed) =>
          match advance variant map parent_class parent.toNat with
          | none => some (refused variant map [(-1, "Failed to insert RMTObject")])
          | some (counter, advanced) =>
            let sent : Terrestrial :=
              { parent_class, parent_index := parent.toNat, index := advanced.next_terrestrial_index,
                event_counter := 0, flags := flagsFull, name := (textOf values "Name_wsRMTObjectId").getD "",
                type := natural values "Type_bType", subtype := natural values "Type_bSubtype",
                fiction := natural values "Type_bFiction", owner := (integerOf values "Owner_twRPersonaIx").getD 0,
                resource := (integerOf values "Resource_qwResource").getD 0,
                resource_name := (textOf values "Resource_sName").getD "",
                resource_reference := (textOf values "Resource_sReference").getD "",
                position := tripleOf values "Transform_Position_d", rotation := rotationOf values,
                scale := tripleOf values "Transform_Scale_d", bound := tripleOf values "Bound_d",
                lock_to_ground := natural values "Properties_bLockToGround", youth := natural values "Properties_bYouth",
                adult := natural values "Properties_bAdult", avatar := natural values "Properties_bAvatar",
                coordinate := kind.toNat,
                coordinate_a := if kind == coordinate_null then Double.zero else real values "dA",
                coordinate_b := if kind == coordinate_null then Double.zero else real values "dB",
                coordinate_c := if kind == coordinate_null then Double.zero else real values "dC",
                matrix := placed.matrix, inverse := placed.inverse }
            let kept : Terrestrial :=
              if variant.terrestrial_transform_rewritten then
                { sent with position := placed.position, rotation := placed.rotation, scale := placed.scale }
              else sent
            let inserted :=
              { advanced with terrestrials := advanced.terrestrials ++ [kept],
                              next_terrestrial_index := advanced.next_terrestrial_index + 1 }
            some (answered inserted
              [[.columns [("twRMTObjectIx", .ofNat sent.index)]]]
              [{ type := "RMTOBJECT_OPEN", selfClass := parent_class, selfIndex := parent.toNat,
                 childClass := classTerrestrial, childIndex := sent.index, flags := variant.openFlags, counter,
                 object := [], child := terrestrial_members sent }])

/-- `set_RMRoot_RMTObject_Close`, `set_RMCObject_RMTObject_Close` and `set_RMTObject_RMTObject_Close`. As with
every close, nothing checks that the closed object is a child of the object the action names, or that it is not
that object itself. The terrestrial objects under it go with it, and every physical object under any of them. -/
def terrestrial_close (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json))
    (parent_class : Nat) (parameter : String) : Outcome :=
  match call variant data [(parameter, .bigInteger), ("twRMTObjectIx_Close", .bigInteger), ("bDeleteAll", .tinyInteger)] with
  | none => notRun map
  | some values =>
    let parent := (integerOf values parameter).getD 0
    let closed := (integerOf values "twRMTObjectIx_Close").getD 0
    let delete_all := (integerOf values "bDeleteAll").getD 0
    match writerFailure variant map persona parent parent_class parameter with
    | some failure => refused variant map [failure]
    | none =>
      let held := (map.terrestrial_children classTerrestrial closed.toNat).length +
        (map.physicalChildren classTerrestrial closed.toNat).length
      if closed ≤ 0 then refused variant map [(5, "twRMTObjectIx_Close is invalid")]
      else if variant.refusesCloseOfNonEmpty && delete_all == 0 && held > 0 then
        refused variant map [(6, "twRMTObjectIx_Close is not empty")]
      else if !terrestrials_gathered variant map [closed.toNat] then notRun map
      else
        match advance variant map parent_class parent.toNat, map.terrestrial? closed with
        | some (counter, advanced), some _ =>
          answered (without_terrestrials variant advanced [closed.toNat]) []
            (if variant.queuesCloseEvent then
              [{ type := variant.terrestrial_close_event_type, selfClass := parent_class, selfIndex := parent.toNat,
                 childClass := classTerrestrial, childIndex := closed.toNat, flags := eventFlagsClose, counter,
                 object := [], child := [] }]
             else [])
        | _, _ => refused variant map [(-1, "Failed to delete RMTObject")]

/-! ## Terrestrial objects: reads -/

/-- `RMTObject:update`: the object, then its children in rising index order. A parcel lists its physical
children and nothing else does; any other object lists its terrestrial children. -/
def terrestrial_update (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  match call variant data [("twRMTObjectIx", .bigInteger)] with
  | none => notRun map
  | some values =>
    let index := (integerOf values "twRMTObjectIx").getD 0
    let failures := readFailures persona index "TObject"
    if !failures.isEmpty then refused variant map failures
    else
      match map.terrestrial? index with
      | none => refused variant map [(3, "TObject does not exist")]
      | some object =>
        answered map
          [[.object (terrestrial_text map object flagsFull)],
           if object.type == terrestrial_type_parcel && variant.parcel_lists_physical_children then
             (map.physicalChildren classTerrestrial object.index).map fun child =>
               .object (physicalText map child variant.childFlags)
           else
             (map.terrestrial_children classTerrestrial object.index).map fun child =>
               .object (terrestrial_text map child variant.childFlags)] []

/-- `RMTObject:info` reads a file the stock settings do not name, and never the database. -/
def terrestrial_info (variant : Variant) (map : Map) : Outcome :=
  { map, result := variant.terrestrial_info_result,
    acknowledgement := (Json.object [("nResult", .ofInt variant.terrestrial_info_result)]).render, events := [] }

/-- The terrestrial objects above an object, nearest first. -/
def terrestrial_ancestors (map : Map) : Nat → Terrestrial → List Terrestrial
  | 0, _ => []
  | fuel + 1, object =>
    if object.parent_class == classTerrestrial then
      match map.terrestrial? object.parent_index with
      | some above => above :: terrestrial_ancestors map fuel above
      | none => []
    else []

/-- What a step of a search's arithmetic gives. -/
inductive Measured where
  | distance (value : Double)
  /-- The database's NULL: an arcsine of more than one. -/
  | nothing
  /-- A step that is not finite, or a division by zero: the database refuses the whole call. -/
  | refused
  /-- An arcsine the model does not hold. -/
  | unknown

def terrestrial_type_community : Nat := 9
def terrestrial_type_sector : Nat := 10

/-- The radius every search measures on, whatever the object searched. -/
def search_radius : Double := Double.ofInt 6371000

def sum_of_squares (first second third : Double) : Option Double := do
  (← (← first.multiply first).add (← second.multiply second)).add (← third.multiply third)

/-- `ArcLength`: the length along a sphere from a point on it to the place where the line from the centre
through a second point meets it: twice the radius times the arcsine of half the chord over the radius. -/
def arc_length (variant : Variant) (radius : Double) (start finish : Triple) : Measured :=
  let trigonometry := variant.trigonometry
  match (sum_of_squares finish.x finish.y finish.z).bind Double.squareRoot with
  | none => .refused
  | some length =>
    if length.is_zero then (if variant.search_refuses_no_origin then .refused else .nothing)
    else
      let half_chord : Option (Double × Double) := do
        let normal ← radius.divide length
        let across ← (← finish.x.multiply normal).subtract start.x
        let along ← (← finish.y.multiply normal).subtract start.y
        let up ← (← finish.z.multiply normal).subtract start.z
        let twice ← (Double.ofInt 2).multiply radius
        pure (twice, ← (← (← sum_of_squares across along up).squareRoot).divide twice)
      match half_chord with
      | none => .refused
      | some (twice, ratio) =>
        if ratio.compare (Double.ofInt 1) == .gt then .nothing
        else
          match trigonometry.arcsine ratio with
          | none => .unknown
          | some angle =>
            match twice.multiply angle with
            | some value => .distance value
            | none => .refused

/-- The ten columns a search row and an ancestor row share. The flags are the stored ones. -/
def terrestrial_search_columns (object : Terrestrial) : List (String × Json) :=
  [("ObjectHead_wClass_Parent", .ofNat object.parent_class), ("ObjectHead_twParentIx", .ofNat object.parent_index),
   ("ObjectHead_wClass_Object", .ofNat classTerrestrial), ("ObjectHead_twObjectIx", .ofNat object.index),
   ("ObjectHead_wFlags", .ofNat object.flags), ("ObjectHead_twEventIz", .ofNat object.event_counter),
   ("Name_wsRMTObjectId", .string object.name), ("Type_bType", .ofNat object.type),
   ("Type_bSubtype", .ofNat object.subtype), ("Type_bFiction", .ofNat object.fiction)]

def terrestrial_ancestor_rows (order number : Nat) : List Terrestrial → List Row
  | [] => []
  | above :: rest =>
    .columns (terrestrial_search_columns above ++ [("nOrder", .ofNat order), ("nAncestor", .ofNat number)]) ::
      terrestrial_ancestor_rows order (number + 1) rest

/-- One object a search found, with what it is put in order by. `key` is `none` for the database's NULL, which
it puts first. -/
structure Found where
  object : Terrestrial
  factor : Double
  distance : Option Double
  key : Option Double

/-- `RMTObject:search`, as it was meant: the terrestrial objects under the object named whose name starts with
the text and whose type is above the object's and at most a community's, or a parcel's; the first ten by their
factor times their distance and then by name; and then the terrestrial objects above each of them. No persona
and no right is needed.

The distance is along a sphere of the one radius, from the three coordinates put on it to the origin of the
object's matrix put on it. With no coordinates, three zeros, or one that is NULL, there is nowhere to measure
from, and every object is given the radius itself for a distance. An object whose matrix has no origin to put on
the sphere has no distance to be measured to: the measure divides by zero, and under the stock mode the
database refuses the whole call for it, whichever objects would have been kept (`search.md` 3.2, measured).

Names are put in order as in the celestial search. `none` where the model does not hold an arcsine a distance
needs. -/
def terrestrial_search (variant : Variant) (map : Map) (data : List (String × Json)) : Option Outcome :=
  match call variant data (("twRMTObjectIx", .bigInteger) :: doubles ["dX", "dY", "dZ"] ++ [("sText", .text 48)]) with
  | none => some (notRun map)
  | some values =>
    let given : Option Triple := do
      pure { x := ← realOf values "dX", y := ← realOf values "dY", z := ← realOf values "dZ" }
    -- The height is worked before anything is looked at, so a square that is not finite refuses every call.
    let height : Option (Option Double) :=
      match given with
      | none => some none
      | some point => ((sum_of_squares point.x point.y point.z).bind Double.squareRoot).map some
    match height, (integerOf values "twRMTObjectIx").bind map.terrestrial? with
    | none, _ => some (notRun map)
    | some _, none => some (refused variant map [(1, "twRMTObjectIx is invalid")])
    | some reach, some top =>
      let text := without_end_spaces ((textOf values "sText").getD "")
      if text.isEmpty then some (answered map [[], []] [])
      else
        let pattern := text.toList ++ ['%']
        let fuel := map.terrestrials.length
        let candidates := map.terrestrials.filter fun object =>
          like_matches pattern object.name.toList &&
          ((top.type < object.type && object.type ≤ terrestrial_type_community) ||
            (variant.terrestrial_search_takes_sectors && object.type == terrestrial_type_sector &&
              !like_matches "Sector (%".toList object.name.toList) ||
            (variant.terrestrial_search_takes_parcels && object.type == terrestrial_type_parcel)) &&
          (!variant.search_descendants_only ||
            (terrestrial_ancestors map fuel object).any fun above => above.index == top.index)
        -- The place measured from: the coordinates put on the sphere, when they reach anywhere.
        let start : Option (Option Triple) :=
          match given, reach with
          | some point, some length =>
            if length.is_positive && !variant.search_distance_exchanged then
              (do
                let normal ← search_radius.divide length
                pure { x := ← point.x.multiply normal, y := ← point.y.multiply normal, z := ← point.z.multiply normal
                       : Triple }).map some
            else some none
          | _, _ => some none
        match start with
        | none => some (notRun map)
        | some origin =>
          let measured : List (Terrestrial × Measured) := candidates.map fun object =>
            (object,
              match origin with
              | none => .distance search_radius
              | some point =>
                arc_length variant search_radius point
                  { x := matrix_cell object.matrix 0 3, y := matrix_cell object.matrix 1 3,
                    z := matrix_cell object.matrix 2 3 })
          if measured.any fun (_, result) => match result with | .unknown => true | _ => false then none
          else
            let rows : Option (List Found) := measured.mapM fun (object, result) => do
              let factor ← Double.round (twoToThe (2 * ((object.type : Int) - 7)))
              match result with
              | .distance value => pure { object, factor, distance := some value, key := some (← factor.multiply value) }
              | .nothing => pure { object, factor, distance := none, key := none }
              | _ => none
            match rows with
            | none => some (notRun map)
            | some every =>
              let folded (found : Found) : String := String.ofList (found.object.name.toList.map Char.toLower)
              let before (left right : Found) : Bool :=
                match left.key, right.key with
                | none, none => folded left ≤ folded right
                | none, some _ => true
                | some _, none => false
                | some first, some second =>
                  first.compare second == .lt || (first.compare second == .eq && folded left ≤ folded right)
              let kept := (every.mergeSort before).take 10
              let numbered := (List.range kept.length).zip kept
              some (answered map
                [numbered.map fun (place, found) =>
                   .columns (terrestrial_search_columns found.object ++
                     [("nOrder", .ofNat (place + variant.search_order_base)), ("dFactor", .number found.factor),
                      ("dDistance", match found.distance with | some value => .number value | none => .null)]),
                 numbered.flatMap fun (place, found) =>
                   terrestrial_ancestor_rows (place + variant.search_order_base) 1
                     (terrestrial_ancestors map fuel found.object)] [])

/-! ## Terrestrial objects: attribute setters -/

/-- The five `set_RMTObject_<Attribute>` procedures but for the owner and the transform: validate the object,
validate the values, advance the counter, change the row, queue one event built from the arguments. -/
def terrestrial_setter (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json))
    (signature : List (String × Kind))
    (failures_of : Terrestrial → List (String × Value) → List Failure)
    (change : List (String × Value) → Terrestrial → Terrestrial)
    (event_of : Terrestrial → List (String × Value) → String × List (String × Json)) : Outcome :=
  match call variant data (("twRMTObjectIx", .bigInteger) :: signature) with
  | none => notRun map
  | some values =>
    let index := (integerOf values "twRMTObjectIx").getD 0
    match writerFailure variant map persona index classTerrestrial "twRMTObjectIx", map.terrestrial? index with
    | some failure, _ => refused variant map [failure]
    | none, none => refused variant map [(3, "twRMTObjectIx" ++ variant.unknownSuffix)]
    | none, some object =>
      let failures := failures_of object values
      if !failures.isEmpty then refused variant map failures
      else
        match advance variant map classTerrestrial object.index with
        | none => refused variant map [(-1, "Failed to update RMTObject")]
        | some (counter, advanced) =>
          let (type, members) := event_of object values
          answered (advanced.change_terrestrial object.index (change values)) []
            [{ type, selfClass := classTerrestrial, selfIndex := object.index, childClass := 0, childIndex := 0,
               flags := eventFlagsChange, counter, object := members, child := [] }]

def terrestrial_name (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  terrestrial_setter variant map persona data [("Name_wsRMTObjectId", .text 48)]
    (fun _ values => nameFailures "Name_wsRMTObjectId" (textOf values "Name_wsRMTObjectId"))
    (fun values object => { object with name := (textOf values "Name_wsRMTObjectId").getD "" })
    (fun _ values => ("NAME", [("wsName", .string ((textOf values "Name_wsRMTObjectId").getD ""))]))

/-- The new type is held to the object's own parent. What is under the object is not looked at. -/
def terrestrial_type (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  terrestrial_setter variant map persona data celestial_type_signature
    (fun object values =>
      terrestrial_type_failures variant map (object.parent_class, object.parent_index) (some object.subtype) values)
    (fun values object =>
      { object with type := natural values "Type_bType", subtype := natural values "Type_bSubtype",
                    fiction := natural values "Type_bFiction" })
    (fun _ values =>
      ("TYPE", celestial_type_members (natural values "Type_bType") (natural values "Type_bSubtype")
        (natural values "Type_bFiction")))

/-- The event's form follows the subtype the object has: an attachment point sends `sAttachment`. -/
def terrestrial_resource (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  terrestrial_setter variant map persona data resourceSignature
    (fun _ values => resourceFailures values)
    (fun values object =>
      { object with resource := (integerOf values "Resource_qwResource").getD 0,
                    resource_name := (textOf values "Resource_sName").getD "",
                    resource_reference := (textOf values "Resource_sReference").getD "" })
    (fun object values =>
      ("RESOURCE", resourceMembers (if variant.resource_event_follows_subtype then object.subtype else 0)
        ((integerOf values "Resource_qwResource").getD 0) ((textOf values "Resource_sName").getD "")
        ((textOf values "Resource_sReference").getD "")))

def terrestrial_bound (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  terrestrial_setter variant map persona data boundSignature
    (fun _ values =>
      if variant.refuses_negative_bound then boundFailures values else missing_failures boundNames values)
    (fun values object => { object with bound := tripleOf values "Bound_d" })
    (fun _ values => ("BOUND", [("dd3Bound", tripleJson (tripleOf values "Bound_d"))]))

def terrestrial_properties (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  terrestrial_setter variant map persona data (terrestrial_properties_names.map fun name => (name, Kind.tinyInteger))
    (fun _ values => terrestrial_properties_failures variant values)
    (fun values object =>
      { object with lock_to_ground := natural values "Properties_bLockToGround",
                    youth := natural values "Properties_bYouth", adult := natural values "Properties_bAdult",
                    avatar := natural values "Properties_bAvatar" })
    (fun _ values =>
      ("PROPERTIES",
        [("bLockToGround", .ofNat (natural values "Properties_bLockToGround")),
         ("bYouth", .ofNat (natural values "Properties_bYouth")), ("bAdult", .ofNat (natural values "Properties_bAdult")),
         ("bAvatar", .ofNat (natural values "Properties_bAvatar"))]))

def terrestrial_owner (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  match call variant data [("twRMTObjectIx", .bigInteger), ("Owner_twRPersonaIx", .bigInteger)] with
  | none => notRun map
  | some values =>
    let index := (integerOf values "twRMTObjectIx").getD 0
    match writerFailure variant map persona index classTerrestrial "twRMTObjectIx" with
    | some failure => refused variant map [failure]
    | none =>
      let failures := ownerFailures (integerOf values "Owner_twRPersonaIx")
      if !failures.isEmpty then refused variant map failures
      else
        let owner := (integerOf values "Owner_twRPersonaIx").getD 0
        ownerChange variant map index classTerrestrial owner
          (map.change_terrestrial index.toNat fun object => { object with owner })

/-- `set_RMTObject_Transform`: the coordinate kind's validator, then the counter, the event with the transform as
sent, the object's matrix built anew for its own parent, and the row left with the transform read back from it.
What is under the object keeps its matrix and its transform: nothing moves with it. With coordinates the ten
transform values are checked by nothing, and one that is NULL is refused by the database. `none` where the model
does not hold a sine or a cosine the matrix needs. -/
def terrestrial_transform (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) :
    Option Outcome :=
  match call variant data (("twRMTObjectIx", .bigInteger) :: transformSignature ++ coordinate_signature) with
  | none => some (notRun map)
  | some values =>
    let index := (integerOf values "twRMTObjectIx").getD 0
    match writerFailure variant map persona index classTerrestrial "twRMTObjectIx", map.terrestrial? index with
    | some failure, _ => some (refused variant map [failure])
    | none, none => some (refused variant map [(3, "twRMTObjectIx" ++ variant.unknownSuffix)])
    | none, some object =>
      let failures := coordinate_failures values
      let kind := (integerOf values "bCoord").getD 0
      if !failures.isEmpty then some (refused variant map failures)
      else if !(missing_failures transformNames values).isEmpty then some (notRun map)
      else
        match placement variant map object.parent_class object.parent_index values with
        | none => none
        | some none => some (notRun map)
        | some (some placed) =>
          match advance variant map classTerrestrial object.index with
          | none => some (refused variant map [(-1, "Failed to update RMTObject")])
          | some (counter, advanced) =>
            let sent := (tripleOf values "Transform_Position_d", rotationOf values, tripleOf values "Transform_Scale_d")
            let read := (placed.position, placed.rotation, placed.scale)
            let (position, rotation, scale) := if variant.terrestrial_transform_rewritten then read else sent
            let (shown_position, shown_rotation, shown_scale) := if variant.transform_event_carries_kept then read else sent
            let changed := advanced.change_terrestrial object.index fun row =>
              { row with position, rotation, scale, coordinate := kind.toNat,
                         coordinate_a := if kind == coordinate_null then Double.zero else real values "dA",
                         coordinate_b := if kind == coordinate_null then Double.zero else real values "dB",
                         coordinate_c := if kind == coordinate_null then Double.zero else real values "dC",
                         matrix := placed.matrix,
                         inverse := if variant.transform_writes_inverse then placed.inverse else row.inverse }
            some (answered changed []
              [{ type := "TRANSFORM", selfClass := classTerrestrial, selfIndex := object.index, childClass := 0,
                 childIndex := 0, flags := eventFlagsChange, counter,
                 object := transformMembers shown_position shown_rotation shown_scale, child := [] }])

/-! ## The service's own actions -/

/-- `RMPObject:info` reads a file the stock settings do not name, and never the database. -/
def physicalInfo (map : Map) : Outcome :=
  { map, result := -2, acknowledgement := (Json.object [("nResult", .ofInt (-2))]).render, events := [] }

def unanswerable (map : Map) : Outcome :=
  { map, result := -1, acknowledgement := (Json.object [("nResult", .ofInt (-1))]).render, events := [] }

/-- `subscribe` runs the class's `update` with `twObjectIx` as its index. On success the result sets go out as
`recover` and the acknowledgement is empty; on failure the acknowledgement is the procedure's. The class is a
number: the stock text uses it as a key, which takes its text as well, and the model does not. Which objects a
session is subscribed to is the session's, not the map's. -/
def subscribe (variant : Variant) (map : Map) (persona : Int) (data : List (String × Json)) : Outcome :=
  let key :=
    match lastMember data "wClass_Object" with
    | some (.number value) => value.toJavaScript
    | some (.string value) => if variant.numeric_string_taken_as_number then value else ""
    | _ => ""
  let renamed (parameter : String) : List (String × Json) :=
    match lastMember data "twObjectIx" with
    | some value => [(parameter, value)]
    | none => []
  let read : Option Outcome :=
    if key == "70" then some (rootUpdate variant map persona (renamed "twRMRootIx"))
    else if key == "71" then some (celestial_update variant map persona (renamed "twRMCObjectIx"))
    else if key == "72" then some (terrestrial_update variant map persona (renamed "twRMTObjectIx"))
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

/-- The key the stock settings name as `MVSF.key`. It is a deployment's own; this is the one the script uses. -/
def service_key : String := "gate-key"

/-- `login`: a session that sends the key is persona 1 from then on, and is sent the key back. Anything else is
answered -1 and leaves the session as it was. The stock text compares with JavaScript's `==`, which also takes
for the key a value that only turns into it, as an array of the one string does; the model takes the string
alone. -/
def login (variant : Variant) (map : Map) (data : List (String × Json)) : Outcome :=
  let is_key : Bool :=
    match lastMember data "acToken64U_RP1" with
    | some (.string token) => token == service_key
    | _ => false
  if is_key then
    { map, result := 0,
      acknowledgement := (Json.object ([("nResult", .ofInt 0)] ++
        (if variant.login_sends_token then [("sSessionToken", .string service_key)] else []))).render,
      events := [], persona := some 1 }
  else { unanswerable map with persona := if variant.failed_login_ends_session then some 0 else none }

/-- `logout`: the session is nobody again, whatever it was. -/
def logout (variant : Variant) (map : Map) : Outcome :=
  { map, result := 0, acknowledgement := (Json.object [("nResult", .ofInt 0)]).render, events := [],
    persona := if variant.logout_ends_session then some 0 else none }

/-! ## Every stock action -/

/-- The 56 handler actions with `login` and `logout`, and whether this model runs each. -/
def actions : List (String × Bool) :=
  [("subscribe", true), ("unsubscribe", true),
   ("RMRoot:update", true), ("RMRoot:name", true), ("RMRoot:owner", true), ("RMRoot:rmcobject_close", true),
   ("RMRoot:rmcobject_open", true), ("RMRoot:rmpobject_close", true), ("RMRoot:rmpobject_open", true),
   ("RMRoot:rmtobject_close", true), ("RMRoot:rmtobject_open", true),
   ("RMCObject:update", true), ("RMCObject:search", true), ("RMCObject:info", true), ("RMCObject:bound", true),
   ("RMCObject:name", true), ("RMCObject:orbit", true), ("RMCObject:owner", true),
   ("RMCObject:properties", true), ("RMCObject:resource", true), ("RMCObject:rmcobject_close", true),
   ("RMCObject:rmcobject_open", true), ("RMCObject:rmtobject_close", true), ("RMCObject:rmtobject_open", true),
   ("RMCObject:position", true), ("RMCObject:precession", true), ("RMCObject:ring", true),
   ("RMCObject:rotation", true), ("RMCObject:scale", true), ("RMCObject:spin", true), ("RMCObject:type", true),
   ("RMTObject:update", true), ("RMTObject:search", true), ("RMTObject:info", true), ("RMTObject:bound", true),
   ("RMTObject:name", true), ("RMTObject:owner", true), ("RMTObject:properties", true),
   ("RMTObject:resource", true), ("RMTObject:rmpobject_close", true), ("RMTObject:rmpobject_open", true),
   ("RMTObject:rmtobject_close", true), ("RMTObject:rmtobject_open", true), ("RMTObject:transform", true),
   ("RMTObject:type", true),
   ("RMPObject:update", true), ("RMPObject:info", true), ("RMPObject:bound", true), ("RMPObject:name", true),
   ("RMPObject:owner", true), ("RMPObject:resource", true), ("RMPObject:rmpobject_close", true),
   ("RMPObject:rmpobject_open", true), ("RMPObject:parent", true), ("RMPObject:transform", true),
   ("RMPObject:type", true),
   ("login", true), ("logout", true)]

/-- One action. `none` is an action the model does not answer: one that places a terrestrial object by an angle,
or measures a search's distance, at an argument where the model holds no sine, cosine or arcsine. A name that is
no stock action is answered as the service answers an unknown event. -/
def run (variant : Variant) (map : Map) (persona : Int) (action : String) (data : List (String × Json)) :
    Option Outcome :=
  match action with
  | "subscribe" => some (subscribe variant map persona data)
  | "unsubscribe" => some (unsubscribe map)
  | "login" => some (login variant map data)
  | "logout" => some (logout variant map)
  | "RMRoot:update" => some (rootUpdate variant map persona data)
  | "RMRoot:name" => some (rootName variant map persona data)
  | "RMRoot:owner" => some (rootOwner variant map persona data)
  | "RMRoot:rmcobject_open" => some (celestial_open variant map persona data classRoot "twRMRootIx")
  | "RMRoot:rmcobject_close" => some (celestial_close variant map persona data classRoot "twRMRootIx")
  | "RMRoot:rmtobject_open" => terrestrial_open variant map persona data classRoot "twRMRootIx"
  | "RMRoot:rmtobject_close" => some (terrestrial_close variant map persona data classRoot "twRMRootIx")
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
  | "RMCObject:rmtobject_close" => some (terrestrial_close variant map persona data classCelestial "twRMCObjectIx")
  | "RMCObject:rmtobject_open" => terrestrial_open variant map persona data classCelestial "twRMCObjectIx"
  | "RMCObject:position" => some (celestial_position variant map persona data)
  | "RMCObject:precession" => some (celestial_precession variant map persona data)
  | "RMCObject:ring" => some (celestial_ring variant map persona data)
  | "RMCObject:rotation" => some (celestial_rotation variant map persona data)
  | "RMCObject:scale" => some (celestial_scale variant map persona data)
  | "RMCObject:spin" => some (celestial_spin variant map persona data)
  | "RMCObject:type" => some (celestial_type variant map persona data)
  | "RMTObject:update" => some (terrestrial_update variant map persona data)
  | "RMTObject:search" => terrestrial_search variant map data
  | "RMTObject:info" => some (terrestrial_info variant map)
  | "RMTObject:bound" => some (terrestrial_bound variant map persona data)
  | "RMTObject:name" => some (terrestrial_name variant map persona data)
  | "RMTObject:owner" => some (terrestrial_owner variant map persona data)
  | "RMTObject:properties" => some (terrestrial_properties variant map persona data)
  | "RMTObject:resource" => some (terrestrial_resource variant map persona data)
  | "RMTObject:rmpobject_close" => some (physicalClose variant map persona data classTerrestrial "twRMTObjectIx")
  | "RMTObject:rmpobject_open" => some (physicalOpen variant map persona data classTerrestrial "twRMTObjectIx")
  | "RMTObject:rmtobject_close" => some (terrestrial_close variant map persona data classTerrestrial "twRMTObjectIx")
  | "RMTObject:rmtobject_open" => terrestrial_open variant map persona data classTerrestrial "twRMTObjectIx"
  | "RMTObject:transform" => terrestrial_transform variant map persona data
  | "RMTObject:type" => some (terrestrial_type variant map persona data)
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
  | _ => some (unanswerable map)

end SpatialFabric.Map
