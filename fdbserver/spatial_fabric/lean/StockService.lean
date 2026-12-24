/-
 * StockService.lean
 *
 * This source file is part of the V-Sekai fork of FoundationDB.
 *
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 *
 * Written, through the notes of design/stock, from MetaversalCorp/MSF_Map_Svc at commit
 * 315d1b0c91b29477ac640bae933dddad64f42273, Copyright 2025 Metaversal Corporation, licensed under the Apache
 * License, Version 2.0.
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
import StockSql
import StockTables
import StockFunctions
import StockRoot
import StockCelestial
import StockMatrix
import StockTerrestrial
import StockPhysical

/-!
# The stock service's part

The stock Node service takes an action's name and a JSON object, calls one stored procedure, and makes the
acknowledgement from the procedure's result sets; about once a second it empties the event queue and sends each
event as `refresh`. This file is that much of it and no more: enough to turn a request into a call, and the
call's result into texts that can be compared with the model's.

The service's source is not in this tree, and none of it was read for this file. Everything here is taken
from the notes in `design/stock/service.md` (sections 1, 3, 4, 5 and 6) and `design/stock/physical.md` (section 0),
which quote the source at `MSF_Map_Svc` commit `315d1b0c91b29477ac640bae933dddad64f42273`. It is written as the
notes say the code runs, not as they say it was meant: `unsubscribe` and a `subscribe` to no known class send
no acknowledgement, the three escapes are applied to a string before it is bound, the key is compared as
JavaScript's `==` compares, and `info` answers -2.

What the notes do not settle is a field of `Service`.
-/
namespace SpatialFabric.Stock

open SpatialFabric.Map (Json Double)

/-! ## JSON as `JSON.parse` reads it -/

def hexadecimal_number (characters : List Char) : Option Nat :=
  characters.foldl (init := some 0) fun sum character =>
    match sum, hexadecimal_value character with
    | some held, some digit => some (16 * held + digit)
    | _, _ => none

/-- The longest start of the characters that is a JSON number, or nothing. -/
def number_literal (characters : List Char) : List Char :=
  let (sign, unsigned) : List Char × List Char :=
    match characters with
    | '-' :: rest => (['-'], rest)
    | rest => ([], rest)
  let whole := unsigned.takeWhile Char.isDigit
  if whole.isEmpty || (whole.length > 1 && whole.head? == some '0') then []
  else
    let after_whole := unsigned.drop whole.length
    let (fraction, after_fraction) : List Char × List Char :=
      match after_whole with
      | '.' :: rest =>
        let digits := rest.takeWhile Char.isDigit
        if digits.isEmpty then ([], after_whole) else ('.' :: digits, rest.drop digits.length)
      | rest => ([], rest)
    let exponent : List Char :=
      match after_fraction with
      | mark :: rest =>
        if mark == 'e' || mark == 'E' then
          let (signed, digits_from) : List Char × List Char :=
            match rest with
            | '+' :: more => (['+'], more)
            | '-' :: more => (['-'], more)
            | more => ([], more)
          let digits := digits_from.takeWhile Char.isDigit
          if digits.isEmpty then [] else mark :: signed ++ digits
        else []
      | [] => []
    sign ++ whole ++ fraction ++ exponent

mutual
  /-- One value and what follows it. `none` when the text is not JSON, or holds half of a surrogate pair, which a
  Lean string cannot hold. -/
  partial def parse_value : List Char → Option (Json × List Char)
    | 'n' :: 'u' :: 'l' :: 'l' :: rest => some (.null, rest)
    | 't' :: 'r' :: 'u' :: 'e' :: rest => some (.boolean true, rest)
    | 'f' :: 'a' :: 'l' :: 's' :: 'e' :: rest => some (.boolean false, rest)
    | '"' :: rest => (parse_string rest []).map fun (words, after) => (.string words, after)
    | '[' :: rest =>
      match skip_space rest with
      | ']' :: after => some (.array [], after)
      | inner => parse_items inner []
    | '{' :: rest =>
      match skip_space rest with
      | '}' :: after => some (.object [], after)
      | inner => parse_members inner []
    | characters =>
      let literal := number_literal characters
      if literal.isEmpty then none
      else
        match Double.ofDecimal (String.ofList literal) with
        | some number => some (.number number, characters.drop literal.length)
        | none => none

  partial def skip_space : List Char → List Char
    | character :: rest => if is_space character then skip_space rest else character :: rest
    | [] => []

  partial def parse_string : List Char → List Char → Option (String × List Char)
    | '"' :: rest, written => some (String.ofList written.reverse, rest)
    | '\\' :: 'u' :: first :: second :: third :: fourth :: rest, written =>
      match hexadecimal_number [first, second, third, fourth] with
      | none => none
      | some unit =>
        if 0xD800 ≤ unit ∧ unit < 0xDC00 then
          match rest with
          | '\\' :: 'u' :: fifth :: sixth :: seventh :: eighth :: more =>
            match hexadecimal_number [fifth, sixth, seventh, eighth] with
            | some low =>
              if 0xDC00 ≤ low ∧ low < 0xE000 then
                parse_string more (Char.ofNat (0x10000 + (unit - 0xD800) * 1024 + (low - 0xDC00)) :: written)
              else none
            | none => none
          | _ => none
        else if 0xDC00 ≤ unit ∧ unit < 0xE000 then none
        else parse_string rest (Char.ofNat unit :: written)
    | '\\' :: escaped :: rest, written =>
      let character : Option Char :=
        match escaped with
        | '"' => some '"'
        | '\\' => some '\\'
        | '/' => some '/'
        | 'b' => some (Char.ofNat 8)
        | 'f' => some (Char.ofNat 12)
        | 'n' => some '\n'
        | 'r' => some '\r'
        | 't' => some '\t'
        | _ => none
      match character with
      | some read => parse_string rest (read :: written)
      | none => none
    | character :: rest, written => if character.toNat < 32 then none else parse_string rest (character :: written)
    | [], _ => none

  partial def parse_items (characters : List Char) (read : List Json) : Option (Json × List Char) :=
    match parse_value (skip_space characters) with
    | none => none
    | some (item, after) =>
      match skip_space after with
      | ',' :: more => parse_items more (item :: read)
      | ']' :: more => some (.array (item :: read).reverse, more)
      | _ => none

  partial def parse_members (characters : List Char) (read : List (String × Json)) : Option (Json × List Char) :=
    match skip_space characters with
    | '"' :: rest =>
      match parse_string rest [] with
      | none => none
      | some (name, after) =>
        match skip_space after with
        | ':' :: more =>
          match parse_value (skip_space more) with
          | none => none
          | some (value, tail) =>
            match skip_space tail with
            | ',' :: next => parse_members next ((name, value) :: read)
            | '}' :: next => some (.object ((name, value) :: read).reverse, next)
            | _ => none
        | _ => none
    | _ => none
end

/-- A whole text as one value. -/
def parse_json (text : String) : Option Json :=
  match parse_value (skip_space text.toList) with
  | some (value, rest) => if (skip_space rest).isEmpty then some value else none
  | none => none

/-! ## From an action to a call -/

def stock_routines : List Routine :=
  functions_routines ++ root_routines ++ celestial_routines ++ matrix_routines ++ terrestrial_routines ++
    physical_routines

/-- The stock service and what it stands on. The last five fields are the stock behaviour as it is; a comparison
changes one to say what a decision of `design/stock/README.md` changed. -/
structure Service where
  /-- The stock routines, with any that stand in their place, under the assumptions made of MySQL. -/
  world : World := World.of {} stock_routines
  /-- The address the service takes the client to have, as the text it hands the procedure. The log keeps it as
  four bytes, and an address that is not four numbers with points between cannot be kept at all. -/
  address : String := "127.0.0.1"
  /-- `MVSF.key` of the settings. -/
  key : String := "gate-key"
  /-- The settings name no `Info`, so `info` reads no file. -/
  info_configured : Bool := false
  /-- A string is escaped three ways before it is bound. -/
  escapes_strings : Bool := true
  /-- `unsubscribe` sends no acknowledgement. -/
  acknowledges_unsubscribe : Bool := false
  /-- A `subscribe` to a class outside the table sends no acknowledgement. -/
  refuses_unknown_class : Bool := false
  /-- The key is compared as JavaScript's `==` compares. -/
  key_as_string_only : Bool := false
  /-- A member is of the type JSON gives it and nothing is converted: a string where a number is wanted, a number
  where a text is wanted, and a class that is no number are refused before any call. As shipped the driver binds
  whatever it is given and MySQL converts it. -/
  converts_nothing : Bool := false

def physical_fields : List String :=
  ["Name_wsRMPObjectId", "Type_bType", "Type_bSubtype", "Type_bFiction", "Type_bMovable", "Owner_twRPersonaIx",
   "Resource_qwResource", "Resource_sName", "Resource_sReference", "Transform_Position_dX", "Transform_Position_dY",
   "Transform_Position_dZ", "Transform_Rotation_dX", "Transform_Rotation_dY", "Transform_Rotation_dZ",
   "Transform_Rotation_dW", "Transform_Scale_dX", "Transform_Scale_dY", "Transform_Scale_dZ", "Bound_dX", "Bound_dY",
   "Bound_dZ"]

def celestial_fields : List String :=
  ["Name_wsRMCObjectId", "Type_bType", "Type_bSubtype", "Type_bFiction", "Owner_twRPersonaIx", "Resource_qwResource",
   "Resource_sName", "Resource_sReference", "Transform_Position_dX", "Transform_Position_dY", "Transform_Position_dZ",
   "Transform_Rotation_dX", "Transform_Rotation_dY", "Transform_Rotation_dZ", "Transform_Rotation_dW",
   "Transform_Scale_dX", "Transform_Scale_dY", "Transform_Scale_dZ", "Orbit_Spin_dttxPeriod", "Orbit_Spin_dttxOrigin",
   "Orbit_Spin_dA", "Orbit_Spin_dB", "Bound_dX", "Bound_dY", "Bound_dZ", "Properties_fMass", "Properties_fGravity",
   "Properties_fColor", "Properties_fBrightness", "Properties_fReflectivity"]

def terrestrial_fields : List String :=
  ["Name_wsRMTObjectId", "Type_bType", "Type_bSubtype", "Type_bFiction", "Owner_twRPersonaIx", "Resource_qwResource",
   "Resource_sName", "Resource_sReference", "Transform_Position_dX", "Transform_Position_dY", "Transform_Position_dZ",
   "Transform_Rotation_dX", "Transform_Rotation_dY", "Transform_Rotation_dZ", "Transform_Rotation_dW",
   "Transform_Scale_dX", "Transform_Scale_dY", "Transform_Scale_dZ", "Bound_dX", "Bound_dY", "Bound_dZ",
   "Properties_bLockToGround", "Properties_bYouth", "Properties_bAdult", "Properties_bAvatar", "bCoord", "dA", "dB",
   "dC"]

def transform_fields : List String :=
  ["Transform_Position_dX", "Transform_Position_dY", "Transform_Position_dZ", "Transform_Rotation_dX",
   "Transform_Rotation_dY", "Transform_Rotation_dZ", "Transform_Rotation_dW", "Transform_Scale_dX", "Transform_Scale_dY",
   "Transform_Scale_dZ"]

/-- Each action that calls the database: its procedure, and the request's members it hands over, in order
(`service.md` 1.2 to 1.4, `physical.md` 0). The address and the persona go before them. -/
def procedure_actions : List (String × String × List String) :=
  [("RMRoot:update", "get_RMRoot_Update", ["twRMRootIx"]),
   ("RMRoot:name", "set_RMRoot_Name", ["twRMRootIx", "Name_wsRMRootId"]),
   ("RMRoot:owner", "set_RMRoot_Owner", ["twRMRootIx", "Owner_twRPersonaIx"]),
   ("RMRoot:rmcobject_close", "set_RMRoot_RMCObject_Close", ["twRMRootIx", "twRMCObjectIx_Close", "bDeleteAll"]),
   ("RMRoot:rmcobject_open", "set_RMRoot_RMCObject_Open", "twRMRootIx" :: celestial_fields),
   ("RMRoot:rmpobject_close", "set_RMRoot_RMPObject_Close", ["twRMRootIx", "twRMPObjectIx_Close", "bDeleteAll"]),
   ("RMRoot:rmpobject_open", "set_RMRoot_RMPObject_Open", "twRMRootIx" :: physical_fields),
   ("RMRoot:rmtobject_close", "set_RMRoot_RMTObject_Close", ["twRMRootIx", "twRMTObjectIx_Close", "bDeleteAll"]),
   ("RMRoot:rmtobject_open", "set_RMRoot_RMTObject_Open", "twRMRootIx" :: terrestrial_fields),
   ("RMCObject:update", "get_RMCObject_Update", ["twRMCObjectIx"]),
   ("RMCObject:search", "search_RMCObject", ["twRMCObjectIx", "dX", "dY", "dZ", "sText"]),
   ("RMCObject:bound", "set_RMCObject_Bound", ["twRMCObjectIx", "Bound_dX", "Bound_dY", "Bound_dZ"]),
   ("RMCObject:name", "set_RMCObject_Name", ["twRMCObjectIx", "Name_wsRMCObjectId"]),
   ("RMCObject:orbit", "set_RMCObject_Orbit",
    ["twRMCObjectIx", "Orbit_dttxPeriod", "Orbit_dttxOrigin", "Orbit_dA", "Orbit_dB", "Orbit_Precession_dX",
     "Orbit_Precession_dY", "Orbit_Precession_dZ", "Orbit_Axis_dX", "Orbit_Axis_dY"]),
   ("RMCObject:owner", "set_RMCObject_Owner", ["twRMCObjectIx", "Owner_twRPersonaIx"]),
   ("RMCObject:properties", "set_RMCObject_Properties",
    ["twRMCObjectIx", "Properties_fMass", "Properties_fGravity", "Properties_fColor", "Properties_fBrightness",
     "Properties_fReflectivity"]),
   ("RMCObject:resource", "set_RMCObject_Resource",
    ["twRMCObjectIx", "Resource_qwResource", "Resource_sName", "Resource_sReference"]),
   ("RMCObject:rmcobject_close", "set_RMCObject_RMCObject_Close", ["twRMCObjectIx", "twRMCObjectIx_Close", "bDeleteAll"]),
   ("RMCObject:rmcobject_open", "set_RMCObject_RMCObject_Open", "twRMCObjectIx" :: celestial_fields),
   ("RMCObject:rmtobject_close", "set_RMCObject_RMTObject_Close", ["twRMCObjectIx", "twRMTObjectIx_Close", "bDeleteAll"]),
   ("RMCObject:rmtobject_open", "set_RMCObject_RMTObject_Open", "twRMCObjectIx" :: terrestrial_fields),
   ("RMCObject:position", "set_RMCObject_Position",
    ["twRMCObjectIx", "Transform_Position_dX", "Transform_Position_dY", "Transform_Position_dZ"]),
   ("RMCObject:precession", "set_RMCObject_Precession", ["twRMCObjectIx", "Precession_dX", "Precession_dY", "Precession_dZ"]),
   ("RMCObject:ring", "set_RMCObject_Ring", ["twRMCObjectIx", "Ring_dInner", "Ring_dOuter"]),
   ("RMCObject:rotation", "set_RMCObject_Rotation",
    ["twRMCObjectIx", "Transform_Rotation_dX", "Transform_Rotation_dY", "Transform_Rotation_dZ", "Transform_Rotation_dW"]),
   ("RMCObject:scale", "set_RMCObject_Scale",
    ["twRMCObjectIx", "Transform_Scale_dX", "Transform_Scale_dY", "Transform_Scale_dZ"]),
   ("RMCObject:spin", "set_RMCObject_Spin",
    ["twRMCObjectIx", "Spin_dttxPeriod", "Spin_dttxOrigin", "Transform_Position_dX", "Transform_Position_dY",
     "Transform_Position_dZ"]),
   ("RMCObject:type", "set_RMCObject_Type", ["twRMCObjectIx", "Type_bType", "Type_bSubtype", "Type_bFiction"]),
   ("RMTObject:update", "get_RMTObject_Update", ["twRMTObjectIx"]),
   ("RMTObject:search", "search_RMTObject", ["twRMTObjectIx", "dX", "dY", "dZ", "sText"]),
   ("RMTObject:bound", "set_RMTObject_Bound", ["twRMTObjectIx", "Bound_dX", "Bound_dY", "Bound_dZ"]),
   ("RMTObject:name", "set_RMTObject_Name", ["twRMTObjectIx", "Name_wsRMTObjectId"]),
   ("RMTObject:owner", "set_RMTObject_Owner", ["twRMTObjectIx", "Owner_twRPersonaIx"]),
   ("RMTObject:properties", "set_RMTObject_Properties",
    ["twRMTObjectIx", "Properties_bLockToGround", "Properties_bYouth", "Properties_bAdult", "Properties_bAvatar"]),
   ("RMTObject:resource", "set_RMTObject_Resource",
    ["twRMTObjectIx", "Resource_qwResource", "Resource_sName", "Resource_sReference"]),
   ("RMTObject:rmpobject_close", "set_RMTObject_RMPObject_Close", ["twRMTObjectIx", "twRMPObjectIx_Close", "bDeleteAll"]),
   ("RMTObject:rmpobject_open", "set_RMTObject_RMPObject_Open", "twRMTObjectIx" :: physical_fields),
   ("RMTObject:rmtobject_close", "set_RMTObject_RMTObject_Close", ["twRMTObjectIx", "twRMTObjectIx_Close", "bDeleteAll"]),
   ("RMTObject:rmtobject_open", "set_RMTObject_RMTObject_Open", "twRMTObjectIx" :: terrestrial_fields),
   ("RMTObject:transform", "set_RMTObject_Transform", "twRMTObjectIx" :: transform_fields ++ ["bCoord", "dA", "dB", "dC"]),
   ("RMTObject:type", "set_RMTObject_Type", ["twRMTObjectIx", "Type_bType", "Type_bSubtype", "Type_bFiction"]),
   ("RMPObject:update", "get_RMPObject_Update", ["twRMPObjectIx"]),
   ("RMPObject:bound", "set_RMPObject_Bound", ["twRMPObjectIx", "Bound_dX", "Bound_dY", "Bound_dZ"]),
   ("RMPObject:name", "set_RMPObject_Name", ["twRMPObjectIx", "Name_wsRMPObjectId"]),
   ("RMPObject:owner", "set_RMPObject_Owner", ["twRMPObjectIx", "Owner_twRPersonaIx"]),
   ("RMPObject:resource", "set_RMPObject_Resource",
    ["twRMPObjectIx", "Resource_qwResource", "Resource_sName", "Resource_sReference"]),
   ("RMPObject:rmpobject_close", "set_RMPObject_RMPObject_Close", ["twRMPObjectIx", "twRMPObjectIx_Close", "bDeleteAll"]),
   ("RMPObject:rmpobject_open", "set_RMPObject_RMPObject_Open", "twRMPObjectIx" :: physical_fields),
   ("RMPObject:parent", "set_RMPObject_Parent", ["twRMPObjectIx", "wClass", "twObjectIx"]),
   ("RMPObject:transform", "set_RMPObject_Transform", "twRMPObjectIx" :: transform_fields),
   ("RMPObject:type", "set_RMPObject_Type",
    ["twRMPObjectIx", "Type_bType", "Type_bSubtype", "Type_bFiction", "Type_bMovable"])]

/-- `subscribe`'s table of classes: the parameter and the procedure of each (`service.md` 3.1). -/
def subscription_classes : List (String × String × String) :=
  [("70", "twRMRootIx", "get_RMRoot_Update"), ("71", "twRMCObjectIx", "get_RMCObject_Update"),
   ("72", "twRMTObjectIx", "get_RMTObject_Update"), ("73", "twRMPObjectIx", "get_RMPObject_Update")]

/-- A request read by `JSON.parse` keeps the last of two members of one name. -/
def member (data : List (String × Json)) (name : String) : Option Json :=
  (data.reverse.find? (·.1 == name)).map (·.2)

/-- The service's third escape, applied to every string of a socket request before it is bound: the control
characters go, a quote is doubled, a backslash is doubled, and a double quote gets a backslash. -/
def escaped (text : String) : String :=
  let kept := text.toList.filter fun character =>
    !(character.toNat ≤ 0x1F || (0x7F ≤ character.toNat && character.toNat ≤ 0x9F))
  String.join (kept.map fun character =>
    if character == '\'' then "''" else if character == '\\' then "\\\\" else if character == '"' then "\\\"" else String.singleton character)

/-- One member as the driver binds it. A number is written as JavaScript writes it, and MySQL reads that text:
with an exponent it is a `DOUBLE`, with a point an exact decimal, otherwise a whole number. `none` is a member
the service refuses: missing, a boolean, an array or an object. -/
def bound_value (service : Service) : Option Json → Option Val
  | some (.number number) =>
    let written := number.toJavaScript
    if written.contains 'e' then some (.real number)
    else
      -- MySQL reads the digits written, which past seventeen are not the double's own: the most negative BIGINT
      -- is written `-9223372036854776000`, which no BIGINT holds.
      match parse_number {} written with
      | some (exact, _) =>
        if written.contains '.' then some (.dec exact ((written.splitOn ".").getD 1 "").length)
        else some (.int exact.num)
      | none => none
  | some (.string words) => some (.str (if service.escapes_strings then escaped words else words))
  | some .null => some .null
  | _ => none

/-- A value of a result set as the driver hands it to JavaScript. -/
def json_of_value : Val → Except Failure Json
  | .null => .ok .null
  | .int value => .ok (.number (Double.ofInt value))
  | .dec value scale => .ok (.string (decimal_text value scale))
  | .real value => .ok (.number value)
  | .str value => .ok (.string value)
  | .bin _ => .error (.unsupported "a binary string in a result set")

def json_of_set (set : ResultSet) : Except Failure Json := do
  if set.names.any (· == "") then throw (.unsupported "a result set with a column that has no name")
  let rows ← set.rows.mapM fun row => do
    let values ← row.mapM json_of_value
    pure (Json.object (set.names.zip values))
  pure (.array rows)

/-- What the service makes of one call: the database after it, the answer, and the error behind a -1. After an
SQL error the next call is taken to find a clean connection. The stock pool hands the same connection out again
with its temporary tables and its open transaction still there, so on a real server every later call on it
fails until the pool drops it (`service.md` 8 V10); that is not followed here. -/
def call_answer (service : Service) (database : Database) (procedure : String) (values : List Val) :
    Except Failure (Database × Json × Int × Option String) :=
  match call_from_outside service.world database procedure values with
  | (after, .ok (sets, result)) => do
    let listed ← sets.mapM json_of_set
    let code ← json_of_value result
    let number : Int :=
      match result with
      | .int value => value
      | _ => -1
    pure (after, .object [("nResult", code), ("aResultSet", .array listed)], number, none)
  | (reached, .error (.sql code message)) =>
    .ok (reached.as_new_connection, .object [("nResult", .ofInt (-1)), ("aResultSet", .array [])], -1,
      some s!"SQL error {code}: {message}")
  | (_, .error failure) => .error failure

/-- A member a procedure takes as text: a name, a resource's name or reference, a search's text. -/
def text_field (field : String) : Bool :=
  field.startsWith "Name_" || field == "Resource_sName" || field == "Resource_sReference" || field == "sText"

/-- A member of another type than its parameter: a string for a number, or a number for a text. -/
def mistyped (field : String) : Option Json → Bool
  | some (.string _) => !text_field field
  | some (.number _) => text_field field
  | _ => false

/-- The values of a call: the address, the persona, then each member named. `none` when one is refused. -/
def composed (service : Service) (persona : Int) (data : List (String × Json)) (fields : List String) : Option (List Val) :=
  if service.converts_nothing && fields.any (fun field => mistyped field (member data field)) then none
  else
    (fields.mapM fun field => bound_value service (member data field)).map fun values =>
      .str service.address :: .int persona :: values

/-- JavaScript's `String (value)`, as far as a request's member goes. -/
partial def javascript_string : Json → String
  | .null => "null"
  | .boolean value => if value then "true" else "false"
  | .number value => value.toJavaScript
  | .string value => value
  | .array items =>
    ",".intercalate (items.map fun item =>
      match item with
      | .null => ""
      | other => javascript_string other)
  | .object _ => "[object Object]"

def javascript_truthy : Json → Bool
  | .null => false
  | .boolean value => value
  | .number value => !value.is_zero
  | .string value => !value.isEmpty
  | _ => true

/-- JavaScript's `value == key` for a key that is a string and no number: a string equal to it, or an array or
an object that turns into it. -/
def loosely_equals (value : Json) (key : String) : Bool :=
  match value with
  | .string words => words == key
  | .array _ => javascript_string value == key
  | .object _ => javascript_string value == key
  | _ => false

structure Reply where
  database : Database
  /-- The acknowledgement, canonical, or `none` when the service never sends one. -/
  answer : Option String
  /-- What `subscribe` sends as `recover` before it acknowledges. -/
  recover : Option String := none
  /-- The persona the session has from now on, when the action sets it. -/
  persona : Option Int := none
  /-- The error behind an answer of -1. -/
  error : Option String := none

def no_call (database : Database) : Reply :=
  { database, answer := some (Json.object [("nResult", .ofInt (-1)), ("aResultSet", .array [])]).render }

/-- One socket event. `persona` is the session's, 0 before a login. -/
def serve (service : Service) (database : Database) (persona : Int) (action : String) (data : List (String × Json)) :
    Except Failure Reply :=
  match procedure_actions.find? (·.1 == action) with
  | some (_, procedure, fields) =>
    match composed service persona data fields with
    | none => .ok (no_call database)
    | some values => do
      let (after, answer, _, error) ← call_answer service database procedure values
      pure { database := after, answer := some answer.render, error }
  | none =>
    if action == "subscribe" then
      let chosen : Option (String × String × String) :=
        match member data "wClass_Object" with
        | some value =>
          let a_number : Bool :=
            match value with
            | .number _ => true
            | _ => false
          if service.converts_nothing && !a_number then none
          else if javascript_truthy value then subscription_classes.find? (·.1 == javascript_string value)
          else none
        | none => none
      match chosen with
      | none =>
        .ok { database,
              answer := if service.refuses_unknown_class then some (Json.object [("nResult", .ofInt (-1))]).render else none }
      | some (_, parameter, procedure) =>
        let renamed : List (String × Json) :=
          match member data "twObjectIx" with
          | some value => [(parameter, value)]
          | none => []
        match composed service persona renamed [parameter] with
        | none => .ok (no_call database)
        | some values => do
          let (after, answer, result, error) ← call_answer service database procedure values
          if result == 0 && error.isNone then
            -- The room is named from the first row's object; a first set with no row, or an object that is not
            -- JSON, throws, and nothing is sent.
            let first : Option Json :=
              match answer with
              | .object members =>
                match members.lookup "aResultSet" with
                | some (.array (.array (.object row :: _) :: _)) =>
                  match row.lookup "Object" with
                  | some (.string words) => parse_json words
                  | _ => none
                | _ => none
              | _ => none
            match first with
            | none => pure { database := after, answer := none }
            | some _ =>
              pure { database := after, recover := some answer.render,
                     answer := some (Json.object [("nResult", .ofInt 0), ("aResultSet", .array [])]).render }
          else pure { database := after, answer := some answer.render, error }
    else if action == "unsubscribe" then
      .ok { database,
            answer := if service.acknowledges_unsubscribe then
              some (Json.object [("nResult", .ofInt 0), ("aResultSet", .array [])]).render else none }
    else if action == "RMCObject:info" || action == "RMTObject:info" || action == "RMPObject:info" then
      if service.info_configured then .error (.unsupported "info with a file to read")
      else .ok { database, answer := some (Json.object [("nResult", .ofInt (-2))]).render }
    else if action == "login" then
      let holds : Bool :=
        match member data "acToken64U_RP1" with
        | some value =>
          if service.key_as_string_only then
            (match value with
             | .string words => words == service.key
             | _ => false)
          else loosely_equals value service.key
        | none => false
      if holds then
        .ok { database, persona := some 1,
              answer := some (Json.object [("nResult", .ofInt 0), ("sSessionToken", .string service.key)]).render }
      else .ok { database, answer := some (Json.object [("nResult", .ofInt (-1))]).render }
    else if action == "logout" then
      .ok { database, persona := some 0, answer := some (Json.object [("nResult", .ofInt 0)]).render }
    else .ok { database, answer := some (Json.object [("nResult", .ofInt (-1))]).render }

/-- The poller: `etl_Events` until the queue is empty, each row's text read as JSON and sent as `refresh`. The
second part is the events, canonical. A text that is not JSON throws in the service and loses the rest of its
batch; here it stops the run. -/
partial def drained (service : Service) (database : Database) (sent : List String) :
    Except Failure (Database × List String) :=
  match call_from_outside service.world database "etl_Events" [] with
  | (after, .ok (sets, result)) =>
    match sets, result with
    | [events, count], .int 0 => do
      let texts ← events.rows.mapM fun row =>
        match row with
        | [.str words] =>
          match parse_json words with
          | some event => pure event.render
          | none => throw (Failure.unsupported s!"an event that is not JSON: {words}")
        | _ => throw (Failure.unsupported "an event row of another shape")
      match count.rows with
      | [[.int left]] => if left > 0 then drained service after (sent ++ texts) else pure (after, sent ++ texts)
      | _ => throw (Failure.unsupported "the count of events left, of another shape")
    | _, _ => pure (after, sent)
  | (reached, .error (.sql _ _)) => pure (reached.as_new_connection, sent)
  | (_, .error failure) => .error failure

end SpatialFabric.Stock
