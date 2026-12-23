/-
 * MapObjects.lean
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

/-!
# The stored map, and its texts

What the stock map database holds for the first slice (roots and physical objects), and the three texts made
from it: an object, an acknowledgement, an event. Written from `design/stock/physical.md` sections 2 and 3
and `design/stock/root.md` sections 2 and 3.

Every text is canonical JavaScript: what `JSON.stringify(JSON.parse(text))` gives. The stock database writes
spaces between tokens and numbers as mantissa and exponent (`1.5e+2`); the model writes `150`. Member order is
the stock functions' order.
-/
namespace SpatialFabric.Map

/-! ## Numbers -/

/-- A number as an exact decimal: plus or minus `coefficient` times ten to the `exponent`.

The model does no binary floating point. A number prints exactly as JavaScript prints the double nearest to it
on these conditions, which nothing here checks:

- it has at most 15 significant digits, or it is an integer below 2^53; or
- it has 16 or 17 significant digits and is written as the shortest decimal that reads back as its double
  (`134.65382385253906`, `0.7071067811865476`);
- its magnitude is one a double holds (below about 1.8e308, and not below about 5e-324).

There is no negative zero: JavaScript prints it as `0`. -/
structure Number where
  negative : Bool
  coefficient : Nat
  exponent : Int
  deriving Repr, BEq, Inhabited

def stripTrailingZeros : Nat → Nat → Int → Nat × Int
  | 0, coefficient, exponent => (coefficient, exponent)
  | fuel + 1, coefficient, exponent =>
    if coefficient != 0 && coefficient % 10 == 0 then stripTrailingZeros fuel (coefficient / 10) (exponent + 1)
    else (coefficient, exponent)

/-- The one form of a value, so that equal numbers are equal structures. -/
def Number.make (negative : Bool) (coefficient : Nat) (exponent : Int) : Number :=
  if coefficient == 0 then { negative := false, coefficient := 0, exponent := 0 }
  else
    let (stripped, raised) := stripTrailingZeros (toString coefficient).length coefficient exponent
    { negative, coefficient := stripped, exponent := raised }

def Number.ofInt (value : Int) : Number := Number.make (value < 0) value.natAbs 0

/-- `coefficient` times ten to the `exponent`: `ofDecimal 25 (-1)` is 2.5. -/
def Number.ofDecimal (coefficient : Int) (exponent : Int) : Number :=
  Number.make (coefficient < 0) coefficient.natAbs exponent

def Number.isNegative (number : Number) : Bool := number.negative && number.coefficient != 0

/-- The nearest integer, a half going away from zero, as MySQL assigns a number to an integer parameter. -/
def Number.rounded (number : Number) : Int :=
  let magnitude : Nat :=
    if number.exponent ≥ 0 then number.coefficient * 10 ^ number.exponent.toNat
    else
      let scale := 10 ^ (-number.exponent).toNat
      (2 * number.coefficient + scale) / (2 * scale)
  if number.negative then -(magnitude : Int) else magnitude

def zeros (count : Int) : String := String.ofList (List.replicate count.toNat '0')

/-- ECMAScript's `Number::toString`: `150`, `0.5`, `1e+21`, `1e-7`. -/
def Number.text (number : Number) : String :=
  if number.coefficient == 0 then "0"
  else
    let digits := (toString number.coefficient).toList
    let count : Int := digits.length
    let point : Int := count + number.exponent
    let sign := if number.negative then "-" else ""
    if count ≤ point ∧ point ≤ 21 then sign ++ String.ofList digits ++ zeros (point - count)
    else if 0 < point ∧ point ≤ 21 then
      sign ++ String.ofList (digits.take point.toNat) ++ "." ++ String.ofList (digits.drop point.toNat)
    else if -6 < point ∧ point ≤ 0 then sign ++ "0." ++ zeros (-point) ++ String.ofList digits
    else
      let power := point - 1
      let fraction := digits.drop 1
      sign ++ String.ofList (digits.take 1) ++ (if fraction.isEmpty then "" else "." ++ String.ofList fraction) ++
        (if power < 0 then "e-" else "e+") ++ toString power.natAbs

def digitsValue (characters : List Char) : Option Nat :=
  if characters.isEmpty || !characters.all Char.isDigit then none
  else some (characters.foldl (fun value character => value * 10 + (character.toNat - '0'.toNat)) 0)

/-- A number from text, as the database reads a string given for a numeric parameter. The stock sources do not
give MySQL's grammar; this one is a sign, digits, a fraction and an exponent of at most three digits, with
nothing before or after. -/
def Number.parse (text : String) : Option Number :=
  let characters := text.toList
  let (negative, unsigned) : Bool × List Char :=
    match characters with
    | '-' :: rest => (true, rest)
    | '+' :: rest => (false, rest)
    | _ => (false, characters)
  let isExponentMark (character : Char) : Bool := character == 'e' || character == 'E'
  let mantissa := unsigned.takeWhile (!isExponentMark ·)
  let afterMantissa := unsigned.dropWhile (!isExponentMark ·)
  let whole := mantissa.takeWhile (· != '.')
  let afterWhole := mantissa.dropWhile (· != '.')
  let fraction := afterWhole.drop 1
  let exponent : Option Int :=
    match afterMantissa with
    | [] => some 0
    | _ :: '-' :: digits => if digits.length > 3 then none else (digitsValue digits).map fun value => -(value : Int)
    | _ :: '+' :: digits => if digits.length > 3 then none else (digitsValue digits).map fun value => (value : Int)
    | _ :: digits => if digits.length > 3 then none else (digitsValue digits).map fun value => (value : Int)
  match digitsValue whole, (if afterWhole.isEmpty then some 0 else digitsValue fraction), exponent with
  | some wholeValue, some fractionValue, some power =>
    let places := if afterWhole.isEmpty then 0 else fraction.length
    some (Number.make negative (wholeValue * 10 ^ places + fractionValue) (power - places))
  | _, _, _ => none

/-! ## JSON -/

inductive Json where
  | null
  | boolean (value : Bool)
  | number (value : Number)
  | string (value : String)
  | array (items : List Json)
  | object (members : List (String × Json))
  deriving Inhabited

def hexadecimalDigit (value : Nat) : Char :=
  if value < 10 then Char.ofNat ('0'.toNat + value) else Char.ofNat ('a'.toNat + value - 10)

def escapeCharacter (character : Char) : String :=
  if character == '"' then "\\\""
  else if character == '\\' then "\\\\"
  else if character.toNat == 8 then "\\b"
  else if character.toNat == 12 then "\\f"
  else if character == '\n' then "\\n"
  else if character == '\r' then "\\r"
  else if character == '\t' then "\\t"
  else if character.toNat < 32 then
    "\\u00" ++ String.ofList [hexadecimalDigit (character.toNat / 16), hexadecimalDigit (character.toNat % 16)]
  else String.singleton character

/-- A string as `JSON.stringify` writes it. A Lean string holds no lone surrogate, the one other thing
`JSON.stringify` escapes. -/
def quote (text : String) : String := "\"" ++ String.join (text.toList.map escapeCharacter) ++ "\""

/-- The index, when JavaScript takes a member's name for an array index: a decimal number below 2^32 - 1 with
no leading zero. -/
def arrayIndex (name : String) : Option Nat :=
  let characters := name.toList
  if characters.length > 10 || (characters.length > 1 && characters.head? == some '0') then none
  else (digitsValue characters).filter (· < 4294967295)

def insertByIndex (entry : Nat × String × String) : List (Nat × String × String) → List (Nat × String × String)
  | [] => [entry]
  | head :: rest => if entry.1 < head.1 then entry :: head :: rest else head :: insertByIndex entry rest

/-- Members in JavaScript's order: index names first, rising, then the rest as first written. A name written
twice keeps its first place and its last value. -/
def orderMembers (members : List (String × String)) : List (String × String) :=
  let merged := members.foldl (init := ([] : List (String × String))) fun kept (name, value) =>
    if kept.any (·.1 == name) then kept.map fun member => if member.1 == name then (name, value) else member
    else kept ++ [(name, value)]
  let indexed := merged.filterMap fun (name, value) => (arrayIndex name).map fun index => (index, name, value)
  let named := merged.filter fun (name, _) => (arrayIndex name).isNone
  (indexed.foldl (fun sorted entry => insertByIndex entry sorted) []).map (fun (_, name, value) => (name, value)) ++
    named

mutual
  /-- The canonical text of a value. -/
  def Json.render : Json → String
    | .null => "null"
    | .boolean value => if value then "true" else "false"
    | .number value => value.text
    | .string value => quote value
    | .array items => "[" ++ ",".intercalate (renderItems items) ++ "]"
    | .object members =>
      "{" ++ ",".intercalate ((orderMembers (renderMembers members)).map fun (name, value) =>
        quote name ++ ":" ++ value) ++ "}"
  def renderItems : List Json → List String
    | [] => []
    | item :: rest => item.render :: renderItems rest
  def renderMembers : List (String × Json) → List (String × String)
    | [] => []
    | (name, value) :: rest => (name, value.render) :: renderMembers rest
end

def Json.ofNat (value : Nat) : Json := .number (Number.ofInt value)
def Json.ofInt (value : Int) : Json := .number (Number.ofInt value)

/-! ## The rows -/

def classRoot : Nat := 70
def classCelestial : Nat := 71
def classTerrestrial : Nat := 72
def classPhysical : Nat := 73

def flagsFull : Nat := 32
def flagsPartial : Nat := 16
def eventFlagsOpen : Nat := 1
def eventFlagsClose : Nat := 2
def eventFlagsChange : Nat := 16
def subtypeAttachment : Nat := 255

structure Triple where
  x : Number
  y : Number
  z : Number
  deriving Repr, BEq, Inhabited

structure Quadruple where
  x : Number
  y : Number
  z : Number
  w : Number
  deriving Repr, BEq, Inhabited

/-- A row of `RMRoot`. -/
structure Root where
  parentClass : Nat
  parentIndex : Nat
  index : Nat
  eventCounter : Nat
  flags : Nat
  name : String
  owner : Int
  deriving Repr, BEq, Inhabited

/-- A row of `RMPObject`. `flags` is stored and never sent; the owner likewise. -/
structure Physical where
  parentClass : Nat
  parentIndex : Nat
  index : Nat
  eventCounter : Nat
  flags : Nat
  name : String
  type : Nat
  subtype : Nat
  fiction : Nat
  movable : Nat
  owner : Int
  resource : Int
  resourceName : String
  resourceReference : String
  position : Triple
  rotation : Quadruple
  scale : Triple
  bound : Triple
  deriving Repr, BEq, Inhabited

/-- A row of `RMRootLog` or `RMPObjectLog`, without its time and address. No action reads the log. -/
structure LogRow where
  operation : Nat
  persona : Int
  index : Int
  deriving Repr, BEq, Inhabited

/-- The map. `physicals` is kept in rising index order, and `nextPhysicalIndex` is never given out twice. -/
structure Map where
  roots : List Root
  physicals : List Physical
  nextPhysicalIndex : Nat
  administrators : List Int
  rootLog : List LogRow
  physicalLog : List LogRow
  deriving Repr, BEq, Inhabited

/-- The parent a root shows. The vendor's schema page gives 0 and 0; the stock seed row holds 52 and 1. -/
def seedRootParentClass : Nat := 0
def seedRootParentIndex : Nat := 0

/-- A new stock database: root 1 named `Root`, owned by persona 1, the only administrator. -/
def seed : Map :=
  { roots := [{ parentClass := seedRootParentClass, parentIndex := seedRootParentIndex, index := 1,
                eventCounter := 0, flags := flagsFull, name := "Root", owner := 1 }],
    physicals := [], nextPhysicalIndex := 1, administrators := [1], rootLog := [], physicalLog := [] }

def Map.root? (map : Map) (index : Int) : Option Root := map.roots.find? fun root => (root.index : Int) == index

def Map.physical? (map : Map) (index : Int) : Option Physical :=
  map.physicals.find? fun object => (object.index : Int) == index

/-- The physical objects whose parent is this object, in rising index order. -/
def Map.physicalChildren (map : Map) (parentClass parentIndex : Nat) : List Physical :=
  map.physicals.filter fun object => object.parentClass == parentClass && object.parentIndex == parentIndex

/-! ## The object text -/

def tripleJson (triple : Triple) : Json := .array [.number triple.x, .number triple.y, .number triple.z]

def quadrupleJson (quadruple : Quadruple) : Json :=
  .array [.number quadruple.x, .number quadruple.y, .number quadruple.z, .number quadruple.w]

def objectHead (parentClass parentIndex selfClass selfIndex eventCounter flags : Nat) : String × Json :=
  ("ObjectHead", .object
    [("Parent", .object [("wClass", .ofNat parentClass), ("twObjectIx", .ofNat parentIndex)]),
     ("Self", .object [("wClass", .ofNat selfClass), ("twObjectIx", .ofNat selfIndex)]),
     ("twEventIz", .ofNat eventCounter), ("wFlags", .ofNat flags)])

def typeMembers (type subtype fiction movable : Nat) : List (String × Json) :=
  [("bType", .ofNat type), ("bSubtype", .ofNat subtype), ("bFiction", .ofNat fiction), ("bMovable", .ofNat movable)]

def transformMembers (position : Triple) (rotation : Quadruple) (scale : Triple) : List (String × Json) :=
  [("dp3Position", tripleJson position), ("dq4Rotation", quadrupleJson rotation), ("dd3Scale", tripleJson scale)]

/-- The resource name as sent. `~<prefix>:<ten characters>` is sent as the sector address; the stored name
stays. The length is counted in characters, as the vendor's SQL Server text and documented form have it. -/
def resourceNameSent (name : String) : String :=
  let characters := name.toList
  let prefixLength := (characters.takeWhile (· != ':')).length
  if characters.head? == some '~' && prefixLength < characters.length && characters.length == prefixLength + 11 then
    let sector := characters.drop (prefixLength + 1)
    "https://" ++ String.ofList ((characters.take prefixLength).drop 1) ++ "-cdn.rp1.com/sector/" ++
      String.ofList (sector.take 1) ++ "/" ++ String.ofList ((sector.drop 1).take 3) ++ "/" ++
      String.ofList ((sector.drop 4).take 3) ++ "/" ++ String.ofList sector ++ ".json"
  else name

/-- An attachment point sends its reference alone; anything else sends a `Resource`. -/
def resourceMembers (subtype : Nat) (resource : Int) (name reference : String) : List (String × Json) :=
  if subtype == subtypeAttachment then [("sAttachment", .string reference)]
  else [("Resource", .object [("qwResource", .ofInt resource), ("sName", .string (resourceNameSent name)),
                              ("sReference", .string reference)])]

/-- A physical object's fields with no head and no child count: what an open event carries. -/
def physicalMembers (object : Physical) : List (String × Json) :=
  typeMembers object.type object.subtype object.fiction object.movable ++ [("wsName", .string object.name)] ++
  transformMembers object.position object.rotation object.scale ++ [("dd3Bound", tripleJson object.bound)] ++
  resourceMembers object.subtype object.resource object.resourceName object.resourceReference

/-- The `Object` text of a physical object. `flags` says whether it was asked for (32) or is a child (16). -/
def physicalText (map : Map) (object : Physical) (flags : Nat) : String :=
  (Json.object ([objectHead object.parentClass object.parentIndex classPhysical object.index object.eventCounter flags] ++
    physicalMembers object ++
    [("nChildren", .ofNat (map.physicalChildren classPhysical object.index).length)])).render

/-- The `Object` text of a root: a head and a name. -/
def rootText (root : Root) (flags : Nat) : String :=
  (Json.object [objectHead root.parentClass root.parentIndex classRoot root.index root.eventCounter flags,
                ("wsName", .string root.name)]).render

/-! ## The acknowledgement -/

/-- A row of a result set. -/
inductive Row where
  | object (text : String)
  | error (code : Int) (message : String)
  | opened (index : Nat)

def Row.json : Row → Json
  | .object text => .object [("Object", .string text)]
  | .error code message => .object [("dwError", .ofInt code), ("sError", .string message)]
  | .opened index => .object [("twRMPObjectIx", .ofNat index)]

def acknowledgementText (result : Int) (sets : List (List Row)) : String :=
  (Json.object [("nResult", .ofInt result),
                ("aResultSet", .array (sets.map fun rows => .array (rows.map Row.json)))]).render

/-! ## The event -/

/-- A row of the event queue. `counter` is the `twEventIz` the event carries. -/
structure Event where
  type : String
  selfClass : Nat
  selfIndex : Nat
  childClass : Nat
  childIndex : Nat
  flags : Nat
  counter : Nat
  object : List (String × Json)
  child : List (String × Json)

/-- What a client receives as `refresh`. -/
def Event.text (event : Event) : String :=
  (Json.object
    [("sType", .string event.type),
     ("pControl", .object
       [("Self", .object [("wClass", .ofNat event.selfClass), ("twObjectIx", .ofNat event.selfIndex)]),
        ("Child", .object [("wClass", .ofNat event.childClass), ("twObjectIx", .ofNat event.childIndex)]),
        ("wFlags", .ofNat event.flags), ("twEventIz", .ofNat event.counter)]),
     ("pObject", .object event.object), ("pChild", .object event.child), ("pChange", .object [])]).render

end SpatialFabric.Map
