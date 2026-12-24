/-
 * StockCompare.lean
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
import StockService
import StockRepairs

/-!
# The two models, side by side

`MapProcedures` is the map as it is served, written from notes about the stock procedures and from the decisions
of `design/stock/README.md`. `StockService` over the transcribed routines is what the stock SQL text does, with
nothing decided. `spatial_fabric_stock_compare` runs one script through both and says of every step whether they
agree, and when they do not, which decision accounts for it.

## How a difference is laid to a decision

Each decision is one entry of `departures`: a name, the rules of the README it rests on, and what it changes on
the stock side (some routines of `StockRepairs`, or one switch of the service or of an assumption). The stock
side is run as shipped, with every decision made (repaired), and with every decision but one made. Then, for a
step:

* the repaired side must agree with the model, in what it sends and in what it leaves in the tables. If it does
  not, no entry accounts for the difference, and the step is `unexplained`;
* if the side as shipped agrees with the model too, the step is `equal`;
* otherwise the step is a `departure`, by each entry whose leaving out makes the repaired side disagree.

`equal` means equal as a client reads the answer: an `Object` text is read as JSON on both sides before it is
compared, since the stock database writes its own spacing and `1.5e+2` where the model writes `150`.

## Two ways to run a script

*Chained*: each side goes on from the tables it left itself, as a real database would. A difference a step
leaves in the tables shows where a later step reads it. This is how a replay against a real MySQL sees the
script, and its verdicts are the ones to hold against such a replay. Only what is sent is compared for the side
as shipped; the repaired side is also held to the model's map after every step.

*Held*: before each step every stock side is given the tables the model's map stands for (`database_of_map`),
so a step is judged alone, on what it sends and on what it leaves. This is the stronger check of one step, and
the one generated scripts use.

## What ends the run with a failure

A step that is `unexplained`; an entry of `departures` that no step needs; a planted control that passes.

## Three ways to call it

* `gold`: the gold script, chained and held, and the planted controls. No step may be unexplained. Every entry of
  `departures` must be needed by a gold step, but the ones marked `generated_only`, and a marked entry that a gold
  step does need fails the run, so the mark cannot hide an entry that has gone idle.
* `generated <file or -> <steps> <seeds>`: generated scripts, held. A step that is unexplained is laid to the
  entries of `findings` it shows (below, "Laying a step to a finding"). The run fails for a step no finding
  accounts for, and for an entry marked `generated_only` that no generated step needs. The findings are open:
  `open_findings_issue` says where they are followed.
* with neither word, `<file or -> <steps> <seeds>`: both at once, and any unexplained step fails.
-/
namespace SpatialFabric.Stock

open SpatialFabric.Map (Json Double Triple Quadruple)

/-! ## The script -/

structure Step where
  persona : Int
  action : String
  data : List (String × Json)
  /-- The model's acknowledgement and what it pushed, as the gold file has them. -/
  acknowledgement : String := ""
  pushed : List String := []
  deriving Inhabited

def gold_text : String := include_str "../corpus/procedures_gold.txt"

def record_separator : String := "\x1e"

/-- One line of the gold file. -/
def step_of_line (line : String) : Except String Step :=
  match line.splitOn "\t" with
  | [persona, action, data, acknowledgement, pushed] =>
    match persona.toInt?, parse_json data with
    | some number, some (.object members) =>
      .ok { persona := number, action, data := members, acknowledgement,
            pushed := if pushed.isEmpty then [] else pushed.splitOn record_separator }
    | _, _ => .error s!"a line whose persona or data cannot be read: {(line.take 80).toString}"
  | _ => .error s!"a line that is not five columns: {(line.take 80).toString}"

def steps_of_text (words : String) : Except String (List Step) :=
  ((words.splitOn "\n").filter fun line => !line.isEmpty && !line.startsWith "#").mapM step_of_line

/-! ## The correspondence between the model's map and the stock tables -/

def head_fields (parent_class parent_index self_class index counter flags : Nat) : List (String × Val) :=
  [("ObjectHead_Parent_wClass", .int parent_class), ("ObjectHead_Parent_twObjectIx", .int parent_index),
   ("ObjectHead_Self_wClass", .int self_class), ("ObjectHead_Self_twObjectIx", .int index),
   ("ObjectHead_twEventIz", .int counter), ("ObjectHead_wFlags", .int flags)]

def transform_values (position : Triple) (rotation : Quadruple) (scale : Triple) : List (String × Val) :=
  [("Transform_Position_dX", .real position.x), ("Transform_Position_dY", .real position.y),
   ("Transform_Position_dZ", .real position.z), ("Transform_Rotation_dX", .real rotation.x),
   ("Transform_Rotation_dY", .real rotation.y), ("Transform_Rotation_dZ", .real rotation.z),
   ("Transform_Rotation_dW", .real rotation.w), ("Transform_Scale_dX", .real scale.x),
   ("Transform_Scale_dY", .real scale.y), ("Transform_Scale_dZ", .real scale.z)]

def bound_values (bound : Triple) : List (String × Val) :=
  [("Bound_dX", .real bound.x), ("Bound_dY", .real bound.y), ("Bound_dZ", .real bound.z)]

def matrix_names : List String :=
  ["d00", "d01", "d02", "d03", "d10", "d11", "d12", "d13", "d20", "d21", "d22", "d23", "d30", "d31", "d32", "d33"]

def log_rows (name : String) (rows : List Map.LogRow) : List (List (String × Val)) :=
  rows.zipIdx.map fun (row, place) =>
    [("dtCreated", .str "CURRENT_TIMESTAMP"), ("twLogIx", .int (place + 1)), ("bOp", .int row.operation),
     ("dwIPAddress", .bin [127, 0, 0, 1]), ("twRPersonaIx", .int row.persona), (name, .int row.index)]

/-- The rows the model's map stands for, table by table, each row as its columns by name.

`seeded` is how a root's parent is held. The stock seed gives its root the parent class 52, index 1; the model
shows class 0, index 0 (`README` rule 2). With `seeded` the tables hold what a stock database would. -/
def rows_of_map (seeded : Bool) (map : Map.Map) : List (String × List (List (String × Val))) :=
  [("Admin", map.administrators.map fun persona => [("twRPersonaIx", .int persona)]),
   ("RMRoot", map.roots.map fun root =>
      let (parent_class, parent_index) : Nat × Nat :=
        if seeded && root.parentClass == Map.seedRootParentClass && root.parentIndex == Map.seedRootParentIndex then (52, 1)
        else (root.parentClass, root.parentIndex)
      head_fields parent_class parent_index Map.classRoot root.index root.eventCounter root.flags ++
        [("Name_wsRMRootId", .str root.name), ("Owner_twRPersonaIx", .int root.owner)]),
   ("RMRootLog", log_rows "twRMRootIx" map.rootLog),
   ("RMPObject", map.physicals.map fun object =>
      head_fields object.parentClass object.parentIndex Map.classPhysical object.index object.eventCounter object.flags ++
        [("Name_wsRMPObjectId", .str object.name), ("Type_bType", .int object.type),
         ("Type_bSubtype", .int object.subtype), ("Type_bFiction", .int object.fiction),
         ("Type_bMovable", .int object.movable), ("Owner_twRPersonaIx", .int object.owner),
         ("Resource_qwResource", .int object.resource), ("Resource_sName", .str object.resourceName),
         ("Resource_sReference", .str object.resourceReference)] ++
        transform_values object.position object.rotation object.scale ++ bound_values object.bound),
   ("RMPObjectLog", log_rows "twRMPObjectIx" map.physicalLog),
   ("RMCObject", map.celestials.map fun object =>
      head_fields object.parent_class object.parent_index Map.classCelestial object.index object.event_counter
          object.flags ++
        [("Name_wsRMCObjectId", .str object.name), ("Type_bType", .int object.type),
         ("Type_bSubtype", .int object.subtype), ("Type_bFiction", .int object.fiction),
         ("Owner_twRPersonaIx", .int object.owner), ("Resource_qwResource", .int object.resource),
         ("Resource_sName", .str object.resource_name), ("Resource_sReference", .str object.resource_reference)] ++
        transform_values object.position object.rotation object.scale ++
        [("Orbit_Spin_dttxPeriod", .int object.period), ("Orbit_Spin_dttxOrigin", .int object.origin),
         ("Orbit_Spin_dA", .real object.orbit_spin_a), ("Orbit_Spin_dB", .real object.orbit_spin_b)] ++
        bound_values object.bound ++
        [("Properties_fMass", .real object.mass), ("Properties_fGravity", .real object.gravity),
         ("Properties_fColor", .real object.color), ("Properties_fBrightness", .real object.brightness),
         ("Properties_fReflectivity", .real object.reflectivity)]),
   ("RMCObjectLog", log_rows "twRMCObjectIx" map.celestial_log),
   ("RMTObject", map.terrestrials.map fun object =>
      head_fields object.parent_class object.parent_index Map.classTerrestrial object.index object.event_counter
          object.flags ++
        [("Name_wsRMTObjectId", .str object.name), ("Type_bType", .int object.type),
         ("Type_bSubtype", .int object.subtype), ("Type_bFiction", .int object.fiction),
         ("Owner_twRPersonaIx", .int object.owner), ("Resource_qwResource", .int object.resource),
         ("Resource_sName", .str object.resource_name), ("Resource_sReference", .str object.resource_reference)] ++
        transform_values object.position object.rotation object.scale ++ bound_values object.bound ++
        [("Properties_bLockToGround", .int object.lock_to_ground), ("Properties_bYouth", .int object.youth),
         ("Properties_bAdult", .int object.adult), ("Properties_bAvatar", .int object.avatar)]),
   ("RMTObjectLog", log_rows "twRMTObjectIx" map.terrestrial_log),
   ("RMTSubsurface", map.terrestrials.map fun object =>
      [("twRMTObjectIx", .int object.index), ("tnGeometry", .int object.coordinate), ("dA", .real object.coordinate_a),
       ("dB", .real object.coordinate_b), ("dC", .real object.coordinate_c)]),
   ("RMTMatrix",
      -- The inverse of object n is the row -n, so by the key the inverses come first, the last object's before
      -- the others'.
      (map.terrestrials.reverse.map fun object =>
        ("bnMatrix", Val.int (-(object.index : Int))) :: matrix_names.zip (object.inverse.map Val.real)) ++
      (map.terrestrials.map fun object =>
        ("bnMatrix", Val.int object.index) :: matrix_names.zip (object.matrix.map Val.real))),
   ("RMEvent", [])]

def next_of_map (map : Map.Map) (name : String) : Option Nat :=
  if name == "RMPObject" then some map.nextPhysicalIndex
  else if name == "RMCObject" then some map.next_celestial_index
  else if name == "RMTObject" then some map.next_terrestrial_index
  else none

/-- The stock database the model's map stands for. The second part names each column the correspondence does not
give: there must be none. -/
def database_of_map (seeded : Bool) (map : Map.Map) : Database × List String :=
  let given := rows_of_map seeded map
  let built := stock_tables.map fun (name, held) =>
    let rows : List (List (String × Val)) := (given.lookup name).getD []
    let missing : List String := rows.flatMap fun (row : List (String × Val)) =>
      (held.columns.filter fun (definition : ColumnDefinition) => (row.lookup definition.name).isNone).map
        fun (definition : ColumnDefinition) => s!"{name}.{definition.name}"
    let next : Nat :=
      match next_of_map map name with
      | some index => index
      | none => rows.length + 1
    ((name, { held with
        rows := rows.map fun (row : List (String × Val)) => held.columns.map fun (definition : ColumnDefinition) =>
          (row.lookup definition.name).getD .null,
        next }), missing)
  ({ tables := built.map (·.1) }, (built.flatMap (·.2)).eraseDups)

/-- The columns the correspondence does not compare: when a log row was written, its number, and from where. -/
def uncompared (name : String) : Bool := name == "dtCreated" || name == "twLogIx" || name == "dwIPAddress"

def shown : Val → String
  | .null => "NULL"
  | .int whole => toString whole
  | .dec exact scale => decimal_text exact scale
  | .real number => number.toJavaScript
  | .str words => SpatialFabric.Map.quote words
  | .bin bytes => "0x" ++ String.join (bytes.map fun byte => (if byte < 16 then "0" else "") ++ hexadecimal true byte)

/-- Every compared cell of a database, by table, row and column, and the three counters the model keeps. A row
of a log is named by its place, any other by its key. -/
def cells (database : Database) : List (String × String) :=
  stock_tables.flatMap fun (name, _) =>
    match database.table? name with
    | none => []
    | some held =>
      let keyed := !(primary_key held).isEmpty && !name.endsWith "Log"
      (held.rows.zipIdx.flatMap fun (row, place) =>
        let label : String :=
          if keyed then ",".intercalate ((key_of held row).map shown) else toString (place + 1)
        (held.columns.zip row).filterMap fun (definition, held_value) =>
          if uncompared definition.name then none else some (s!"{name}[{label}].{definition.name}", shown held_value)) ++
      (if name == "RMPObject" || name == "RMCObject" || name == "RMTObject" then [(s!"{name}.next", toString held.next)]
       else [])

/-- Where two databases differ: the cell, what the first holds and what the second holds. -/
def state_differences (first second : Database) : List (String × String × String) :=
  let left := cells first
  let right := cells second
  if left == right then []
  else
    (left.filterMap fun (name, held) =>
      match right.lookup name with
      | some other => if other == held then none else some (name, held, other)
      | none => some (name, held, "(no such cell)")) ++
    (right.filterMap fun (name, held) =>
      if (left.lookup name).isSome then none else some (name, "(no such cell)", held))

/-! ## What a side gives for a step -/

/-- An answer with each `Object` text read as JSON and written again canonically. -/
partial def with_objects_read : Json → Json
  | .array items => .array (items.map with_objects_read)
  | .object members =>
    .object (members.map fun (name, held) =>
      match name, held with
      | "Object", .string words =>
        match parse_json words with
        | some read => (name, .string read.render)
        | none => (name, held)
      | _, other => (name, with_objects_read other))
  | other => other

def as_a_client_reads (words : String) : String :=
  match parse_json words with
  | some read => (with_objects_read read).render
  | none => words

structure Side where
  /-- `none`: no acknowledgement is ever sent. -/
  answer : Option String
  recover : Option String
  events : List String
  persona : Option Int
  deriving BEq

def Side.read (side : Side) : Side :=
  { side with answer := side.answer.map as_a_client_reads, recover := side.recover.map as_a_client_reads }

/-- The stock side set up one way. -/
structure Setup where
  service : Service
  /-- A root's parent is held as the stock seed has it, class 52, index 1. -/
  seeded : Bool

/-- One step on a stock side. -/
structure Turn where
  /-- What was sent, or why the step could not be run at all. -/
  side : Except String Side
  database : Database
  /-- The SQL error behind an answer of -1. -/
  error : Option String := none

instance : Inhabited Turn := ⟨{ side := .error "no such turn", database := { tables := [] } }⟩

def turn (setup : Setup) (database : Database) (step : Step) : Turn :=
  let served : Except Failure (Side × Database × Option String) := do
    let reply ← serve setup.service database step.persona step.action step.data
    let (after, events) ← drained setup.service reply.database []
    pure ({ answer := reply.answer, recover := reply.recover, events, persona := reply.persona }, after, reply.error)
  match served with
  | .ok (side, after, error) => { side := .ok side, database := after, error }
  | .error failure => { side := .error failure.text, database }

def model_turn (map : Map.Map) (step : Step) : Option (Side × Map.Map) :=
  (Map.run Map.stock map step.persona step.action step.data).map fun outcome =>
    ({ answer := some outcome.acknowledgement, recover := outcome.recover, events := outcome.events,
       persona := outcome.persona }, outcome.map)

def sends_the_same (model : Option (Side × Map.Map)) (stock : Turn) : Bool :=
  match model, stock.side with
  | some (side, _), .ok sent => side.read == sent.read
  | _, _ => false

def leaves_the_same (seeded : Bool) (model : Option (Side × Map.Map)) (stock : Turn) : Bool :=
  match model with
  | some (_, after) => cells stock.database == cells (database_of_map seeded after).1
  | none => false

/-! ## The decisions -/

/-- One decision of `design/stock/README.md` that makes the model differ from the stock text. -/
structure Departure where
  identifier : String
  /-- The rules of the README it rests on. -/
  rules : List Nat
  reason : String
  /-- Where the notes decide it. -/
  decided : String
  /-- What leaving it out changes on a stock side that has every decision made, besides the routines
  `StockRepairs.without` names for it. `none` when the routines are all of it. -/
  left_out : Option (Setup → Setup) := none
  /-- No step of the gold script can need it: only a generated one does. -/
  generated_only : Bool := false

def assumed (setup : Setup) (change : Assumptions → Assumptions) : Setup :=
  { setup with service := { setup.service with world := { setup.service.world with
      assumptions := change setup.service.world.assumptions } } }

def switched (setup : Setup) (change : Service → Service) : Setup := { setup with service := change setup.service }

def departures : List Departure :=
  [{ identifier := "root_parent", rules := [2], reason := "a root shows parent class 0, index 0",
     decided := "root.md 11.3 item 1", left_out := some fun setup => { setup with seeded := true } },
   { identifier := "strings_as_sent", rules := [1, 6], reason := "a string is stored as sent",
     decided := "physical.md 8 B2; service.md 8 V5",
     left_out := some fun setup => switched setup fun service => { service with escapes_strings := true } },
   { identifier := "owner", rules := [1], reason := "an owner change succeeds",
     decided := "root.md 9 B1, B2; physical.md 8 B1; celestial.md 6 C4; terrestrial.md 14 item 5" },
   { identifier := "close_event_type", rules := [1], reason := "a close through a root queues RMTOBJECT_CLOSE in upper case",
     decided := "root.md 9 B3" },
   { identifier := "relative_cells", rules := [1], reason := "a transform is read from its matrix with no two cells exchanged",
     decided := "root.md 9 B4; matrix.md 10 item 1" },
   { identifier := "physical_close", rules := [1],
     reason := "a physical close under a terrestrial object counts physical children and says Failed to delete RMPObject",
     decided := "terrestrial.md 14 items 6, 10" },
   { identifier := "search", rules := [1], reason := "the search as it was meant", decided := "search.md 5 S1 to S8" },
   { identifier := "search_order_base", rules := [1], reason := "search rows are numbered from 0",
     decided := "search.md 5 S9" },
   { identifier := "search_not_itself", rules := [2], reason := "a search does not find the object searched from",
     decided := "terrestrial.md D.1 item 4a" },
   { identifier := "format_double_largest", rules := [1, 7], reason := "the largest double is written",
     decided := "measured.md, Newly found to be broken" },
   { identifier := "least_normal_double", rules := [7],
     reason := "a number is written with the digits that read back as it, where MySQL writes the least normal double with 16",
     decided := "measured.md, Newly found to be broken",
     left_out := some fun setup => assumed setup fun assumptions => { assumptions with least_normal_double_cut_short := true } },
   { identifier := "unsubscribe", rules := [1, 5], reason := "unsubscribe is acknowledged", decided := "service.md 8 V1",
     left_out := some fun setup => switched setup fun service => { service with acknowledges_unsubscribe := false } },
   { identifier := "unknown_class", rules := [1], reason := "a subscribe to a class outside 70 to 73 answers -1",
     decided := "service.md 8 V2",
     left_out := some fun setup => switched setup fun service => { service with refuses_unknown_class := false } },
   { identifier := "login_key", rules := [1], reason := "login takes the key as a string alone", decided := "service.md 8 V6",
     left_out := some fun setup => switched setup fun service => { service with key_as_string_only := false },
     generated_only := true }]

/-- The stock side as shipped, with any routines a planted control puts in place of the transcribed ones. -/
def shipped (mistaken : List Routine) : Setup :=
  { service := { world := World.of {} (stock_routines ++ mistaken) }, seeded := true }

/-- The stock side with every decision of `table` made but the ones named. `search` holds the changes of the
two entries after it, so its routines go on last. `StockRepairs` also names a collation in both searches
(`search_collation`); with the database taken to have the tables' collation that changes nothing, and it is no
entry here. -/
def decided_but (table : List Departure) (mistaken : List Routine) (left : List String) : Setup :=
  let absent : List String := (departures.map (·.identifier)).filter fun name =>
    left.contains name || !(table.any fun entry => entry.identifier == name)
  let ordered := absent.filter (· != "search") ++ absent.filter (· == "search")
  let routines := stock_routines ++ repaired_routines ++
    ordered.flatMap (fun name => (without.lookup name).getD []) ++ mistaken
  let full : Setup :=
    { service := { world := World.of { least_normal_double_cut_short := false } routines, escapes_strings := false,
                   acknowledges_unsubscribe := true, refuses_unknown_class := true, key_as_string_only := true },
      seeded := false }
  (departures.filter fun entry => absent.contains entry.identifier).foldl
    (fun setup entry => (entry.left_out.getD id) setup) full

/-- The stock sides a comparison runs, made once. -/
structure Sides where
  table : List Departure
  as_shipped : Setup
  repaired : Setup
  lacking : List (String × Setup)

def sides (table : List Departure) (mistaken : List Routine) (change : Setup → Setup := id) : Sides :=
  { table, as_shipped := change (shipped mistaken), repaired := change (decided_but table mistaken []),
    lacking := table.map fun entry => (entry.identifier, change (decided_but table mistaken [entry.identifier])) }

/-! ## Verdicts -/

inductive Verdict where
  | equal
  | departure (causes : List Departure)
  | unexplained (what : String)

def Verdict.line : Verdict → String
  | .equal => "equal"
  | .departure causes =>
    "departure " ++ "; ".intercalate (causes.map fun entry =>
      s!"{entry.identifier} (rule {", ".intercalate (entry.rules.map toString)}): {entry.reason}")
  | .unexplained what => s!"unexplained {what}"

def short (words : String) : String := if words.length > 400 then (words.take 400).toString ++ "..." else words

/-- How a stock turn differs from the model's, said shortly. -/
def difference (seeded : Bool) (model : Option (Side × Map.Map)) (stock : Turn) : String :=
  match model, stock.side with
  | none, _ => "the model does not answer"
  | _, .error why => s!"stock: {why}"
  | some (side, after), .ok raw =>
    let sent := raw.read
    let wanted := side.read
    let state := state_differences stock.database (database_of_map seeded after).1
    let parts : List String :=
      (if wanted.answer == sent.answer then []
        else [s!"answer: stock {short (sent.answer.getD "(none)")} model {short (wanted.answer.getD "(none)")}"]) ++
      (if wanted.recover == sent.recover then []
        else [s!"recover: stock {short (sent.recover.getD "(none)")} model {short (wanted.recover.getD "(none)")}"]) ++
      (if wanted.events == sent.events then []
        else [s!"events: stock {short (toString sent.events)} model {short (toString wanted.events)}"]) ++
      (if wanted.persona == sent.persona then [] else [s!"persona: stock {sent.persona} model {wanted.persona}"]) ++
      (if state.isEmpty then []
        else [s!"state: {"; ".intercalate ((state.take 6).map fun (cell, held, expected) =>
          s!"{cell} stock {held} model {expected}")}" ++ (if state.length > 6 then s!" and {state.length - 6} more" else "")])
    " | ".intercalate parts ++ (match stock.error with
      | some error => s!" [{error}]"
      | none => "")

/-- The verdict of one step. -/
def verdict_of (table : List Departure) (repaired_agrees shipped_agrees : Bool) (without_agrees : String → Bool)
    (why : String) : Verdict :=
  if !repaired_agrees then .unexplained why
  else if shipped_agrees then .equal
  else
    let causes := table.filter fun entry => !without_agrees entry.identifier
    -- A step a narrower entry of the search accounts for is not also laid to the search as a whole.
    let narrowed := if causes.length > 1 then causes.filter (·.identifier != "search") else causes
    if narrowed.isEmpty then .unexplained "the side as shipped differs, and no one decision accounts for it"
    else .departure narrowed

structure Judged where
  step : Step
  verdict : Verdict
  /-- The answer as shipped has another text than the model's, and the same reading. -/
  text_differs : Bool := false
  /-- For an unexplained step of a held script whose repaired side sends what the model sends: the cells the two
  leave different. -/
  left_different : Option (List String) := none
  /-- The entries of `findings` an unexplained step is laid to. -/
  laid_to : List String := []

/-- A script with each stock side going on from its own tables. -/
def chained (all : Sides) (steps : List Step) : List Judged :=
  let walk (setup : Setup) (first : Database) : Array Turn := Id.run do
    let mut database := first
    let mut turns : Array Turn := #[]
    for step in steps do
      let taken := turn setup database step
      turns := turns.push taken
      database := taken.database
    pure turns
  let start (setup : Setup) : Database := (database_of_map setup.seeded Map.seed).1
  let as_shipped := Task.spawn fun _ => walk all.as_shipped seed
  let repaired := Task.spawn fun _ => walk all.repaired (start all.repaired)
  let lacking := all.lacking.map fun (name, setup) => (name, Task.spawn fun _ => walk setup (start setup))
  Id.run do
    let mut map := Map.seed
    let mut out : Array Judged := #[]
    let mut place := 0
    for step in steps do
      let model := model_turn map step
      let stock := as_shipped.get[place]!
      let fixed := repaired.get[place]!
      let fixed_agrees := sends_the_same model fixed && leaves_the_same all.repaired.seeded model fixed
      let verdict := verdict_of all.table fixed_agrees (sends_the_same model stock)
        (fun name =>
          match lacking.lookup name with
          | some turns => sends_the_same model turns.get[place]!
          | none => true)
        (difference all.repaired.seeded model fixed)
      let text_differs : Bool :=
        match model, stock.side with
        | some (side, _), .ok sent => sends_the_same model stock && !(side == sent)
        | _, _ => false
      out := out.push { step, verdict, text_differs }
      match model with
      | some (_, after) => map := after
      | none => pure ()
      place := place + 1
    pure out.toList

/-- One step with every stock side given the tables the model's map stands for. -/
def held_step (all : Sides) (map : Map.Map) (step : Step) : Judged :=
  let model := model_turn map step
  -- The tables before and after, once for each way a root's parent is held.
  let before (seeded : Bool) : Database := (database_of_map seeded map).1
  let before_seeded := before true
  let before_shown := before false
  let after (seeded : Bool) : List (String × String) :=
    match model with
    | some (_, left) => cells (database_of_map seeded left).1
    | none => []
  let after_seeded := after true
  let after_shown := after false
  let agrees (setup : Setup) : Bool × Turn :=
    let taken := turn setup (if setup.seeded then before_seeded else before_shown) step
    (sends_the_same model taken && model.isSome &&
      cells taken.database == (if setup.seeded then after_seeded else after_shown), taken)
  let (fixed_agrees, fixed) := agrees all.repaired
  let (stock_agrees, stock) := agrees all.as_shipped
  let verdict :=
    if fixed_agrees && stock_agrees then Verdict.equal
    else if !fixed_agrees then Verdict.unexplained (difference all.repaired.seeded model fixed)
    else
      let lacking := all.lacking.map fun (name, setup) => (name, Task.spawn fun _ => (agrees setup).1)
      verdict_of all.table fixed_agrees stock_agrees
        (fun name =>
          match lacking.lookup name with
          | some task => task.get
          | none => true)
        ""
  let text_differs : Bool :=
    match model, stock.side with
    | some (side, _), .ok sent => stock_agrees && !(side == sent)
    | _, _ => false
  let left_different : Option (List String) :=
    match verdict, model with
    | .unexplained _, some (_, left) =>
      if sends_the_same model fixed then
        some ((state_differences fixed.database (database_of_map all.repaired.seeded left).1).map (·.1))
      else none
    | _, _ => none
  { step, verdict, text_differs, left_different }

def held (all : Sides) (steps : List Step) : List Judged := Id.run do
  let mut map := Map.seed
  let mut out : Array Judged := #[]
  for step in steps do
    out := out.push (held_step all map step)
    match model_turn map step with
    | some (_, after) => map := after
    | none => pure ()
  pure out.toList

/-! ## Generated scripts

A script is made from a seed alone: every choice is the next number of one fixed sequence, so the same seed gives
the same script on any machine. Each step starts from the data of a step of the gold script for the same action,
is pointed at objects the model's map holds by then (or at none, or at nonsense), and has some of its members
changed to a value from a short list of ordinary, edge and wrong ones for a member of that name. An angle is only
ever one the table of sines holds; a step the model still cannot answer is dropped. -/

/-- A 64-bit linear congruential sequence (Knuth's MMIX multiplier), read from its upper bits. -/
structure Dice where
  state : UInt64

abbrev Rolling := StateM Dice

def roll (bound : Nat) : Rolling Nat := do
  let dice ← get
  let next := dice.state * 6364136223846793005 + 1442695040888963407
  set ({ state := next } : Dice)
  pure ((next >>> 33).toNat % (max bound 1))

def choose {α : Type} [Inhabited α] (options : List α) : Rolling α := do
  pure (options.getD (← roll options.length) default)

def chance (percent : Nat) : Rolling Bool := do pure ((← roll 100) < percent)

def json_number (literal : String) : Json := .number ((Double.ofDecimal literal).getD Double.zero)

def numbers (literals : List String) : List Json := literals.map json_number

def name_pool : List Json :=
  [.string "Alpha", .string "alpha", .string "Port A", .string "port b", .string "Porto", .string "O'Brien",
   .string "say \"hi\"", .string "back\\slash", .string "tab\there", .string "", .string " padded ", .string "100%",
   .string "under_score", .string "Ünïcode ☃", .string (String.ofList (List.replicate 48 'n')),
   .string (String.ofList (List.replicate 49 'n')), .string (String.ofList (List.replicate 47 'n') ++ "  "), .null,
   json_number "7", json_number "1e21", .boolean true]

def double_pool : List Json :=
  numbers ["0", "1", "-1", "0.5", "2", "10", "150", "1.5e-7", "1e21", "123456789.125", "0.1", "6371000", "-6371000",
           "2.2250738585072014e-308", "1.7976931348623157e308", "5e-324", "0.7071067811865476", "3"] ++
  [.null, .string "2.5", .string " 4 ", .string "abc", .string "", .boolean false, .array []]

def whole_pool : List Json :=
  numbers ["0", "1", "2", "3", "7", "9", "10", "11", "12", "14", "16", "18", "20", "21", "255", "256", "-1", "2.5", "1.5",
           "65536", "9007199254740993", "9223372036854775807", "-9223372036854775808"] ++
  [.null, .string "3", .string "2.5", .string " 2", .string "1e0", .string "0x2", .string "", .string "-9223372036854775808",
   .string "9223372036854775807", .boolean true, .object []]

def single_pool : List Json :=
  numbers ["0", "1", "-1", "0.5", "1.5", "2.5", "3.5", "0.3", "16777215", "16777216.5", "2147483647", "2147483648",
           "3.4028234e38", "3.5e38", "1e39", "5772", "1e-46"] ++ [.null, .string "1.5", .string "x"]

def angle_pool : List Json := numbers ["0", "30", "60", "90", "180"]

def owner_pool : List Json :=
  numbers ["1", "2", "5", "0", "-1", "281474976710652", "281474976710653"] ++ [.null, .string "4"]

def reference_pool : List Json :=
  [.string "", .string "/objects/duck.glb", .string "~abc:0123456789", .string "~ü:0123456789", .string "~abc:012345678",
   .string "it's \"quoted\"", .string (String.ofList (List.replicate 129 'r')), .null]

def text_pool : List Json :=
  [.string "", .string "P", .string "port", .string "Port ", .string " a", .string "%", .string "_l", .string "o'", .null,
   .string "zz", json_number "7"]

def token_pool : List Json :=
  [.string "gate-key", .string "gate-key ", .string "", .null, .array [.string "gate-key"], json_number "0", .boolean true,
   .array [.array [.string "gate-key"]], .object []]

/-- The index of an object of a class the map holds, or one it does not, or something that is no index. -/
def index_for (map : Map.Map) (object_class : Nat) : Rolling Json := do
  let known : List Nat :=
    if object_class == Map.classRoot then map.roots.map (·.index)
    else if object_class == Map.classCelestial then map.celestials.map (·.index)
    else if object_class == Map.classTerrestrial then map.terrestrials.map (·.index)
    else map.physicals.map (·.index)
  if !known.isEmpty && (← chance 88) then
    -- The later objects more often than the earlier, so that what was just made is used.
    let recent := known.reverse.take 6
    pure (Json.ofNat (← choose (if (← chance 60) then recent else known)))
  else choose ([Json.ofNat 0, Json.ofInt (-1), Json.ofNat 9999, .null, .string "1", .string "x", json_number "1.5",
                .boolean true] ++ numbers ["9223372036854775808"])

def class_of_member (name : String) : Option Nat :=
  if name.startsWith "twRMRootIx" then some Map.classRoot
  else if name.startsWith "twRMCObjectIx" then some Map.classCelestial
  else if name.startsWith "twRMTObjectIx" then some Map.classTerrestrial
  else if name.startsWith "twRMPObjectIx" then some Map.classPhysical
  else none

/-- Another value for a member, by what its name says it is. -/
def other_value (name : String) : Rolling Json := do
  if name.startsWith "Name_" then choose name_pool
  else if name == "Owner_twRPersonaIx" then choose owner_pool
  else if name == "Resource_sName" || name == "Resource_sReference" then choose reference_pool
  else if name == "sText" then choose text_pool
  else if name == "acToken64U_RP1" then choose token_pool
  else if name == "bCoord" then choose (numbers ["0", "1", "2", "3", "4", "-1"] ++ [.null, .string "1"])
  else if name == "dA" || name == "dB" then choose (angle_pool ++ [.null])
  else if name == "dC" then choose (numbers ["6371000", "1", "0", "-6371000", "10"] ++ [.null])
  else if name == "dX" || name == "dY" || name == "dZ" then choose (numbers ["0", "0", "6371000", "-6371000"] ++ [.null])
  else if name.startsWith "Properties_f" then choose single_pool
  else if name == "wClass" || name == "wClass_Object" then
    choose (numbers ["70", "71", "72", "73", "0", "74", "52"] ++ [.string "73", .string "70", .null, .array [json_number "70"]])
  else if name.startsWith "Type_b" || name.startsWith "Properties_b" || name == "bDeleteAll" ||
      (name.splitOn "dttx").length > 1 || name == "Resource_qwResource" then choose whole_pool
  else choose double_pool

/-- One generated step from a step of the gold script. -/
def generated_step (templates : List Step) (map : Map.Map) (session : Int) : Rolling Step := do
  let template ← choose templates
  let action := template.action
  let other : Int ← choose [1, 1, 1, 1, 1, 1, 1, 0, 2]
  let persona : Int := if action == "login" || action == "logout" then session else other
  let mut data : List (String × Json) := []
  for (name, held_value) in template.data do
    let pointed : Json ←
      match class_of_member name with
      | some object_class => index_for map object_class
      | none =>
        if name == "twObjectIx" then
          -- The object of a subscription or the new parent of a physical object: of whatever class.
          index_for map (← choose [Map.classRoot, Map.classCelestial, Map.classTerrestrial, Map.classPhysical])
        else pure held_value
    let changed : Json ←
      if (class_of_member name).isNone && name != "twObjectIx" && (← chance (if name == "acToken64U_RP1" then 60 else 9)) then
        other_value name
      else pure pointed
    if (← chance 1) then pure () else data := data ++ [(name, changed)]
  if (← chance 2) then data := data ++ [("twRPersonaIx", Json.ofNat 1)]
  pure { persona, action, data }

/-- A script of `count` steps from a seed. The second part is how many steps were dropped because the model does
not answer them. Each step carries the model's acknowledgement and what it pushed, as the gold file does. -/
def generated (templates : List Step) (seed_number count : Nat) : List Step × Nat := Id.run do
  let mut dice : Dice := { state := seed_number.toUInt64 }
  let mut map := Map.seed
  let mut session : Int := 0
  let mut steps : Array Step := #[]
  let mut dropped := 0
  let mut tries := 0
  while steps.size < count && tries < 20 * count do
    tries := tries + 1
    let (step, rolled) := (generated_step templates map session).run dice
    dice := rolled
    match Map.run Map.stock map step.persona step.action step.data with
    | none => dropped := dropped + 1
    | some outcome =>
      steps := steps.push { step with acknowledgement := outcome.acknowledgement,
                                      pushed := outcome.recover.toList ++ outcome.events }
      map := outcome.map
      match outcome.persona with
      | some persona => session := persona
      | none => pure ()
  pure (steps.toList, dropped)

def script_header (seed_number count : Nat) : String :=
  s!"# Generated by spatial_fabric_stock_compare from fdbserver/spatial_fabric/lean, seed {seed_number}, {count} steps.\n" ++
  "# One step a line, run in order on a map that starts as the stock seed. Five columns with a tab between, as in\n" ++
  "# procedures_gold.txt: persona, action, data, acknowledgement, pushed. The last two are the model's.\n"

def script_text (seed_number : Nat) (steps : List Step) : String :=
  script_header seed_number steps.length ++ String.join (steps.map fun step =>
    "\t".intercalate [toString step.persona, step.action, (Json.object step.data).render, step.acknowledgement,
                      record_separator.intercalate step.pushed] ++ "\n")

/-! ## SHA-256 -/

def sha_constants : Array UInt32 :=
  #[0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5, 0xd807aa98,
    0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
    0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8,
    0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819,
    0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
    0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7,
    0xc67178f2]

def rotate_right (word : UInt32) (count : UInt32) : UInt32 := (word >>> count) ||| (word <<< (32 - count))

/-- The SHA-256 of some bytes, as 64 hexadecimal digits. -/
def sha256 (bytes : ByteArray) : String := Id.run do
  let length := bytes.size
  let mut padded := bytes.push 0x80
  while padded.size % 64 != 56 do
    padded := padded.push 0
  for place in [0:8] do
    padded := padded.push ((length * 8) >>> (8 * (7 - place))).toUInt8
  let mut hash : Array UInt32 :=
    #[0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
  for block in [0:padded.size / 64] do
    let mut words : Array UInt32 := #[]
    for place in [0:16] do
      let at_byte (offset : Nat) : UInt32 := (padded.get! (64 * block + 4 * place + offset)).toUInt32
      words := words.push ((at_byte 0 <<< 24) ||| (at_byte 1 <<< 16) ||| (at_byte 2 <<< 8) ||| at_byte 3)
    for place in [16:64] do
      let fifteen := words[place - 15]!
      let two := words[place - 2]!
      let first := rotate_right fifteen 7 ^^^ rotate_right fifteen 18 ^^^ (fifteen >>> 3)
      let second := rotate_right two 17 ^^^ rotate_right two 19 ^^^ (two >>> 10)
      words := words.push (words[place - 16]! + first + words[place - 7]! + second)
    let mut a := hash[0]!
    let mut b := hash[1]!
    let mut c := hash[2]!
    let mut d := hash[3]!
    let mut e := hash[4]!
    let mut f := hash[5]!
    let mut g := hash[6]!
    let mut h := hash[7]!
    for place in [0:64] do
      let first := h + (rotate_right e 6 ^^^ rotate_right e 11 ^^^ rotate_right e 25) + ((e &&& f) ^^^ ((~~~e) &&& g)) +
        sha_constants[place]! + words[place]!
      let second := (rotate_right a 2 ^^^ rotate_right a 13 ^^^ rotate_right a 22) + ((a &&& b) ^^^ (a &&& c) ^^^ (b &&& c))
      h := g
      g := f
      f := e
      e := d + first
      d := c
      c := b
      b := a
      a := first + second
    hash := #[hash[0]! + a, hash[1]! + b, hash[2]! + c, hash[3]! + d, hash[4]! + e, hash[5]! + f, hash[6]! + g,
              hash[7]! + h]
  let digits (word : UInt32) : String :=
    let written := hexadecimal false word.toNat
    String.ofList (List.replicate (8 - written.length) '0') ++ written
  pure (String.join (hash.toList.map digits))

/-! ## Planted controls

Each is the comparison with one thing wrong. It must end with a step unexplained or an entry unused. -/

/-- A transcription that is wrong in one place: `call_Error` counts two errors for one. -/
def miscounted_error : Routine × Nat :=
  call_Error.rewritten fun expression =>
    match expression with
    | .binary .add (.v "nError") (.int 1) => some (add (v "nError") (int 2))
    | _ => none

/-- A transcription that is wrong in one place: `call_RMPObject_Event` moves the counter on by two. -/
def late_counter : Routine × Nat :=
  call_RMPObject_Event.rewritten fun expression =>
    match expression with
    | .binary .add (.v "ObjectHead_twEventIz") (.int 1) => some (add (v "ObjectHead_twEventIz") (int 2))
    | _ => none

/-! ## Findings

Where the model differs from the stock text and no decision of the README accounts for it. Each is kept with the
shortest script that shows it, run on the seed, and the run checks that its last step is still unexplained: a
finding that has gone, because the model or the table of decisions changed, is to be taken out of this list. -/

structure Finding where
  identifier : String
  what : String
  script : List Step
  /-- The request with what shows the finding taken out of it, or nothing when the request does not show it. -/
  cured : Step → Option Step := fun _ => none
  /-- For a finding that is in what a step leaves and not in its request: whether a step with these cells left
  different, and nothing else, shows it. -/
  left : Step → List String → Bool := fun _ _ => false

/-- Where the open findings are followed. The one place that names it. -/
def open_findings_issue : String := "V-Sekai-fire/atelier-commons, issue not yet filed"

def without_spaces (words : String) : String :=
  String.ofList ((words.toList.dropWhile (· == ' ')).reverse.dropWhile (· == ' ')).reverse

/-- A member that holds text, where a string is what is wanted. -/
def takes_text (name : String) : Bool :=
  name.startsWith "Name_" || name == "Resource_sName" || name == "Resource_sReference" || name == "sText" ||
    name == "acToken64U_RP1"

/-- A step with each member a change applies to changed, or nothing when it applies to none. -/
def with_members (step : Step) (change : String → Json → Option Json) : Option Step :=
  if step.data.any fun (name, held) => (change name held).isSome then
    some { step with data := step.data.map fun (name, held) => (name, (change name held).getD held) }
  else none

/-- A whole number some double is exactly: an odd number below 2^53 times a power of two. -/
def held_by_a_double (magnitude : Nat) : Bool := Id.run do
  let mut odd := magnitude
  while odd != 0 && odd % 2 == 0 do
    odd := odd / 2
  pure (odd < 2 ^ 53)

def spaces_cure (name : String) (held : Json) : Option Json :=
  match held with
  | .string words =>
    let bare := without_spaces words
    if takes_text name || bare == words then none
    else
      match parse_json bare with
      | some (.number _) => some (.string bare)
      | _ => none
  | _ => none

def digits_cure (name : String) (held : Json) : Option Json :=
  match held with
  | .string words =>
    let (negative, digits) : Bool × List Char :=
      match words.toList with
      | '-' :: rest => (true, rest)
      | rest => (false, rest)
    if takes_text name || digits.isEmpty || !digits.all Char.isDigit then none
    else if held_by_a_double (digits.foldl (fun sum digit => 10 * sum + (digit.toNat - '0'.toNat)) 0) then none
    else some (.string ((if negative then "-" else "") ++ "9007199254740992"))
  | _ => none

/-- The length of a name's column. -/
def name_length : Nat := 48

def length_cure (name : String) (held : Json) : Option Json :=
  match held with
  | .string words =>
    if name.startsWith "Name_" && words.length > name_length &&
        (words.toList.reverse.dropWhile (· == ' ')).length <= name_length then
      some (.string (String.ofList (words.toList.take name_length)))
    else none
  | _ => none

def number_name_cure (name : String) (held : Json) : Option Json :=
  match held with
  | .number number =>
    if name.startsWith "Name_" || name == "Resource_sName" || name == "Resource_sReference" then
      some (.string number.toJavaScript)
    else none
  | _ => none

def class_cure (name : String) (held : Json) : Option Json :=
  match name, held with
  | "wClass_Object", .array [.number number] => some (.number number)
  | _, _ => none

def forty_seven : String := String.ofList (List.replicate 47 'n')

def findings : List Finding :=
  [{ identifier := "number_in_spaces",
     what := "a string with spaces round a number, sent for a number: stock takes the number, the model answers -1",
     script := [{ persona := 1, action := "RMRoot:name",
                  data := [("twRMRootIx", .string " 1 "), ("Name_wsRMRootId", .string "Spaced")] }],
     cured := fun step => with_members step spaces_cure },
   { identifier := "whole_number_past_double",
     what := "a string of digits no double holds exactly, sent for a whole number: stock takes it exactly, the model reads it through a double and answers -1",
     script := [{ persona := 1, action := "RMRoot:name",
                  data := [("twRMRootIx", .string "9223372036854775807"), ("Name_wsRMRootId", .string "Far")] }],
     cured := fun step => with_members step digits_cure },
   { identifier := "spaces_past_the_length",
     what := "a name longer than its column only by spaces at its end: stock drops the spaces and stores it, the model answers -1",
     script := [{ persona := 1, action := "RMRoot:name",
                  data := [("twRMRootIx", .ofNat 1), ("Name_wsRMRootId", .string (forty_seven ++ "  "))] }],
     cured := fun step => with_members step length_cure },
   { identifier := "number_for_a_name",
     what := "a number sent where a name is wanted: stock stores it as MySQL writes a double (1e21), the model as JavaScript does (1e+21)",
     script := [{ persona := 1, action := "RMRoot:name",
                  data := [("twRMRootIx", .ofNat 1), ("Name_wsRMRootId", json_number "1e21")] }],
     cured := fun step => with_members step number_name_cure },
   { identifier := "class_in_an_array",
     what := "a subscribe whose class is an array of the one number: JavaScript takes it for the class and stock answers, the model answers -1",
     script := [{ persona := 0, action := "subscribe",
                  data := [("wClass_Object", .array [.ofNat 70]), ("twObjectIx", .ofNat 1)] }],
     cured := fun step => if step.action == "subscribe" then with_members step class_cure else none },
   { identifier := "terrestrial_index_used",
     what := "a terrestrial open refused for a rotation whose square is not finite has put its row in first: stock does not give the index back, the model does",
     script := [{ persona := 1, action := "RMRoot:rmtobject_open",
                  data := [("twRMRootIx", .ofNat 1), ("Name_wsRMTObjectId", .string "Mantle"), ("Type_bType", .ofNat 1),
                           ("Type_bSubtype", .ofNat 0), ("Type_bFiction", .ofNat 0), ("Owner_twRPersonaIx", .ofNat 1),
                           ("Resource_qwResource", .ofNat 0), ("Resource_sName", .string ""),
                           ("Resource_sReference", .string ""), ("Transform_Position_dX", .ofNat 0),
                           ("Transform_Position_dY", .ofNat 0), ("Transform_Position_dZ", .ofNat 0),
                           ("Transform_Rotation_dX", .ofNat 0), ("Transform_Rotation_dY", json_number "1.7976931348623157e308"),
                           ("Transform_Rotation_dZ", .ofNat 0), ("Transform_Rotation_dW", .ofNat 1),
                           ("Transform_Scale_dX", .ofNat 1), ("Transform_Scale_dY", .ofNat 1), ("Transform_Scale_dZ", .ofNat 1),
                           ("Bound_dX", .ofNat 1), ("Bound_dY", .ofNat 1), ("Bound_dZ", .ofNat 1),
                           ("Properties_bLockToGround", .ofNat 0), ("Properties_bYouth", .ofNat 0),
                           ("Properties_bAdult", .ofNat 0), ("Properties_bAvatar", .ofNat 0), ("bCoord", .ofNat 0),
                           ("dA", .null), ("dB", .null), ("dC", .null)] }],
     left := fun step cells => step.action.endsWith "rmtobject_open" && cells == ["RMTObject.next"] }]

/-! ## Laying a step to a finding

An unexplained step of a held script is laid to findings in one of two ways. Where the repaired side sends what
the model sends, and a finding names the cells left different, it is that finding. Otherwise every finding whose
shape the request has is cured in it, one after another, and the cured request is judged from the same map: the
step is laid to those findings only if the cured request is no longer unexplained, or is left unexplained by
cells a finding names. A shape alone lays nothing: a difference that stays when its supposed cause is taken out
is not that finding. A step laid to no finding is unrecorded. -/

def is_unexplained (judged : Judged) : Bool :=
  match judged.verdict with
  | .unexplained _ => true
  | _ => false

def laid_by_what_is_left (recorded : List Finding) (judged : Judged) : List String :=
  match judged.left_different with
  | some cells => (recorded.filter fun finding => finding.left judged.step cells).map (·.identifier)
  | none => []

def held_step_laid (recorded : List Finding) (all : Sides) (map : Map.Map) (step : Step) : Judged :=
  let judged := held_step all map step
  if !is_unexplained judged then judged
  else
    let by_what_is_left := laid_by_what_is_left recorded judged
    if !by_what_is_left.isEmpty then { judged with laid_to := by_what_is_left }
    else
      let (cured, shown) : Step × List String :=
        recorded.foldl (init := (step, [])) fun (current, names) finding =>
          match finding.cured current with
          | some next => (next, names ++ [finding.identifier])
          | none => (current, names)
      if shown.isEmpty then judged
      else
        let again := held_step all map cured
        if !is_unexplained again then { judged with laid_to := shown }
        else
          let rest := laid_by_what_is_left recorded again
          if rest.isEmpty then judged else { judged with laid_to := shown ++ rest }

def held_laid (recorded : List Finding) (all : Sides) (steps : List Step) : List Judged := Id.run do
  let mut map := Map.seed
  let mut out : Array Judged := #[]
  for step in steps do
    out := out.push (held_step_laid recorded all map step)
    match model_turn map step with
    | some (_, after) => map := after
    | none => pure ()
  pure out.toList

/-- A recogniser that claims every request and cures nothing. No step may be laid to it. -/
def claims_everything : Finding :=
  { identifier := "claims_everything", what := "a planted finding", script := [], cured := fun step => some step }

structure Counts where
  equal : Nat := 0
  departed : Nat := 0
  unexplained : Nat := 0
  text_differs : Nat := 0
  used : List (String × Nat) := []

def counted (judged : List Judged) : Counts :=
  judged.foldl (init := {}) fun counts entry =>
    let with_text := if entry.text_differs then { counts with text_differs := counts.text_differs + 1 } else counts
    match entry.verdict with
    | .equal => { with_text with equal := with_text.equal + 1 }
    | .unexplained _ => { with_text with unexplained := with_text.unexplained + 1 }
    | .departure causes =>
      { with_text with
        departed := with_text.departed + 1,
        used := causes.foldl (init := with_text.used) fun used cause =>
          match used.lookup cause.identifier with
          | some count => used.map fun (name, known) => if name == cause.identifier then (name, count + 1) else (name, known)
          | none => used ++ [(cause.identifier, 1)] }

def unused (table : List Departure) (counts : List Counts) : List String :=
  (table.filter fun entry => counts.all fun count => (count.used.lookup entry.identifier).isNone).map (·.identifier)

def summary (counts : Counts) : String :=
  s!"{counts.equal} equal, {counts.departed} departure, {counts.unexplained} unexplained; of the equal, {counts.text_differs} differ in the text of an Object and not in its reading"

inductive Portion where
  | both
  | gold
  | generated
  deriving BEq

def main (arguments : List String) : IO UInt32 := do
  let (mode, arguments) : Portion × List String :=
    match arguments with
    | "gold" :: rest => (.gold, rest)
    | "generated" :: rest => (.generated, rest)
    | rest => (.both, rest)
  match steps_of_text gold_text with
  | .error fault =>
    IO.eprintln s!"FAIL    {fault}"
    return 1
  | .ok gold =>
    let mut failed := false
    -- The two seeds, and the reach of the correspondence.
    let (encoded, missing) := database_of_map true Map.seed
    if !(state_differences seed encoded).isEmpty || !missing.isEmpty then
      IO.eprintln s!"FAIL    the two seeds do not correspond: {state_differences seed encoded} {missing}"
      failed := true
    for entry in departures do
      if entry.left_out.isNone && ((without.lookup entry.identifier).getD []).isEmpty then
        IO.eprintln s!"FAIL    the entry {entry.identifier} changes nothing"
        failed := true
    if miscounted_error.2 != 1 || late_counter.2 != 1 then
      IO.eprintln s!"FAIL    a planted control does not find its place: {miscounted_error.2}, {late_counter.2}"
      failed := true
    -- The model's own answers are the gold file's.
    let mut map := Map.seed
    let mut number := 0
    for step in gold do
      number := number + 1
      match model_turn map step with
      | some (side, after) =>
        if side.answer != some step.acknowledgement || side.recover.toList ++ side.events != step.pushed then
          IO.eprintln s!"FAIL    gold step {number} {step.action}: the model does not give what the gold file holds"
          failed := true
        map := after
      | none =>
        IO.eprintln s!"FAIL    gold step {number} {step.action}: the model does not answer"
        failed := true
    let report (label : String) (judged : List Judged) : IO Counts := do
      let mut place := 0
      for entry in judged do
        place := place + 1
        let laid := if entry.laid_to.isEmpty then "" else s!"open finding {", ".intercalate entry.laid_to}: "
        IO.println s!"{label}\t{place}\t{entry.step.action}\t{laid}{entry.verdict.line}"
      let counts := counted judged
      IO.println s!"spatial_fabric_stock_compare: {label}: {judged.length} steps: {summary counts}"
      for (name, count) in counts.used do
        IO.println s!"spatial_fabric_stock_compare: {label}: {name}: {count} steps"
      pure counts
    let with_gold := mode != .generated
    let with_generated := mode != .gold
    -- Everything below is worked at once, and reported in order.
    let count := ((arguments.getD 1 "").toNat?).getD 3000
    let seeds : List Nat :=
      match (arguments.drop 2).filterMap String.toNat? with
      | [] => [1]
      | given => given
    let scripts :=
      if with_generated then seeds.map fun seed_number => (seed_number, generated gold seed_number count) else []
    let chained_task := Task.spawn fun _ => if with_gold then chained (sides departures []) gold else []
    let held_task := Task.spawn fun _ => if with_gold then held (sides departures []) gold else []
    -- Only the generated run lays an unexplained step to a finding. With both at once every such step fails.
    let recorded : List Finding := if mode == .generated then findings else []
    let generated_tasks := scripts.map fun (seed_number, steps, dropped) =>
      (seed_number, steps, dropped, Task.spawn fun _ => held_laid recorded (sides departures []) steps)
    let server_default (setup : Setup) : Setup :=
      assumed setup fun assumptions => { assumptions with database_collation := "utf8mb4_0900_ai_ci" }
    let every_control : List (String × List Departure × Sides) :=
      [("a transcription in which call_Error counts two errors for one", departures, sides departures [miscounted_error.1]),
       ("a transcription in which an event moves the counter on by two", departures, sides departures [late_counter.1]),
       ("a transcription in which the matrix cells are not exchanged", departures,
        sides departures [call_RMTMatrix_Relative_repaired]),
       ("the table without the entry owner", departures.filter (·.identifier != "owner"),
        sides (departures.filter (·.identifier != "owner")) []),
       ("the table without the entry root_parent", departures.filter (·.identifier != "root_parent"),
        sides (departures.filter (·.identifier != "root_parent")) []),
       ("a database made with the server's default collation and not the tables', under searches that name none",
        departures, sides departures ((without.lookup "search_collation").getD []) server_default)]
    let controls := if with_gold then every_control else []
    let control_tasks := controls.map fun (name, table, all_sides) =>
      (name, table, Task.spawn fun _ => counted (held all_sides gold))
    let mut gold_counts : List Counts := []
    let mut gold_held : Counts := {}
    if with_gold then
      let gold_chained ← report "gold-chained" chained_task.get
      gold_held ← report "gold-held" held_task.get
      gold_counts := [gold_chained, gold_held]
    -- Generated scripts.
    let mut generated_counts : List Counts := []
    let mut unrecorded := 0
    let mut written := ""
    for (seed_number, steps, dropped, judged) in generated_tasks do
      let actions := (steps.map (·.action)).eraseDups.length
      let refused := (steps.filter fun step => !step.acknowledgement.startsWith "{\"nResult\":0").length
      IO.println s!"spatial_fabric_stock_compare: generated seed {seed_number}: {steps.length} steps over {actions} actions, {steps.length - refused} answered 0, {dropped} dropped because the model does not answer them"
      written := written ++ script_text seed_number steps
      generated_counts := generated_counts ++ [← report s!"generated-{seed_number}" judged.get]
      if mode == .generated then
        let apart := (judged.get.filter fun entry => is_unexplained entry && entry.laid_to.isEmpty).length
        unrecorded := unrecorded + apart
        for finding in findings do
          let shown := (judged.get.filter fun entry => entry.laid_to.contains finding.identifier).length
          IO.println s!"spatial_fabric_stock_compare: generated-{seed_number}: open finding {finding.identifier}: {shown} steps"
        IO.println s!"spatial_fabric_stock_compare: generated-{seed_number}: {apart} unexplained steps laid to no recorded finding"
    if with_generated then
      match arguments.head? with
      | some path =>
        if path != "-" then
          IO.FS.writeFile path written
          IO.println s!"spatial_fabric_stock_compare: generated scripts written to {path}"
      | none => pure ()
      if !written.isEmpty then
        IO.println s!"spatial_fabric_stock_compare: SHA-256 of the generated scripts {sha256 written.toUTF8}"
    match mode with
    | .both =>
      if (gold_counts ++ generated_counts).any fun counts => counts.unexplained > 0 then
        IO.eprintln "FAIL    a step is unexplained"
        failed := true
      for name in unused departures (gold_counts ++ generated_counts) do
        IO.eprintln s!"FAIL    the departure {name} is declared and no step needs it"
        failed := true
    | .gold =>
      if gold_counts.any fun counts => counts.unexplained > 0 then
        IO.eprintln "FAIL    a gold step is unexplained"
        failed := true
      let idle := unused departures gold_counts
      for entry in departures do
        if entry.generated_only && !idle.contains entry.identifier then
          IO.eprintln s!"FAIL    the departure {entry.identifier} is marked generated_only and a gold step needs it"
          failed := true
        if !entry.generated_only && idle.contains entry.identifier then
          IO.eprintln s!"FAIL    the departure {entry.identifier} is declared and no gold step needs it"
          failed := true
      let marked := (departures.filter (·.generated_only)).map (·.identifier)
      IO.println s!"spatial_fabric_stock_compare: gold: {departures.length - marked.length} departures are held to the gold script, {(departures.length - marked.length) - (idle.filter fun name => !marked.contains name).length} of them needed; left to the generated run: {marked}"
    | .generated =>
      if unrecorded > 0 then
        IO.eprintln s!"FAIL    {unrecorded} unexplained steps are laid to no recorded finding"
        failed := true
      let idle := unused departures generated_counts
      for entry in departures do
        if entry.generated_only then
          if idle.contains entry.identifier then
            IO.eprintln s!"FAIL    the departure {entry.identifier} is marked generated_only and no generated step needs it"
            failed := true
          else
            IO.println s!"spatial_fabric_stock_compare: generated: the departure {entry.identifier}, marked generated_only, is needed"
    -- Planted controls, on the gold script with every side held to the model's map.
    for (name, table, counted_task) in control_tasks do
      let counts := counted_task.get
      let idle := (unused table [counts]).filter fun entry => (gold_held.used.lookup entry).isSome
      if counts.unexplained > 0 || !idle.isEmpty then
        IO.println s!"spatial_fabric_stock_compare: control caught: {name}: {counts.unexplained} steps unexplained, entries no longer needed {idle}"
      else
        IO.eprintln s!"CONTROL PASSED (it must not): {name}"
        failed := true
    -- Each finding on its own script: still shown, laid to itself alone, and to nothing by a list without it or
    -- by a recogniser that cures nothing.
    if with_gold then
      let all_sides := sides departures []
      for finding in findings do
        let last (recorded : List Finding) : Option Judged := (held_laid recorded all_sides finding.script).getLast?
        match last findings with
        | some judged =>
          match judged.verdict with
          | .unexplained why =>
            IO.println s!"spatial_fabric_stock_compare: finding {finding.identifier}: {finding.what}: {short why}"
            if judged.laid_to != [finding.identifier] then
              IO.eprintln s!"FAIL    the finding {finding.identifier} is laid to {judged.laid_to} on its own script"
              failed := true
            let without_it := ((last (findings.filter (·.identifier != finding.identifier))).map (·.laid_to)).getD ["none"]
            let planted := ((last [claims_everything]).map (·.laid_to)).getD ["none"]
            if without_it.isEmpty && planted.isEmpty then
              IO.println s!"spatial_fabric_stock_compare: control caught: the findings without {finding.identifier}, and a recogniser that cures nothing: its script is laid to no finding"
            else
              IO.eprintln s!"CONTROL PASSED (it must not): the script of {finding.identifier} is laid to {without_it} without it, and to {planted} by a recogniser that cures nothing"
              failed := true
          | _ =>
            IO.eprintln s!"FAIL    the finding {finding.identifier} is no longer shown by its script"
            failed := true
        | none =>
          IO.eprintln s!"FAIL    the finding {finding.identifier} has no script"
          failed := true
    IO.println s!"spatial_fabric_stock_compare: OPEN: {findings.length} findings are recorded and not settled ({open_findings_issue}): {", ".intercalate (findings.map (·.identifier))}"
    let word : String :=
      match mode with
      | .both => ""
      | .gold => "_GOLD"
      | .generated => "_GENERATED"
    if failed then
      IO.eprintln s!"SPATIAL_FABRIC_STOCK_COMPARE{word}_FAIL"
      return 1
    IO.println s!"SPATIAL_FABRIC_STOCK_COMPARE{word}_PASS"
    return 0

end SpatialFabric.Stock

def main (arguments : List String) : IO UInt32 := SpatialFabric.Stock.main arguments
