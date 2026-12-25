/-
 * StockSql.lean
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
import MapNumbers
import MapTrigonometry
import MapObjects
import Std.Data.HashMap

/-!
# As much of MySQL as the stock procedures use

The stock map database is a set of MySQL stored procedures and functions. `StockRoot`, `StockCelestial`,
`StockTerrestrial`, `StockMatrix`, `StockPhysical` and `StockFunctions` hold them, each as a value of the syntax
below, statement by statement. This file gives that syntax its meaning: tables of typed rows, NULL and
three-valued logic, declared variables, the statements the procedures are written in, transactions, temporary
tables, auto-increment, `ROW_COUNT`, and the functions that appear.

Nothing here is a second copy of `MapProcedures`: the two share `MapNumbers` (a double held exactly) and
`MapTrigonometry` (the host's sine, cosine and arcsine at the arguments of a table), and nothing else.

Three things can end a run early, and they are kept apart. `Failure.sql` is an error MySQL raises: the stock
service answers it with -1. `Failure.undetermined` is a sine, cosine or arcsine at an argument off the table.
`Failure.unsupported` is a construct or a value this file does not give a meaning to; it is never approximated,
and a comparison that meets one fails.

Where the SQL text does not settle what MySQL does, the behaviour is a field of `Assumptions`, with the value
MySQL 8.0 is believed to have. Each is to be confirmed against a real server.
-/
namespace SpatialFabric.Stock

open SpatialFabric.Map (Double Trigonometry host_trigonometry digitsValue tenToThe twoToThe shortest_decimal magnitudeOf)

/-! ## What the SQL text leaves open -/

/-- One field for each behaviour of MySQL that the procedures' text does not settle. -/
structure Assumptions where
  /-- `sql_mode` holds `STRICT_TRANS_TABLES`, the MySQL 8.0 default: a value that does not fit its parameter,
  variable or column is an error. When false it is clipped or cut short. -/
  strict : Bool := true
  /-- The service connects with `CLIENT_FOUND_ROWS`, the driver's default: after an `UPDATE`, `ROW_COUNT` is the
  rows matched. When false it is the rows changed. -/
  update_counts_matched_rows : Bool := true
  /-- After `SELECT ... INTO` variables, `ROW_COUNT` is 1 when a row was found and 0 when none was. When false it
  is -1, as after a `SELECT` that returns rows. -/
  select_into_counts_rows : Bool := true
  /-- `SET` leaves `ROW_COUNT` 0. When false it leaves it as it was. -/
  set_clears_row_count : Bool := true
  /-- A division by zero gives NULL. Under `strict` this holds only outside an `INSERT`, an `UPDATE` and a
  `DELETE`: inside one, and inside a function one calls, it is the error 1365 (`ERROR_FOR_DIVISION_BY_ZERO`,
  part of the default mode). When false it is that error everywhere. -/
  division_by_zero_is_null : Bool := true
  /-- A `DOUBLE` or `FLOAT` put in an integer goes to the nearest, a half to the even one (the C library's
  `rint`). When false a half goes away from zero. -/
  real_to_integer_half_even : Bool := true
  /-- `ROUND` of a `DOUBLE` or `FLOAT` sends a half to the even whole number. When false, away from zero. -/
  round_of_real_half_even : Bool := true
  /-- The collation of every string, as the function that folds one character: two strings are equal when their
  folded characters are, and are ordered by them. `utf8mb4_unicode_ci` also folds accents and orders by its own
  weights; neither is modelled, here or in `MapProcedures`. -/
  fold : Char → Char := Char.toLower
  /-- The collation pads with spaces: `=` and `<>` take no notice of spaces at the end. `LIKE` always does. -/
  pad_space : Bool := true
  /-- The collation the database was made with, which a routine's parameters and variables take. Every stock
  table names `utf8mb4_unicode_ci` for itself, and a comparison of a column with a routine's variable as strings
  is the error 1267 (illegal mix of collations) when the two collations differ and neither side names its own.
  The stock installer names none for the database, so a server left at the MySQL 8.0 default makes it
  `utf8mb4_0900_ai_ci`. That is a fault of the deployment and not of the procedures: the database of this test is
  made with the tables' collation. -/
  database_collation : String := "utf8mb4_unicode_ci"
  /-- `ORDER BY` puts NULL before every value when ascending. -/
  null_orders_first : Bool := true
  /-- A `SELECT` with no `ORDER BY` reads a table by its primary key, and a table with none in the order its
  rows were put in; a join reads its tables in the order written; and a sort keeps that order among equals. -/
  scan_in_key_order : Bool := true
  /-- A value taken by `AUTO_INCREMENT` is not given back by `ROLLBACK`. -/
  auto_increment_outlives_rollback : Bool := true
  /-- `ROLLBACK` also undoes the rows put in a temporary table since `START TRANSACTION`. -/
  temporary_rows_roll_back : Bool := true
  /-- `cte_max_recursion_depth`: a recursive query that goes further is an error. -/
  recursion_limit : Nat := 1000
  /-- Spaces beyond a `VARCHAR`'s length are dropped with a note, not refused. -/
  excess_spaces_dropped : Bool := true
  /-- Inside a routine an unqualified name is the routine's variable when it has one of that name, and a column
  only otherwise. -/
  variable_before_column : Bool := true
  /-- After `CALL`, `ROW_COUNT` is what the procedure's last statement left. When false it is 0. -/
  call_keeps_row_count : Bool := true
  /-- A string put in a number may have spaces before and after it and a sign in front, and may be written with
  an exponent. Anything else is an error under `strict`. -/
  numeric_string_spaces : Bool := true
  /-- A number written in a string that is beyond what a double holds reads as the largest double, with a
  warning. Under `strict` this holds only outside an `INSERT`, an `UPDATE` and a `DELETE`: inside one it is the
  error 1292 (truncated incorrect DOUBLE value). -/
  string_beyond_double_is_largest : Bool := true
  /-- MySQL writes the least normal double, two to the -1022, with 16 digits, `2.225073858507201e-308`, which
  reads back as another double. When false it writes the 17 that read back. -/
  least_normal_double_cut_short : Bool := true
  /-- `RADIANS` is one multiplication by the double nearest pi over 180; `SIN`, `COS` and `ASIN` give the double
  nearest the true value. The table holds them at the arguments the scripts use. -/
  trigonometry : Trigonometry := host_trigonometry

/-! ## Syntax -/

inductive SqlType where
  | bigint
  | int
  | smallint
  | tinyint_unsigned
  | double
  | float
  | varchar (limit : Nat)
  | text
  | binary (length : Nat)
  | decimal (precision scale : Nat)
  | datetime
  deriving BEq, Inhabited

inductive CastTarget where
  | signed
  | char
  | decimal (precision scale : Nat)

inductive TrimSide where
  | leading
  | trailing
  | both

inductive Operator where
  | or_ | and_ | eq | ne | lt | le | gt | ge | add | sub | mul | div | mod | int_div | bit_and | bit_or
  deriving BEq

structure Source where
  table : String
  alias : Option String

mutual
  inductive Expr where
    | null
    | int (value : Int)
    /-- An exact literal with a point, as written: `4.0`. -/
    | dec (literal : String)
    /-- An approximate literal, as written: `1e3`. -/
    | real (literal : String)
    | text (value : String)
    /-- A name with no qualifier: a variable or a column. -/
    | v (name : String)
    | col (source name : String)
    | not_ (operand : Expr)
    | neg (operand : Expr)
    | binary (operator : Operator) (left right : Expr)
    | is_null (operand : Expr)
    | is_not_null (operand : Expr)
    | between (operand low high : Expr)
    | in_list (operand : Expr) (items : List Expr)
    | like (operand pattern : Expr)
    /-- A function, MySQL's own or a stored one. -/
    | fn (name : String) (arguments : List Expr)
    | aggregate (name : String) (operand : Expr)
    | count_all
    | cast_ (operand : Expr) (target : CastTarget)
    | trim (side : TrimSide) (removed : Option Expr) (operand : Expr)
    | case_ (branches : List (Expr × Expr)) (otherwise : Option Expr)
    | exists_ (query : Query)
    | scalar (query : Query)
    /-- `operand COLLATE collation`: the operand, with its collation named. -/
    | collate (operand : Expr) (collation : String)
  inductive Select where
    | mk (items : List (Expr × Option String)) (source : Option Source) (joins : List (Source × Expr))
        (condition : Option Expr) (order : List (Expr × Bool)) (limit : Option Nat)
  inductive Query where
    | plain (body : Select)
    /-- `WITH RECURSIVE name AS (anchor UNION ALL step) body`. -/
    | recursive (name : String) (anchor step body : Select)
end

structure ColumnDefinition where
  name : String
  type : SqlType
  not_null : Bool := false
  auto_increment : Bool := false
  primary_key : Bool := false
  /-- The column's `DEFAULT`, as its text. -/
  default : Option String := none

inductive InsertSource where
  | rows (rows : List (List Expr))
  | query (query : Query)

inductive Statement where
  | declare (names : List String) (type : SqlType) (default : Option Expr)
  | set (name : String) (value : Expr)
  | if_ (branches : List (Expr × List Statement)) (otherwise : List Statement)
  | while_ (condition : Expr) (body : List Statement)
  | call (procedure : String) (arguments : List Expr)
  | select (query : Query)
  | select_into (query : Query) (targets : List String)
  | insert (table : String) (columns : List String) (source : InsertSource)
  | update (target : Source) (joins : List (Source × Expr)) (assignments : List (String × Expr))
      (condition : Option Expr)
  | delete (target : Option String) (source : Source) (joins : List (Source × Expr)) (condition : Option Expr)
  | create_temporary (table : String) (columns : List ColumnDefinition)
  | drop_temporary (table : String)
  | start_transaction
  | commit
  | rollback
  | return_ (value : Expr)

inductive Mode where
  | input
  | output
  | both
  deriving BEq

structure Parameter where
  mode : Mode
  name : String
  type : SqlType

inductive RoutineKind where
  | procedure
  | function
  deriving BEq

structure Routine where
  name : String
  kind : RoutineKind
  parameters : List Parameter
  returns : Option SqlType
  body : List Statement

/-! ### The words the transcription is written in -/

export Expr (null int dec real text v col not_ neg is_null is_not_null between in_list like fn aggregate count_all
  cast_ trim case_ exists_ scalar collate)
export Query (plain recursive)

def or_ (left right : Expr) : Expr := .binary .or_ left right
def and_ (left right : Expr) : Expr := .binary .and_ left right
def eq (left right : Expr) : Expr := .binary .eq left right
def ne (left right : Expr) : Expr := .binary .ne left right
def lt (left right : Expr) : Expr := .binary .lt left right
def le (left right : Expr) : Expr := .binary .le left right
def gt (left right : Expr) : Expr := .binary .gt left right
def ge (left right : Expr) : Expr := .binary .ge left right
def add (left right : Expr) : Expr := .binary .add left right
def sub (left right : Expr) : Expr := .binary .sub left right
def mul (left right : Expr) : Expr := .binary .mul left right
def div (left right : Expr) : Expr := .binary .div left right
def mod (left right : Expr) : Expr := .binary .mod left right
def int_div (left right : Expr) : Expr := .binary .int_div left right
def bit_and (left right : Expr) : Expr := .binary .bit_and left right
def bit_or (left right : Expr) : Expr := .binary .bit_or left right

def table (name : String) (alias : Option String) : Source := { table := name, alias }

def select (items : List (Expr × Option String)) (source : Option Source := none)
    (joins : List (Source × Expr) := []) (condition : Option Expr := none) (order : List (Expr × Bool) := [])
    (limit : Option Nat := none) : Select :=
  .mk items source joins condition order limit

def column (name : String) (type : SqlType) (not_null : Bool := false) (auto_increment : Bool := false)
    (primary_key : Bool := false) (default : Option String := none) : ColumnDefinition :=
  { name, type, not_null, auto_increment, primary_key, default }

def input (name : String) (type : SqlType) : Parameter := { mode := .input, name, type }
def output (name : String) (type : SqlType) : Parameter := { mode := .output, name, type }
def both (name : String) (type : SqlType) : Parameter := { mode := .both, name, type }

/-! ## Values -/

inductive Val where
  | null
  | int (value : Int)
  /-- An exact number with `scale` digits after the point. -/
  | dec (value : Rat) (scale : Nat)
  /-- A `DOUBLE`, or a `FLOAT` as the double it widens to. -/
  | real (value : Double)
  | str (value : String)
  | bin (bytes : List Nat)
  deriving BEq, Inhabited

inductive Failure where
  /-- An error MySQL raises, by its number. -/
  | sql (code : Nat) (message : String)
  /-- A sine, a cosine or an arcsine at an argument the table does not hold. -/
  | undetermined (what : String)
  /-- Something this file gives no meaning to. -/
  | unsupported (what : String)
  deriving Inhabited

def Failure.text : Failure → String
  | .sql code message => s!"SQL error {code}: {message}"
  | .undetermined what => s!"not determined: {what}"
  | .unsupported what => s!"not supported: {what}"

/-- Whether two names are one. MySQL takes no notice of the case of a routine's, a variable's or a column's
name; the stock text spells each name one way throughout (the reader of the SQL checks it), so the same spelling
is the same name. -/
def same_name (left right : String) : Bool := left == right

def round_half_away (exact : Rat) : Int :=
  let magnitude : Nat := (2 * exact.num.natAbs + exact.den) / (2 * exact.den)
  if exact.num < 0 then -(magnitude : Int) else magnitude

def round_half_even (exact : Rat) : Int :=
  let magnitude := exact.num.natAbs
  let whole := magnitude / exact.den
  let twice := 2 * (magnitude % exact.den)
  let nearest : Nat := if twice > exact.den || (twice == exact.den && whole % 2 == 1) then whole + 1 else whole
  if exact.num < 0 then -(nearest : Int) else nearest

def to_scale (exact : Rat) (scale : Nat) : Rat := mkRat (round_half_away (exact * tenToThe scale)) (10 ^ scale)

/-- An exact number with a fixed count of digits after the point, as `CAST (... AS CHAR)` writes it. -/
def decimal_text (exact : Rat) (scale : Nat) : String :=
  let scaled := round_half_away (exact * tenToThe scale)
  let digits := (toString scaled.natAbs).toList
  let padded := List.replicate (scale + 1 - digits.length) '0' ++ digits
  let whole := padded.take (padded.length - scale)
  let fraction := padded.drop (padded.length - scale)
  (if scaled < 0 then "-" else "") ++ String.ofList whole ++ (if scale == 0 then "" else "." ++ String.ofList fraction)

/-- A double as MySQL writes it: the fewest digits that read back as it, in plain form from 1e-15 up to 1e15 and
with an exponent outside that. -/
def double_text (assumptions : Assumptions) (number : Double) : String :=
  if number.value.num == 0 then "0"
  else if assumptions.least_normal_double_cut_short && magnitudeOf number.value == twoToThe (-1022) then
    (if number.value < 0 then "-" else "") ++ "2.225073858507201e-308"
  else
    let (value, point) := shortest_decimal (magnitudeOf number.value)
    let digits := (toString value).toList
    let count : Int := digits.length
    let sign := if number.value < 0 then "-" else ""
    let zeros (many : Int) : String := String.ofList (List.replicate many.toNat '0')
    if -14 ≤ point ∧ (point ≤ 15 ∨ count > point) then
      if point ≤ 0 then sign ++ "0." ++ zeros (-point) ++ String.ofList digits
      else if point < count then
        sign ++ String.ofList (digits.take point.toNat) ++ "." ++ String.ofList (digits.drop point.toNat)
      else sign ++ String.ofList digits ++ zeros (point - count)
    else
      let rest := digits.drop 1
      sign ++ String.ofList (digits.take 1) ++ (if rest.isEmpty then "" else "." ++ String.ofList rest) ++ "e" ++
        toString (point - 1)

def is_space (character : Char) : Bool :=
  character == ' ' || character == '\t' || character == '\n' || character == '\r'

/-- A number written in a string: spaces, a sign, digits with or without a point, an exponent, spaces. `none`
when the string is anything else. The second part is whether it was written with an exponent. -/
def parse_number (assumptions : Assumptions) (text : String) : Option (Rat × Bool) :=
  let all := text.toList
  let characters :=
    if assumptions.numeric_string_spaces then ((all.dropWhile is_space).reverse.dropWhile is_space).reverse else all
  let (negative, unsigned) : Bool × List Char :=
    match characters with
    | '-' :: rest => (true, rest)
    | '+' :: rest => (false, rest)
    | rest => (false, rest)
  let whole := unsigned.takeWhile Char.isDigit
  let after_whole := unsigned.dropWhile Char.isDigit
  let (fraction, after) : List Char × List Char :=
    match after_whole with
    | '.' :: rest => (rest.takeWhile Char.isDigit, rest.dropWhile Char.isDigit)
    | rest => ([], rest)
  let exponent : Option Int :=
    match after with
    | [] => some 0
    | mark :: rest =>
      if mark == 'e' || mark == 'E' then
        match rest with
        | '-' :: digits => (digitsValue digits).map fun value => -(value : Int)
        | '+' :: digits => (digitsValue digits).map fun value => (value : Int)
        | digits => (digitsValue digits).map fun value => (value : Int)
      else none
  match digitsValue (whole ++ fraction), exponent with
  | some coefficient, some written =>
    let power : Int := written - fraction.length
    let order : Int := (toString coefficient).length + power
    let magnitude : Rat :=
      if coefficient == 0 || order < -400 then 0
      else if order > 400 then tenToThe 400
      else (coefficient : Rat) * tenToThe power
    some (if negative then -magnitude else magnitude, !after.isEmpty)
  | _, _ => none

def out_of_range (name : String) : Failure := .sql 1264 s!"Out of range value for {name}"

def integer_range : SqlType → Int × Int
  | .tinyint_unsigned => (0, 255)
  | .smallint => (-32768, 32767)
  | .int => (-2147483648, 2147483647)
  | _ => (-9223372036854775808, 9223372036854775807)

def is_integer_type : SqlType → Bool
  | .bigint | .int | .smallint | .tinyint_unsigned => true
  | _ => false

def within (assumptions : Assumptions) (type : SqlType) (value : Int) : Except Failure Val :=
  let (low, high) := integer_range type
  if low ≤ value ∧ value ≤ high then .ok (.int value)
  else if assumptions.strict then .error (out_of_range "an integer")
  else .ok (.int (if value < low then low else high))

def to_double (exact : Rat) : Except Failure Double :=
  match Double.round exact with
  | some number => .ok number
  | none => .error (.sql 1690 "DOUBLE value is out of range")

/-- The largest double: two to the 1024 less two to the 971. -/
def largest_double : Rat := ((2 ^ 1024 - 2 ^ 971 : Nat) : Rat)

def utf8_bytes (text : String) : List Nat := text.toUTF8.toList.map (·.toNat)

/-- A value as text: how `CONCAT` and `CAST (... AS CHAR)` read it. -/
def Val.text (assumptions : Assumptions) : Val → Except Failure (Option String)
  | .null => .ok none
  | .int value => .ok (some (toString value))
  | .dec value scale => .ok (some (decimal_text value scale))
  | .real value => .ok (some (double_text assumptions value))
  | .str value => .ok (some value)
  | .bin _ => .error (.unsupported "a binary string read as text")

/-- A value as the exact number it stands for, and whether it is approximate. `none` for NULL. -/
def Val.number (assumptions : Assumptions) : Val → Except Failure (Option (Rat × Bool))
  | .null => .ok none
  | .int value => .ok (some ((value : Rat), false))
  | .dec value _ => .ok (some (value, false))
  | .real value => .ok (some (value.value, true))
  | .str value =>
    match parse_number assumptions value with
    | some (number, _) =>
      match Double.round number with
      | some rounded => .ok (some (rounded.value, true))
      | none =>
        if assumptions.string_beyond_double_is_largest then
          .ok (some (if number < 0 then -largest_double else largest_double, true))
        else .error (.sql 1292 s!"Truncated incorrect DOUBLE value: '{value}'")
    | none => .error (.unsupported s!"the string '{value}' read as a number")
  | .bin _ => .error (.unsupported "a binary string read as a number")

/-- A value put in a parameter, a variable or a column of a type. -/
def store (assumptions : Assumptions) (type : SqlType) (value : Val) : Except Failure Val :=
  match value with
  | .null => .ok .null
  | _ =>
    match type with
    | .bigint | .int | .smallint | .tinyint_unsigned =>
      match value with
      | .int whole => within assumptions type whole
      | .dec exact _ => within assumptions type (round_half_away exact)
      | .real number =>
        within assumptions type
          (if assumptions.real_to_integer_half_even then round_half_even number.value else round_half_away number.value)
      | .str written =>
        match parse_number assumptions written with
        | some (number, _) => within assumptions type (round_half_away number)
        | none =>
          if assumptions.strict then .error (.sql 1366 s!"Incorrect integer value: '{written}'")
          else .ok (.int 0)
      | _ => .error (.unsupported "a binary string put in an integer")
    | .double | .float =>
      let exact : Except Failure Rat :=
        match value with
        | .int whole => .ok whole
        | .dec number _ => .ok number
        | .real number => .ok number.value
        | .str written =>
          match parse_number assumptions written with
          | some (number, _) => .ok number
          | none => if assumptions.strict then .error (.sql 1265 s!"Data truncated: '{written}'") else .ok 0
        | _ => .error (.unsupported "a binary string put in a real")
      exact.bind fun number =>
        match Double.round number with
        | none => .error (out_of_range "a double")
        | some double =>
          if type == .double then .ok (.real double)
          else
            match double.to_single with
            | some single => .ok (.real single)
            | none => .error (out_of_range "a float")
    | .varchar _ | .text =>
      match value.text assumptions with
      | .error failure => .error failure
      | .ok none => .ok .null
      | .ok (some written) =>
        match type with
        | .varchar limit =>
          if written.length ≤ limit then .ok (.str written)
          else
            let characters := written.toList
            if assumptions.excess_spaces_dropped && (characters.drop limit).all (· == ' ') then
              .ok (.str (String.ofList (characters.take limit)))
            else if assumptions.strict then .error (.sql 1406 "Data too long")
            else .ok (.str (String.ofList (characters.take limit)))
        | _ =>
          if (utf8_bytes written).length ≤ 65535 then .ok (.str written)
          else if assumptions.strict then .error (.sql 1406 "Data too long")
          else .error (.unsupported "a text cut short at 65535 bytes")
    | .decimal precision scale =>
      let exact : Except Failure Rat :=
        match value with
        | .int whole => .ok whole
        | .dec number _ => .ok number
        | .str written =>
          match parse_number assumptions written with
          | some (number, _) => .ok number
          | none => .error (.sql 1366 s!"Incorrect decimal value: '{written}'")
        | _ => .error (.unsupported "a real put in a decimal")
      exact.bind fun number =>
        let rounded := to_scale number scale
        if magnitudeOf rounded < tenToThe ((precision : Int) - scale) then .ok (.dec rounded scale)
        else .error (out_of_range "a decimal")
    | .binary length =>
      let bytes : Except Failure (List Nat) :=
        match value with
        | .bin held => .ok held
        | .str written => .ok (utf8_bytes written)
        | _ => .error (.unsupported "a number put in a binary string")
      bytes.bind fun held =>
        if held.length ≤ length then .ok (.bin (held ++ List.replicate (length - held.length) 0))
        else .error (.sql 1406 "Data too long")
    | .datetime => .ok value

/-! ## The database -/

structure Table where
  columns : List ColumnDefinition
  rows : List (List Val) := []
  /-- The next value `AUTO_INCREMENT` gives. -/
  next : Nat := 1
  temporary : Bool := false

structure ResultSet where
  names : List String
  rows : List (List Val)

/-- One connection's view: the tables, the temporary ones before the others, and what a session keeps. -/
structure Database where
  tables : List (String × Table)
  /-- The rows and the next `AUTO_INCREMENT` value of every table as `START TRANSACTION` found them. -/
  saved : Option (List (String × List (List Val) × Nat)) := none
  row_count : Int := 0
  last_insert_id : Int := 0
  sets : List ResultSet := []

def Database.table? (database : Database) (name : String) : Option Table :=
  (database.tables.find? (·.1 == name)).map (·.2)

def Database.with_table (database : Database) (name : String) (table : Table) : Database :=
  let rec replaced : List (String × Table) → List (String × Table)
    | [] => []
    | (held, old) :: rest => if held == name then (held, table) :: rest else (held, old) :: replaced rest
  { database with tables := replaced database.tables }

/-- A run keeps the database it had reached when it fails: what was committed before an error stays. -/
abbrev Run := ExceptT Failure (StateM Database)

instance {α : Type} : Inhabited (Run α) := ⟨throw (Failure.unsupported "nothing")⟩

def fail {α : Type} (failure : Failure) : Run α := throw failure

def lift {α : Type} (result : Except Failure α) : Run α :=
  match result with
  | .ok value => pure value
  | .error failure => throw failure

/-- A row a query is looking at: the table's name or its alias, its columns, and where the row stands. -/
structure Binding where
  alias : String
  names : List String
  values : List Val
  index : Nat

abbrev Frame := List (String × SqlType × Val)

structure Environment where
  frame : Frame := []
  scope : List Binding := []
  /-- The rows of the recursive queries in scope, by name. -/
  relations : List (String × List String × List (List Val)) := []
  /-- The rows an aggregate runs over. -/
  group : Option (List (List Binding)) := none

/-- The routines by name. A later routine of a name stands in place of an earlier one. -/
structure World where
  assumptions : Assumptions := {}
  routines : Std.HashMap String Routine

def World.of (assumptions : Assumptions) (routines : List Routine) : World :=
  { assumptions,
    routines := routines.foldl (init := {}) fun held routine => held.insert routine.name routine }

def World.routine? (world : World) (name : String) : Option Routine := world.routines.get? name

def value_at : List String → List Val → String → Option Val
  | name :: names, value :: values, wanted => if same_name name wanted then some value else value_at names values wanted
  | _, _, _ => none

def Frame.value? (frame : Frame) (name : String) : Option Val :=
  (frame.find? fun entry => same_name entry.1 name).map (·.2.2)

/-! ## Comparison -/

def folded (assumptions : Assumptions) (padded : Bool) (text : String) : List Nat :=
  let characters := text.toList
  let kept := if padded then (characters.reverse.dropWhile (· == ' ')).reverse else characters
  kept.map fun character => (assumptions.fold character).toNat

def compare_lists : List Nat → List Nat → Ordering
  | [], [] => .eq
  | [], _ => .lt
  | _, [] => .gt
  | left :: lefts, right :: rights =>
    if left < right then .lt else if right < left then .gt else compare_lists lefts rights

def compare_rationals (left right : Rat) : Ordering :=
  if left < right then .lt else if right < left then .gt else .eq

/-- How two values stand to one another, `none` when either is NULL. -/
def compare_values (assumptions : Assumptions) (left right : Val) : Except Failure (Option Ordering) :=
  match left, right with
  | .null, _ => .ok none
  | _, .null => .ok none
  | .str first, .str second =>
    .ok (some (compare_lists (folded assumptions assumptions.pad_space first)
      (folded assumptions assumptions.pad_space second)))
  | .bin first, .bin second => .ok (some (compare_lists first second))
  | _, _ => do
    let first ← left.number assumptions
    let second ← right.number assumptions
    match first, second with
    | some (one, _), some (other, _) => pure (some (compare_rationals one other))
    | _, _ => pure none

def truth (assumptions : Assumptions) (value : Val) : Except Failure (Option Bool) :=
  (value.number assumptions).map fun number => number.map fun (exact, _) => exact != 0

def of_truth : Option Bool → Val
  | some true => .int 1
  | some false => .int 0
  | none => .null

/-- `LIKE`: `%` is any run of characters, `_` any one, and a backslash takes the next character as itself. -/
def like_holds (assumptions : Assumptions) : List Char → List Char → Bool
  | [], held => held.isEmpty
  | '%' :: rest, held => (List.range (held.length + 1)).any fun skipped => like_holds assumptions rest (held.drop skipped)
  | '_' :: rest, held =>
    match held with
    | [] => false
    | _ :: tail => like_holds assumptions rest tail
  | '\\' :: escaped :: rest, held =>
    match held with
    | [] => false
    | head :: tail => assumptions.fold escaped == assumptions.fold head && like_holds assumptions rest tail
  | character :: rest, held =>
    match held with
    | [] => false
    | head :: tail => assumptions.fold character == assumptions.fold head && like_holds assumptions rest tail

/-! ## Arithmetic -/

def scale_of : Val → Nat
  | .dec _ scale => scale
  | _ => 0

def is_exact : Val → Bool
  | .int _ | .dec _ _ => true
  | _ => false

def arithmetic (assumptions : Assumptions) (operator : Operator) (left right : Val) : Except Failure Val := do
  match ← left.number assumptions, ← right.number assumptions with
  | some (first, _), some (second, _) =>
    if is_exact left && is_exact right then
      let whole : Bool := match left, right with
        | .int _, .int _ => true
        | _, _ => false
      let exact (value : Rat) (scale : Nat) : Except Failure Val :=
        if whole then
          if -9223372036854775808 ≤ value.num ∧ value.num ≤ 9223372036854775807 then pure (.int value.num)
          else throw (.sql 1690 "BIGINT value is out of range")
        else pure (.dec value scale)
      match operator with
      | .add => exact (first + second) (max (scale_of left) (scale_of right))
      | .sub => exact (first - second) (max (scale_of left) (scale_of right))
      | .mul => exact (first * second) (scale_of left + scale_of right)
      | .div =>
        if second == 0 then
          if assumptions.division_by_zero_is_null then pure .null else throw (.sql 1365 "Division by 0")
        else
          let scale := scale_of left + 4
          let quotient := first / second
          if to_scale quotient scale == quotient then pure (.dec quotient scale)
          else throw (.unsupported "an exact division that does not end within four more places")
      | .int_div =>
        if second == 0 then pure .null
        else
          let quotient := first / second
          let magnitude : Nat := quotient.num.natAbs / quotient.den
          pure (.int (if quotient < 0 then -(magnitude : Int) else magnitude))
      | .mod =>
        if !whole then throw (.unsupported "a remainder of numbers that are not whole")
        else if second == 0 then pure .null
        else pure (.int (Int.tmod first.num second.num))
      | _ => throw (.unsupported "an operator that is not arithmetic")
    else
      -- Anything that is not exact is a double before the operation.
      let one ← to_double first
      let other ← to_double second
      match operator with
      | .add => (to_double (one.value + other.value)).map .real
      | .sub => (to_double (one.value - other.value)).map .real
      | .mul => (to_double (one.value * other.value)).map .real
      | .div =>
        if other.value == 0 then
          if assumptions.division_by_zero_is_null then pure .null else throw (.sql 1365 "Division by 0")
        else (to_double (one.value / other.value)).map .real
      | _ => throw (.unsupported "a remainder of an approximate number")
  | _, _ => pure .null

/-- A whole number as the 64 bits MySQL's bit operators work on. -/
def as_bits (assumptions : Assumptions) (value : Val) : Except Failure (Option Nat) := do
  match value with
  | .null => pure none
  | .int whole => pure (some (whole % 18446744073709551616).toNat)
  | other =>
    match ← other.number assumptions with
    | some (exact, _) => pure (some (round_half_away exact % 18446744073709551616).toNat)
    | none => pure none

/-! ## MySQL's own functions -/

def hexadecimal (upper : Bool) (value : Nat) : String :=
  let digit (place : Nat) : Char :=
    if place < 10 then Char.ofNat ('0'.toNat + place)
    else Char.ofNat ((if upper then 'A' else 'a').toNat + place - 10)
  let rec digits : Nat → Nat → List Char → List Char
    | 0, _, written => written
    | fuel + 1, rest, written =>
      if rest < 16 then digit rest :: written else digits fuel (rest / 16) (digit (rest % 16) :: written)
  String.ofList (digits 64 value [])

def hexadecimal_value (character : Char) : Option Nat :=
  if character.isDigit then some (character.toNat - '0'.toNat)
  else if 'a' ≤ character ∧ character ≤ 'f' then some (character.toNat - 'a'.toNat + 10)
  else if 'A' ≤ character ∧ character ≤ 'F' then some (character.toNat - 'A'.toNat + 10)
  else none

def bytes_of_hexadecimal (text : String) : Option (List Nat) :=
  let characters := if text.length % 2 == 1 then '0' :: text.toList else text.toList
  let rec pairs : List Char → Option (List Nat)
    | [] => some []
    | high :: low :: rest => do
      let first ← hexadecimal_value high
      let second ← hexadecimal_value low
      let more ← pairs rest
      pure ((16 * first + second) :: more)
    | _ => none
  pairs characters

/-- `INET_ATON` of four numbers with points between. Its shorter forms are not read. -/
def address_number (text : String) : Option Int :=
  let parts := text.splitOn "."
  if parts.length != 4 then none
  else
    parts.foldl (init := some 0) fun sum part =>
      match sum, digitsValue part.toList with
      | some held, some value => if value ≤ 255 then some (held * 256 + value) else none
      | _, _ => none

/-- `JSON_QUOTE`: the string in quotes, with a quote, a backslash and each control character escaped. -/
def json_quoted (text : String) : String := SpatialFabric.Map.quote text

def position_in (needle held : List Char) : Nat :=
  let rec search : Nat → List Char → Nat → Nat
    | 0, _, _ => 0
    | fuel + 1, rest, place =>
      if needle.isPrefixOf rest then place
      else
        match rest with
        | [] => 0
        | _ :: tail => search fuel tail (place + 1)
  search (held.length + 1) held 1

def replace_all (held needle replacement : List Char) : List Char :=
  if needle.isEmpty then held
  else
    let rec walk : Nat → List Char → List Char
      | 0, rest => rest
      | fuel + 1, rest =>
        if needle.isPrefixOf rest then replacement ++ walk fuel (rest.drop needle.length)
        else
          match rest with
          | [] => []
          | head :: tail => head :: walk fuel tail
    walk (held.length + 1) held

def strip_front (removed : List Char) : Nat → List Char → List Char
  | 0, rest => rest
  | fuel + 1, rest => if removed.isPrefixOf rest then strip_front removed fuel (rest.drop removed.length) else rest

/-- `TRIM`: every copy of `removed` taken off one end or both. -/
def trimmed (side : TrimSide) (removed held : List Char) : List Char :=
  if removed.isEmpty then held
  else
    let front (text : List Char) : List Char := strip_front removed text.length text
    let back (text : List Char) : List Char := (strip_front removed.reverse text.length text.reverse).reverse
    match side with
    | .leading => front held
    | .trailing => back held
    | .both => back (front held)

def text_of (assumptions : Assumptions) (value : Val) : Run (Option String) := lift (value.text assumptions)

def number_of (assumptions : Assumptions) (value : Val) : Run (Option (Rat × Bool)) := lift (value.number assumptions)

def whole_of (assumptions : Assumptions) (value : Val) : Run (Option Int) := do
  match ← number_of assumptions value with
  | some (exact, _) => pure (some (round_half_away exact))
  | none => pure none

def real_of (assumptions : Assumptions) (value : Val) : Run (Option Double) := do
  match ← number_of assumptions value with
  | some (exact, _) => (lift (to_double exact)).map some
  | none => pure none

def host (name : String) (operation : Double → Option Double) (argument : Double) : Run Val :=
  match operation argument with
  | some result => pure (.real result)
  | none => fail (.undetermined s!"{name} of {argument.toJavaScript}")

/-- One of MySQL's own functions on values already worked out. `IF`, `IFNULL` and the session's own are not
here: they are handled where the arguments are still expressions. -/
def builtin (assumptions : Assumptions) (name : String) (arguments : List Val) : Run Val := do
  match name.toUpper, arguments with
  | "CONCAT", values => do
    let mut joined := ""
    for value in values do
      match ← text_of assumptions value with
      | some part => joined := joined ++ part
      | none => return .null
    pure (.str joined)
  | "LOWER", [value] => do
    match ← text_of assumptions value with
    | some held => pure (.str (String.ofList (held.toList.map Char.toLower)))
    | none => pure .null
  | "LENGTH", [value] => do
    match ← text_of assumptions value with
    | some held => pure (.int (utf8_bytes held).length)
    | none => pure .null
  | "LOCATE", [needle, value] => do
    match ← text_of assumptions needle, ← text_of assumptions value with
    | some wanted, some held =>
      pure (.int (position_in (wanted.toList.map assumptions.fold) (held.toList.map assumptions.fold)))
    | _, _ => pure .null
  | "LEFT", [value, count] => do
    match ← text_of assumptions value, ← whole_of assumptions count with
    | some held, some many => pure (.str (String.ofList (held.toList.take many.toNat)))
    | _, _ => pure .null
  | "SUBSTRING", [value, start] => do
    match ← text_of assumptions value, ← whole_of assumptions start with
    | some held, some place =>
      if place == 0 then pure (.str "")
      else if place < 0 then fail (.unsupported "SUBSTRING from the end")
      else pure (.str (String.ofList (held.toList.drop (place.toNat - 1))))
    | _, _ => pure .null
  | "SUBSTRING", [value, start, count] => do
    match ← text_of assumptions value, ← whole_of assumptions start, ← whole_of assumptions count with
    | some held, some place, some many =>
      if place == 0 then pure (.str "")
      else if place < 0 then fail (.unsupported "SUBSTRING from the end")
      else pure (.str (String.ofList ((held.toList.drop (place.toNat - 1)).take many.toNat)))
    | _, _, _ => pure .null
  | "REPLACE", [value, needle, replacement] => do
    match ← text_of assumptions value, ← text_of assumptions needle, ← text_of assumptions replacement with
    | some held, some wanted, some put => pure (.str (String.ofList (replace_all held.toList wanted.toList put.toList)))
    | _, _, _ => pure .null
  | "REPEAT", [value, count] => do
    match ← text_of assumptions value, ← whole_of assumptions count with
    | some held, some many => pure (.str (String.join (List.replicate many.toNat held)))
    | _, _ => pure .null
  | "LPAD", [value, length, padding] => do
    match ← text_of assumptions value, ← whole_of assumptions length, ← text_of assumptions padding with
    | some held, some wanted, some pad =>
      let characters := held.toList
      let size := wanted.toNat
      if characters.length ≥ size then pure (.str (String.ofList (characters.take size)))
      else if pad.isEmpty then pure .null
      else
        let filler := (List.replicate size pad.toList).flatten.take (size - characters.length)
        pure (.str (String.ofList (filler ++ characters)))
    | _, _, _ => pure .null
  | "INSERT", [value, start, count, put] => do
    match ← text_of assumptions value, ← whole_of assumptions start, ← whole_of assumptions count, ← text_of assumptions put with
    | some held, some place, some many, some inserted =>
      let characters := held.toList
      if place < 1 || place.toNat > characters.length then pure (.str held)
      else
        pure (.str (String.ofList (characters.take (place.toNat - 1) ++ inserted.toList ++
          characters.drop (place.toNat - 1 + (if many < 0 then characters.length else many.toNat)))))
    | _, _, _, _ => pure .null
  | "HEX", [value] => do
    match value with
    | .null => pure .null
    | .str held => pure (.str (String.join ((utf8_bytes held).map fun byte =>
        (if byte < 16 then "0" else "") ++ hexadecimal true byte)))
    | .bin bytes => pure (.str (String.join (bytes.map fun byte => (if byte < 16 then "0" else "") ++ hexadecimal true byte)))
    | other =>
      match ← lift (as_bits assumptions other) with
      | some bits => pure (.str (hexadecimal true bits))
      | none => pure .null
  | "UNHEX", [value] => do
    match ← text_of assumptions value with
    | some held =>
      match bytes_of_hexadecimal held with
      | some bytes => pure (.bin bytes)
      | none => pure .null
    | none => pure .null
  | "INET_ATON", [value] => do
    match ← text_of assumptions value with
    | some held =>
      match address_number held with
      | some number => pure (.int number)
      | none => pure .null
    | none => pure .null
  | "JSON_QUOTE", [value] => do
    match value with
    | .null => pure .null
    | .str held => pure (.str (json_quoted held))
    | _ => fail (.sql 3064 "Incorrect type for argument 1 in function json_quote")
  | "ABS", [value] => do
    match value with
    | .null => pure .null
    | .int whole =>
      if whole == -9223372036854775808 then fail (.sql 1690 "BIGINT value is out of range in 'abs'")
      else pure (.int whole.natAbs)
    | .dec exact scale => pure (.dec (magnitudeOf exact) scale)
    | other =>
      match ← real_of assumptions other with
      | some number => pure (.real { value := magnitudeOf number.value })
      | none => pure .null
  | "SQRT", [value] => do
    match ← real_of assumptions value with
    | some number =>
      match number.squareRoot with
      | some root => pure (.real root)
      | none => pure .null
    | none => pure .null
  | "POW", [base, exponent] => do
    match ← number_of assumptions base, ← number_of assumptions exponent with
    | some (first, _), some (second, _) =>
      -- A whole power of an exact number is worked exactly and rounded once. No other power is worked.
      if second.den != 1 then fail (.unsupported "POW to a power that is not whole")
      else if first == 0 && second < 0 then fail (.sql 1690 "DOUBLE value is out of range")
      else if second.num.natAbs > 2000 then fail (.unsupported "POW to a power beyond 2000")
      else
        let power := second.num.natAbs
        let raised : Rat := mkRat (first.num ^ power) (first.den ^ power)
        (lift (to_double (if second < 0 then 1 / raised else raised))).map .real
    | _, _ => pure .null
  | "RADIANS", [value] => do
    match ← real_of assumptions value with
    | some number =>
      match number.radians with
      | some angle => pure (.real angle)
      | none => fail (.sql 1690 "DOUBLE value is out of range")
    | none => pure .null
  | "SIN", [value] => do
    match ← real_of assumptions value with
    | some number => host "the sine" assumptions.trigonometry.sine number
    | none => pure .null
  | "COS", [value] => do
    match ← real_of assumptions value with
    | some number => host "the cosine" assumptions.trigonometry.cosine number
    | none => pure .null
  | "ASIN", [value] => do
    match ← real_of assumptions value with
    | some number =>
      if magnitudeOf number.value > 1 then pure .null else host "the arcsine" assumptions.trigonometry.arcsine number
    | none => pure .null
  | "ROUND", [value] => do
    match value with
    | .null => pure .null
    | .int whole => pure (.int whole)
    | .dec exact _ => pure (.dec (round_half_away exact) 0)
    | other =>
      match ← real_of assumptions other with
      | some number =>
        let whole := if assumptions.round_of_real_half_even then round_half_even number.value else round_half_away number.value
        (lift (to_double whole)).map .real
      | none => pure .null
  | "ROUND", [value, places] => do
    match value, ← whole_of assumptions places with
    | .null, _ => pure .null
    | _, none => pure .null
    | .int whole, some count => if count ≥ 0 then pure (.int whole) else fail (.unsupported "ROUND to tens")
    | .dec exact scale, some count =>
      if count < 0 then fail (.unsupported "ROUND to tens")
      else pure (.dec (to_scale exact count.toNat) (min scale count.toNat))
    | _, _ => fail (.unsupported "ROUND of a real to a count of places")
  | "GREATEST", [left, right] => do
    match ← lift (compare_values assumptions left right) with
    | none => pure .null
    | some order =>
      let greater := if order == .lt then right else left
      -- With an approximate argument the result is approximate.
      if is_exact left && is_exact right then pure greater
      else
        match ← real_of assumptions greater with
        | some number => pure (.real number)
        | none => pure .null
  | "GET_LOCK", [_, _] => pure (.int 1)
  | "RELEASE_LOCK", [_] => pure (.int 1)
  | other, _ => fail (.sql 1305 s!"FUNCTION {other} does not exist, or is not given these arguments")

/-! ## Statements -/

def put_in_order {α : Type} (before : α → α → Bool) (entry : α) : List α → List α
  | [] => [entry]
  | first :: more => if before entry first then entry :: first :: more else first :: put_in_order before entry more

/-- A sort that keeps the order of equals. -/
def insertion_sorted {α : Type} (before : α → α → Bool) (entries : List α) : List α :=
  entries.foldl (fun sorted entry => put_in_order before entry sorted) []

def primary_key (table : Table) : List Nat :=
  (table.columns.zipIdx.filter fun (definition, _) => definition.primary_key).map (·.2)

def key_of (table : Table) (row : List Val) : List Val := (primary_key table).map fun place => row.getD place .null

def key_before (assumptions : Assumptions) (left right : List Val) : Bool :=
  let rec walk : List Val → List Val → Bool
    | first :: lefts, second :: rights =>
      match compare_values assumptions first second with
      | .ok (some .lt) => true
      | .ok (some .gt) => false
      | _ => walk lefts rights
    | _, _ => false
  walk left right

/-- Whether an expression holds an aggregate of the query it stands in. A query inside it is its own. -/
partial def has_aggregate : Expr → Bool
  | .count_all => true
  | .aggregate _ _ => true
  | .not_ operand | .neg operand | .is_null operand | .is_not_null operand | .cast_ operand _ | .collate operand _ =>
    has_aggregate operand
  | .binary _ left right | .like left right => has_aggregate left || has_aggregate right
  | .between operand low high => has_aggregate operand || has_aggregate low || has_aggregate high
  | .in_list operand items => has_aggregate operand || items.any has_aggregate
  | .fn _ arguments => arguments.any has_aggregate
  | .trim _ removed operand => has_aggregate operand || (removed.map has_aggregate).getD false
  | .case_ branches otherwise =>
    branches.any (fun (condition, value) => has_aggregate condition || has_aggregate value) ||
      (otherwise.map has_aggregate).getD false
  | _ => false

def item_name : Expr × Option String → String
  | (_, some alias) => alias
  | (.v name, none) => name
  | (.col _ name, none) => name
  | _ => ""

def Database.rows_of (database : Database) (environment : Environment) (source : Source) : Except Failure (List Binding) :=
  let alias := source.alias.getD source.table
  match environment.relations.find? (·.1 == source.table) with
  | some (_, names, rows) => .ok (rows.zipIdx.map fun (values, index) => { alias, names, values, index })
  | none =>
    match database.table? source.table with
    | some held =>
      let names := held.columns.map (·.name)
      .ok (held.rows.zipIdx.map fun (values, index) => { alias, names, values, index })
    | none => .error (.sql 1146 s!"Table '{source.table}' doesn't exist")

def name_in_scope (scope : List Binding) (name : String) : Except Failure Val :=
  match scope.filterMap fun binding => value_at binding.names binding.values name with
  | [value] => .ok value
  | [] => .error (.sql 1054 s!"Unknown column '{name}'")
  | _ => .error (.sql 1052 s!"Column '{name}' is ambiguous")

def column_in_scope (scope : List Binding) (source name : String) : Except Failure Val :=
  match scope.find? fun binding => same_name binding.alias source with
  | some binding =>
    match value_at binding.names binding.values name with
    | some value => .ok value
    | none => .error (.sql 1054 s!"Unknown column '{source}.{name}'")
  | none => .error (.sql 1054 s!"Unknown table '{source}'")

def set_variable (assumptions : Assumptions) (frame : Frame) (name : String) (value : Val) : Except Failure Frame :=
  let rec walk : Frame → Except Failure Frame
    | [] => .error (.sql 1327 s!"Undeclared variable: {name}")
    | (held, type, old) :: rest =>
      if same_name held name then (store assumptions type value).map fun stored => (held, type, stored) :: rest
      else (walk rest).map fun changed => (held, type, old) :: changed
  walk frame

/-- A new row put in its table: by its key where the table has one, at the end otherwise. -/
def placed (assumptions : Assumptions) (table : Table) (row : List Val) : Except Failure (List (List Val)) :=
  if (primary_key table).isEmpty then .ok (table.rows ++ [row])
  else if !assumptions.scan_in_key_order then
    if table.rows.any fun held => key_of table held == key_of table row then .error (.sql 1062 "Duplicate entry for key 'PRIMARY'")
    else .ok (table.rows ++ [row])
  else
    let key := key_of table row
    if table.rows.any fun held => key_of table held == key then .error (.sql 1062 "Duplicate entry for key 'PRIMARY'")
    else
      let before := table.rows.takeWhile fun held => key_before assumptions (key_of table held) key
      .ok (before ++ [row] ++ table.rows.drop before.length)

/-- Where a string's collation comes from: nowhere (a literal takes the other side's), a routine's variable (the
database's), a column (the table's), or a `COLLATE` that names it. -/
inductive Origin where
  | literal
  | variable
  | column
  | named
  deriving BEq, Inhabited

partial def origin_of (environment : Environment) : Expr → Origin
  | .col _ _ => .column
  | .v name => if (environment.frame.value? name).isSome then .variable else .column
  | .collate _ _ => .named
  | .fn _ arguments =>
    let origins := arguments.map (origin_of environment)
    if origins.contains .named then .named
    else if origins.contains .column then .column
    else if origins.contains .variable then .variable
    else .literal
  | .trim _ _ operand => origin_of environment operand
  | _ => .literal

/-- The collation every stock table names for its columns. -/
def table_collation : String := "utf8mb4_unicode_ci"

/-- Two strings whose collations differ and neither of which names its own: a column against a variable. -/
def mixed (world : World) (environment : Environment) (left right : Expr) (first second : Val) : Bool :=
  let strings : Bool :=
    match first, second with
    | .str _, .str _ => true
    | _, _ => false
  let one := origin_of environment left
  let other := origin_of environment right
  world.assumptions.database_collation != table_collation && strings &&
    ((one == .column && other == .variable) || (one == .variable && other == .column))

/-- Inside a statement that changes data, strict mode turns two warnings into errors. -/
def World.changing (world : World) : World :=
  if world.assumptions.strict then
    { world with
      assumptions := { world.assumptions with division_by_zero_is_null := false, string_beyond_double_is_largest := false } }
  else world

mutual
  partial def evaluate (world : World) (environment : Environment) : Expr → Run Val
    | .null => pure .null
    | .int value => pure (.int value)
    | .dec literal =>
      match parse_number world.assumptions literal with
      | some (exact, _) => pure (.dec exact ((literal.splitOn ".").getD 1 "").length)
      | none => fail (.unsupported s!"the literal {literal}")
    | .real literal =>
      match Double.ofDecimal literal with
      | some number => pure (.real number)
      | none => fail (.sql 1367 s!"Illegal double '{literal}' value found during parsing")
    | .text value => pure (.str value)
    | .v name =>
      let held := environment.frame.value? name
      if world.assumptions.variable_before_column then
        match held with
        | some value => pure value
        | none => lift (name_in_scope environment.scope name)
      else
        match name_in_scope environment.scope name, held with
        | .ok value, _ => pure value
        | .error _, some value => pure value
        | .error failure, none => fail failure
    | .col source name => lift (column_in_scope environment.scope source name)
    | .not_ operand => do
      let value ← evaluate world environment operand
      pure (of_truth ((← lift (truth world.assumptions value)).map (!·)))
    | .neg operand => do
      match ← evaluate world environment operand with
      | .null => pure .null
      | .int value => pure (.int (-value))
      | .dec value scale => pure (.dec (-value) scale)
      | other =>
        match ← real_of world.assumptions other with
        | some number => pure (.real number.negate)
        | none => pure .null
    | .binary .and_ left right => do
      let first ← lift (truth world.assumptions (← evaluate world environment left))
      if first == some false then pure (.int 0)
      else
        let second ← lift (truth world.assumptions (← evaluate world environment right))
        if second == some false then pure (.int 0)
        else pure (of_truth (if first == some true && second == some true then some true else none))
    | .binary .or_ left right => do
      let first ← lift (truth world.assumptions (← evaluate world environment left))
      if first == some true then pure (.int 1)
      else
        let second ← lift (truth world.assumptions (← evaluate world environment right))
        if second == some true then pure (.int 1)
        else pure (of_truth (if first == some false && second == some false then some false else none))
    | .binary operator left right => do
      let first ← evaluate world environment left
      let second ← evaluate world environment right
      let compared (holds : Ordering → Bool) : Run Val := do
        if mixed world environment left right first second then fail (.sql 1267 "Illegal mix of collations")
        pure (of_truth ((← lift (compare_values world.assumptions first second)).map holds))
      match operator with
      | .eq => compared (· == .eq)
      | .ne => compared (· != .eq)
      | .lt => compared (· == .lt)
      | .le => compared (· != .gt)
      | .gt => compared (· == .gt)
      | .ge => compared (· != .lt)
      | .bit_and | .bit_or => do
        match ← lift (as_bits world.assumptions first), ← lift (as_bits world.assumptions second) with
        | some one, some other => pure (.int (if operator == .bit_and then one &&& other else one ||| other))
        | _, _ => pure .null
      | _ => lift (arithmetic world.assumptions operator first second)
    | .is_null operand => do
      pure (.int (if (← evaluate world environment operand) == .null then 1 else 0))
    | .is_not_null operand => do
      pure (.int (if (← evaluate world environment operand) == .null then 0 else 1))
    | .between operand low high => do
      let value ← evaluate world environment operand
      let least ← evaluate world environment low
      let most ← evaluate world environment high
      let above := (← lift (compare_values world.assumptions value least)).map (· != .lt)
      let below := (← lift (compare_values world.assumptions value most)).map (· != .gt)
      pure (of_truth (
        if above == some false || below == some false then some false
        else if above == some true && below == some true then some true
        else none))
    | .in_list operand items => do
      let value ← evaluate world environment operand
      let mut unknown := false
      for item in items do
        match ← lift (compare_values world.assumptions value (← evaluate world environment item)) with
        | some .eq => return .int 1
        | none => unknown := true
        | _ => pure ()
      pure (if unknown then .null else .int 0)
    | .like operand pattern => do
      match ← text_of world.assumptions (← evaluate world environment operand), ← text_of world.assumptions (← evaluate world environment pattern) with
      | some held, some wanted =>
        if mixed world environment operand pattern (.str held) (.str wanted) then fail (.sql 1267 "Illegal mix of collations")
        else pure (.int (if like_holds world.assumptions wanted.toList held.toList then 1 else 0))
      | _, _ => pure .null
    | .fn name arguments => do
      match name.toUpper, arguments with
      | "IF", [condition, first, second] => do
        let holds ← lift (truth world.assumptions (← evaluate world environment condition))
        evaluate world environment (if holds == some true then first else second)
      | "IFNULL", [first, second] => do
        match ← evaluate world environment first with
        | .null => evaluate world environment second
        | value => pure value
      | "ROW_COUNT", [] => do pure (.int (← get).row_count)
      | "LAST_INSERT_ID", [] => do pure (.int (← get).last_insert_id)
      | _, _ => do
        let values ← arguments.mapM (evaluate world environment)
        match world.routine? name with
        | some routine => call_function world routine values
        | none => builtin world.assumptions name values
    | .aggregate name operand => do
      match environment.group with
      | none => fail (.sql 1111 "Invalid use of group function")
      | some rows => do
        let mut best : Val := .null
        for row in rows do
          let value ← evaluate world { environment with scope := row ++ environment.scope, group := none } operand
          match ← lift (compare_values world.assumptions value best) with
          | some order => if (name == "MAX" && order == .gt) || (name == "MIN" && order == .lt) then best := value
          | none => if best == .null then best := value
        pure best
    | .count_all =>
      match environment.group with
      | some rows => pure (.int rows.length)
      | none => fail (.sql 1111 "Invalid use of group function")
    | .cast_ operand target => do
      let value ← evaluate world environment operand
      match target with
      | .char => do
        match ← text_of world.assumptions value with
        | some held => pure (.str held)
        | none => pure .null
      | .signed => do
        match value with
        | .null => pure .null
        | .int whole => pure (.int whole)
        | .dec exact _ => pure (.int (round_half_away exact))
        | .real number =>
          let whole := if world.assumptions.real_to_integer_half_even then round_half_even number.value
            else round_half_away number.value
          -- Beyond 64 bits the cast gives the nearest end of the range, with a warning.
          pure (.int (max (-9223372036854775808) (min 9223372036854775807 whole)))
        | .str held =>
          -- The whole number a string starts with; anything after it is dropped with a warning.
          let characters := held.toList.dropWhile is_space
          let (negative, rest) : Bool × List Char :=
            match characters with
            | '-' :: more => (true, more)
            | '+' :: more => (false, more)
            | more => (false, more)
          let magnitude : Nat := (digitsValue (rest.takeWhile Char.isDigit)).getD 0
          pure (.int (if negative then -(magnitude : Int) else magnitude))
        | .bin _ => fail (.unsupported "a binary string cast to a whole number")
      | .decimal precision scale => lift (store world.assumptions (.decimal precision scale) value)
    | .trim side removed operand => do
      let cut ← match removed with
        | some expression => text_of world.assumptions (← evaluate world environment expression)
        | none => pure (some " ")
      match ← text_of world.assumptions (← evaluate world environment operand), cut with
      | some held, some taken => pure (.str (String.ofList (trimmed side taken.toList held.toList)))
      | _, _ => pure .null
    | .case_ branches otherwise => do
      for (condition, value) in branches do
        if (← lift (truth world.assumptions (← evaluate world environment condition))) == some true then
          return ← evaluate world environment value
      match otherwise with
      | some value => evaluate world environment value
      | none => pure .null
    | .collate operand _ => evaluate world environment operand
    | .exists_ query => do
      let (_, rows) ← run_query world environment query
      pure (.int (if rows.isEmpty then 0 else 1))
    | .scalar query => do
      match ← run_query world environment query with
      | (_, []) => pure .null
      | (_, [[value]]) => pure value
      | (_, [_]) => fail (.sql 1241 "Operand should contain 1 column(s)")
      | _ => fail (.sql 1242 "Subquery returns more than 1 row")

  /-- The rows a `SELECT` looks at, after its joins and its `WHERE`. -/
  partial def joined_rows (world : World) (environment : Environment) (source : Option Source)
      (joins : List (Source × Expr)) (condition : Option Expr) : Run (List (List Binding)) := do
    let database ← get
    let mut current : List (List Binding) ←
      match source with
      | none => pure [[]]
      | some first => (lift (database.rows_of environment first)).map fun rows => rows.map fun row => [row]
    for (joined, on) in joins do
      let more ← lift (database.rows_of environment joined)
      let mut next : Array (List Binding) := #[]
      for row in current do
        for binding in more do
          let candidate := row ++ [binding]
          let holds ← lift (truth world.assumptions
            (← evaluate world { environment with scope := candidate ++ environment.scope, group := none } on))
          if holds == some true then next := next.push candidate
      current := next.toList
    match condition with
    | none => pure current
    | some test => do
      let mut kept : Array (List Binding) := #[]
      for row in current do
        let holds ← lift (truth world.assumptions
          (← evaluate world { environment with scope := row ++ environment.scope, group := none } test))
        if holds == some true then kept := kept.push row
      pure kept.toList

  partial def run_select (world : World) (environment : Environment) : Select → Run (List String × List (List Val))
    | .mk items source joins condition order limit => do
      let rows ← joined_rows world environment source joins condition
      let names := items.map item_name
      if items.any fun (value, _) => has_aggregate value then
        let inner : Environment := { environment with group := some rows }
        let values ← items.mapM fun (value, _) => evaluate world inner value
        pure (names, [values])
      else
        let within (row : List Binding) : Environment := { environment with scope := row ++ environment.scope, group := none }
        -- A name in `ORDER BY` is a column of the result before it is anything else.
        let key_of_order (expression : Expr) : Expr :=
          match expression with
          | .v name =>
            match items.find? fun (_, alias) => alias == some name with
            | some (value, _) => value
            | none => expression
          | other => other
        let mut keyed : Array (List Val × List Binding) := #[]
        for row in rows do
          let keys ← order.mapM fun (expression, _) => evaluate world (within row) (key_of_order expression)
          keyed := keyed.push (keys, row)
        let directions := order.map (·.2)
        let before (left right : List Val × List Binding) : Bool :=
          let rec walk : List Val → List Val → List Bool → Bool
            | first :: lefts, second :: rights, descending :: more =>
              let order : Ordering :=
                match first, second with
                | .null, .null => .eq
                | .null, _ => if world.assumptions.null_orders_first then .lt else .gt
                | _, .null => if world.assumptions.null_orders_first then .gt else .lt
                | _, _ =>
                  match compare_values world.assumptions first second with
                  | .ok (some found) => found
                  | _ => .eq
              if order == .eq then walk lefts rights more
              else (order == .lt) != descending
            | _, _, _ => false
          walk left.1 right.1 directions
        let sorted := if order.isEmpty then keyed.toList else insertion_sorted before keyed.toList
        let taken := match limit with
          | some count => sorted.take count
          | none => sorted
        let mut out : Array (List Val) := #[]
        for (_, row) in taken do
          out := out.push (← items.mapM fun (value, _) => evaluate world (within row) value)
        pure (names, out.toList)

  partial def run_query (world : World) (environment : Environment) : Query → Run (List String × List (List Val))
    | .plain body => run_select world environment body
    | .recursive name anchor step body => do
      let (names, first) ← run_select world environment anchor
      let mut all := first
      let mut last := first
      let mut depth := 0
      while !last.isEmpty do
        depth := depth + 1
        if depth > world.assumptions.recursion_limit then
          fail (.sql 3636 s!"Recursive query aborted after {world.assumptions.recursion_limit + 1} iterations")
        let (_, more) ← run_select world { environment with relations := (name, names, last) :: environment.relations } step
        all := all ++ more
        last := more
      run_select world { environment with relations := (name, names, all) :: environment.relations } body

  partial def call_function (world : World) (routine : Routine) (arguments : List Val) : Run Val := do
    if routine.kind != .function then fail (.sql 1305 s!"FUNCTION {routine.name} does not exist")
    if routine.parameters.length != arguments.length then
      fail (.sql 1318 s!"Incorrect number of arguments for FUNCTION {routine.name}")
    let mut frame : Frame := []
    for (parameter, value) in routine.parameters.zip arguments do
      frame := (parameter.name, parameter.type, ← lift (store world.assumptions parameter.type value)) :: frame
    let (_, returned) ← execute_all world frame routine.body
    match returned, routine.returns with
    | some value, some type => lift (store world.assumptions type value)
    | _, _ => fail (.sql 1321 s!"FUNCTION {routine.name} ended without RETURN")

  partial def call_procedure (world : World) (frame : Frame) (name : String) (arguments : List Expr) : Run Frame := do
    match world.routine? name with
    | none => fail (.sql 1305 s!"PROCEDURE {name} does not exist")
    | some routine => do
      if routine.kind != .procedure then fail (.sql 1305 s!"PROCEDURE {name} does not exist")
      if routine.parameters.length != arguments.length then
        fail (.sql 1318 s!"Incorrect number of arguments for PROCEDURE {name}; expected {routine.parameters.length}, got {arguments.length}")
      let environment : Environment := { frame }
      let mut inner : Frame := []
      for (parameter, argument) in routine.parameters.zip arguments do
        let given ← match parameter.mode with
          | .input => evaluate world environment argument
          | .output =>
            match argument with
            | .v target =>
              if (frame.value? target).isNone then fail (.sql 1414 s!"OUT or INOUT argument for {name} is not a variable")
              else pure .null
            | _ => fail (.sql 1414 s!"OUT or INOUT argument for {name} is not a variable")
          | .both =>
            match argument with
            | .v target =>
              match frame.value? target with
              | some value => pure value
              | none => fail (.sql 1414 s!"OUT or INOUT argument for {name} is not a variable")
            | _ => fail (.sql 1414 s!"OUT or INOUT argument for {name} is not a variable")
        inner := (parameter.name, parameter.type, ← lift (store world.assumptions parameter.type given)) :: inner
      let (after, _) ← execute_all world inner routine.body
      if !world.assumptions.call_keeps_row_count then modify fun database => { database with row_count := 0 }
      -- A parameter is the first of its name declared, so the last in the frame.
      let mut outer := frame
      for (parameter, argument) in routine.parameters.zip arguments do
        if parameter.mode != .input then
          match argument, (after.reverse.find? fun entry => same_name entry.1 parameter.name) with
          | .v target, some (_, _, value) => outer ← lift (set_variable world.assumptions outer target value)
          | _, _ => pure ()
      pure outer

  /-- The statements in order. The second part is the value of a `RETURN`, which ends them. -/
  partial def execute_all (world : World) (frame : Frame) : List Statement → Run (Frame × Option Val)
    | [] => pure (frame, none)
    | statement :: rest => do
      match ← execute world frame statement with
      | (after, some value) => pure (after, some value)
      | (after, none) => execute_all world after rest

  partial def execute (world : World) (frame : Frame) : Statement → Run (Frame × Option Val)
    | .declare names type default => do
      let mut after := frame
      for name in names do
        let value ← match default with
          | some expression => evaluate world { frame := after } expression
          | none => pure .null
        after := (name, type, ← lift (store world.assumptions type value)) :: after
      pure (after, none)
    | .set name value => do
      let given ← evaluate world { frame } value
      let after ← lift (set_variable world.assumptions frame name given)
      if world.assumptions.set_clears_row_count then modify fun database => { database with row_count := 0 }
      pure (after, none)
    | .if_ branches otherwise => do
      for (condition, body) in branches do
        if (← lift (truth world.assumptions (← evaluate world { frame } condition))) == some true then
          return ← execute_all world frame body
      execute_all world frame otherwise
    | .while_ condition body => do
      let mut after := frame
      let mut turns := 0
      while (← lift (truth world.assumptions (← evaluate world { frame := after } condition))) == some true do
        turns := turns + 1
        if turns > 100000 then fail (.unsupported "a loop of more than 100000 turns")
        match ← execute_all world after body with
        | (next, some value) => return (next, some value)
        | (next, none) => after := next
      pure (after, none)
    | .call procedure arguments => do
      pure (← call_procedure world frame procedure arguments, none)
    | .select query => do
      let (names, rows) ← run_query world { frame } query
      modify fun database => { database with sets := database.sets ++ [{ names, rows }], row_count := -1 }
      pure (frame, none)
    | .select_into query targets => do
      let (_, rows) ← run_query world { frame } query
      match rows with
      | [] =>
        modify fun database => { database with row_count := if world.assumptions.select_into_counts_rows then 0 else -1 }
        pure (frame, none)
      | [row] =>
        if row.length != targets.length then fail (.sql 1222 "The used SELECT statements have a different number of columns")
        let mut after := frame
        for (target, value) in targets.zip row do
          after ← lift (set_variable world.assumptions after target value)
        modify fun database => { database with row_count := if world.assumptions.select_into_counts_rows then 1 else -1 }
        pure (after, none)
      | _ => fail (.sql 1172 "Result consisted of more than one row")
    | .insert name columns source => do
      let world := world.changing
      let rows : List (List Val) ← match source with
        | .rows written => written.mapM fun row => row.mapM (evaluate world { frame })
        | .query query => (run_query world { frame } query).map (·.2)
      let mut inserted := 0
      let mut first_given : Option Int := none
      for row in rows do
        let database ← get
        match database.table? name with
        | none => fail (.sql 1146 s!"Table '{name}' doesn't exist")
        | some held => do
          let named := if columns.isEmpty then held.columns.map (·.name) else columns
          if named.length != row.length then fail (.sql 1136 "Column count doesn't match value count")
          for given in named do
            if !(held.columns.any fun definition => same_name definition.name given) then
              fail (.sql 1054 s!"Unknown column '{given}' in 'field list'")
          let mut next := held.next
          let mut built : Array Val := #[]
          for definition in held.columns do
            let given : Option Val := value_at named row definition.name
            let value : Val ←
              if definition.auto_increment then
                match given with
                | some (.int whole) =>
                  if whole == 0 then pure (Val.int next)
                  else pure (Val.int whole)
                | some .null | none => pure (Val.int next)
                | some other => lift (store world.assumptions definition.type other)
              else
                match given with
                | some value => lift (store world.assumptions definition.type value)
                | none =>
                  match definition.default with
                  | some written =>
                    if definition.type == .datetime then pure (Val.str written)
                    else lift (store world.assumptions definition.type (.str written))
                  | none =>
                    if definition.not_null && world.assumptions.strict then
                      fail (.sql 1364 s!"Field '{definition.name}' doesn't have a default value")
                    else pure Val.null
            if definition.not_null && value == .null then fail (.sql 1048 s!"Column '{definition.name}' cannot be null")
            if definition.auto_increment then
              match value with
              | .int whole =>
                if given == none || given == some .null || given == some (.int 0) then
                  if first_given.isNone then first_given := some whole
                if whole ≥ next then next := (whole + 1).toNat
              | _ => pure ()
            built := built.push value
          let placed_rows ← lift (placed world.assumptions held built.toList)
          set (database.with_table name { held with rows := placed_rows, next })
          inserted := inserted + 1
      modify fun database =>
        { database with row_count := inserted, last_insert_id := first_given.getD database.last_insert_id }
      pure (frame, none)
    | .update target joins assignments condition => do
      let world := world.changing
      let environment : Environment := { frame }
      let rows ← joined_rows world environment (some target) joins condition
      let database ← get
      match database.table? target.table with
      | none => fail (.sql 1146 s!"Table '{target.table}' doesn't exist")
      | some held => do
        let mut current := held.rows.toArray
        let mut matched : List Nat := []
        let mut changed := 0
        for row in rows do
          match row with
          | [] => pure ()
          | first :: others => do
            if others.any fun other => other.index == first.index && joins.any fun (joined, _) =>
                joined.table == target.table && joined.alias.getD joined.table == other.alias then
              fail (.unsupported "an UPDATE of a row joined to itself")
            if matched.contains first.index then continue
            matched := first.index :: matched
            -- Assignments run left to right, and a later one reads what an earlier one wrote.
            let mut binding := first
            for (name, value) in assignments do
              match held.columns.zipIdx.find? fun (definition, _) => same_name definition.name name with
              | none => fail (.sql 1054 s!"Unknown column '{name}' in 'field list'")
              | some (definition, place) => do
                let given ← evaluate world { environment with scope := binding :: others } value
                let stored ← lift (store world.assumptions definition.type given)
                if definition.not_null && stored == .null then fail (.sql 1048 s!"Column '{definition.name}' cannot be null")
                binding := { binding with values := binding.values.set place stored }
            if !(binding.values == first.values) then changed := changed + 1
            current := current.set! first.index binding.values
        let after := { held with rows := current.toList }
        let keys := after.rows.map (key_of after)
        if !(primary_key after).isEmpty && keys.eraseDups.length != keys.length then
          fail (.sql 1062 "Duplicate entry for key 'PRIMARY'")
        let count : Int := if world.assumptions.update_counts_matched_rows then matched.length else changed
        set { database.with_table target.table after with row_count := count }
        pure (frame, none)
    | .delete wanted source joins condition => do
      let world := world.changing
      let environment : Environment := { frame }
      let rows ← joined_rows world environment (some source) joins condition
      let alias := wanted.getD (source.alias.getD source.table)
      let sources := source :: joins.map (·.1)
      match sources.find? fun candidate => candidate.alias.getD candidate.table == alias with
      | none => fail (.sql 1109 s!"Unknown table '{alias}' in MULTI DELETE")
      | some from_source => do
        let database ← get
        match database.table? from_source.table with
        | none => fail (.sql 1146 s!"Table '{from_source.table}' doesn't exist")
        | some held => do
          let gone : List Nat := (rows.filterMap fun row => (row.find? fun binding => binding.alias == alias).map (·.index)).eraseDups
          let kept := (held.rows.zipIdx.filter fun (_, index) => !gone.contains index).map (·.1)
          set { database.with_table from_source.table { held with rows := kept } with row_count := (gone.length : Int) }
          pure (frame, none)
    | .create_temporary name columns => do
      let database ← get
      if database.tables.any fun (held, table) => held == name && table.temporary then
        fail (.sql 1050 s!"Table '{name}' already exists")
      set { database with tables := (name, { columns, temporary := true }) :: database.tables, row_count := 0 }
      pure (frame, none)
    | .drop_temporary name => do
      let database ← get
      if !(database.tables.any fun (held, table) => held == name && table.temporary) then
        fail (.sql 1051 s!"Unknown table '{name}'")
      let rec without : List (String × Table) → List (String × Table)
        | [] => []
        | (held, table) :: rest => if held == name && table.temporary then rest else (held, table) :: without rest
      set { database with tables := without database.tables, row_count := 0 }
      pure (frame, none)
    | .start_transaction => do
      modify fun database =>
        { database with
          saved := some (database.tables.map fun (name, table) => (name, table.rows, table.next)), row_count := 0 }
      pure (frame, none)
    | .commit => do
      modify fun database => { database with saved := none, row_count := 0 }
      pure (frame, none)
    | .rollback => do
      modify fun database =>
        match database.saved with
        | none => { database with row_count := 0 }
        | some saved =>
          { database with
            saved := none, row_count := 0,
            tables := database.tables.map fun (name, table) =>
              if table.temporary && !world.assumptions.temporary_rows_roll_back then (name, table)
              else
                match saved.find? (·.1 == name) with
                | some (_, rows, next) =>
                  (name, { table with rows, next := if world.assumptions.auto_increment_outlives_rollback then table.next else next })
                | none => (name, { table with rows := [] }) }
      pure (frame, none)
    | .return_ value => do
      pure (frame, some (← evaluate world { frame } value))
end

/-! ## Changing a routine

A repair of a stock routine is said as a change to its text: an expression put in place of another, a statement
in place of another. Each change counts the places it was made, so a repair that no longer finds its place is
seen. -/

abbrev Counting := StateM Nat

mutual
  /-- The expression with `change` applied wherever it gives one, outermost first. -/
  partial def Expr.rewritten (change : Expr → Option Expr) (expression : Expr) : Counting Expr := do
    match change expression with
    | some replaced =>
      modify (· + 1)
      pure replaced
    | none =>
      match expression with
      | .not_ operand => return .not_ (← operand.rewritten change)
      | .neg operand => return .neg (← operand.rewritten change)
      | .binary operator left right => return .binary operator (← left.rewritten change) (← right.rewritten change)
      | .is_null operand => return .is_null (← operand.rewritten change)
      | .is_not_null operand => return .is_not_null (← operand.rewritten change)
      | .between operand low high =>
        return .between (← operand.rewritten change) (← low.rewritten change) (← high.rewritten change)
      | .in_list operand items => return .in_list (← operand.rewritten change) (← items.mapM (·.rewritten change))
      | .like operand pattern => return .like (← operand.rewritten change) (← pattern.rewritten change)
      | .fn name arguments => return .fn name (← arguments.mapM (·.rewritten change))
      | .aggregate name operand => return .aggregate name (← operand.rewritten change)
      | .cast_ operand target => return .cast_ (← operand.rewritten change) target
      | .trim side removed operand =>
        let cut ← match removed with
          | some held => (some ·) <$> held.rewritten change
          | none => pure none
        return .trim side cut (← operand.rewritten change)
      | .case_ branches otherwise =>
        let changed ← branches.mapM fun (condition, value) => do
          pure (← condition.rewritten change, ← value.rewritten change)
        let last ← match otherwise with
          | some held => (some ·) <$> held.rewritten change
          | none => pure none
        return .case_ changed last
      | .collate operand collation => return .collate (← operand.rewritten change) collation
      | .exists_ query => return .exists_ (← query.rewritten change)
      | .scalar query => return .scalar (← query.rewritten change)
      | other => return other

  partial def Select.rewritten (change : Expr → Option Expr) : Select → Counting Select
    | .mk items source joins condition order limit => do
      let changed_items ← items.mapM fun (value, alias) => do pure (← value.rewritten change, alias)
      let changed_joins ← joins.mapM fun (joined, on) => do pure (joined, ← on.rewritten change)
      let changed_condition ← match condition with
        | some held => (some ·) <$> held.rewritten change
        | none => pure none
      let changed_order ← order.mapM fun (key, descending) => do pure (← key.rewritten change, descending)
      pure (.mk changed_items source changed_joins changed_condition changed_order limit)

  partial def Query.rewritten (change : Expr → Option Expr) : Query → Counting Query
    | .plain body => return .plain (← body.rewritten change)
    | .recursive name anchor step body =>
      return .recursive name (← anchor.rewritten change) (← step.rewritten change) (← body.rewritten change)
end

/-- The statement with `replace` applied where it gives statements, and `change` applied to every expression of
what is left. -/
partial def Statement.rewritten (change : Expr → Option Expr) (replace : Statement → Option (List Statement))
    (statement : Statement) : Counting (List Statement) := do
  match replace statement with
  | some replaced =>
    modify (· + 1)
    pure replaced
  | none =>
    let all (statements : List Statement) : Counting (List Statement) :=
      List.flatten <$> statements.mapM (Statement.rewritten change replace)
    let optional (held : Option Expr) : Counting (Option Expr) :=
      match held with
      | some expression => (some ·) <$> expression.rewritten change
      | none => pure none
    let on_joins (joins : List (Source × Expr)) : Counting (List (Source × Expr)) :=
      joins.mapM fun (joined, on) => do pure (joined, ← on.rewritten change)
    match statement with
    | .declare names type default => return [.declare names type (← optional default)]
    | .set name value => return [.set name (← value.rewritten change)]
    | .if_ branches otherwise =>
      let changed ← branches.mapM fun (condition, body) => do pure (← condition.rewritten change, ← all body)
      return [.if_ changed (← all otherwise)]
    | .while_ condition body => return [.while_ (← condition.rewritten change) (← all body)]
    | .call procedure arguments => return [.call procedure (← arguments.mapM (·.rewritten change))]
    | .select query => return [.select (← query.rewritten change)]
    | .select_into query targets => return [.select_into (← query.rewritten change) targets]
    | .insert name columns (.rows rows) =>
      return [.insert name columns (.rows (← rows.mapM fun row => row.mapM (·.rewritten change)))]
    | .insert name columns (.query query) => return [.insert name columns (.query (← query.rewritten change))]
    | .update target joins assignments condition =>
      let changed ← assignments.mapM fun (name, value) => do pure (name, ← value.rewritten change)
      return [.update target (← on_joins joins) changed (← optional condition)]
    | .delete wanted source joins condition => return [.delete wanted source (← on_joins joins) (← optional condition)]
    | .return_ value => return [.return_ (← value.rewritten change)]
    | other => return [other]

/-- The routine changed, and in how many places. -/
def Routine.rewritten (routine : Routine) (change : Expr → Option Expr)
    (replace : Statement → Option (List Statement) := fun _ => none) : Routine × Nat :=
  let (body, count) := ((List.flatten <$> routine.body.mapM (Statement.rewritten change replace)).run 0)
  ({ routine with body }, count)

/-! ## A call from outside -/

/-- What the statement `CALL name (values..., @result)` gives: the database after it, or as the error found it,
and then the result sets in the order the procedure selected them with `@result`. The last argument is a session
variable that holds NULL; it is the one argument an `OUT` parameter may take. -/
def call_from_outside (world : World) (database : Database) (name : String) (values : List Val) :
    Database × Except Failure (List ResultSet × Val) :=
  match world.routine? name with
  | none => (database, .error (.sql 1305 s!"PROCEDURE {name} does not exist"))
  | some routine =>
    if routine.kind != .procedure then (database, .error (.sql 1305 s!"PROCEDURE {name} does not exist"))
    else if routine.parameters.length != values.length + 1 then
      (database, .error (.sql 1318
        s!"Incorrect number of arguments for PROCEDURE {name}; expected {routine.parameters.length}, got {values.length + 1}"))
    else
      let given := values.map some ++ [none]
      let built : Except Failure Frame :=
        (routine.parameters.zip given).foldlM (init := []) fun frame (parameter, value) =>
          match parameter.mode, value with
          | .input, some held =>
            (store world.assumptions parameter.type held).map fun stored => (parameter.name, parameter.type, stored) :: frame
          | .input, none => .ok ((parameter.name, parameter.type, .null) :: frame)
          | _, some _ => .error (.sql 1414 s!"OUT or INOUT argument for {name} is not a variable")
          | _, none => .ok ((parameter.name, parameter.type, .null) :: frame)
      match built with
      | .error failure => (database, .error failure)
      | .ok frame =>
        match ((execute_all world frame routine.body).run).run { database with sets := [] } with
        | (.error failure, reached) => ({ reached with sets := [] }, .error failure)
        | (.ok (after, _), changed) =>
          let result : Val :=
            match routine.parameters.getLast? with
            | some parameter =>
              if parameter.mode == .input then .null
              else ((after.reverse.find? fun entry => same_name entry.1 parameter.name).map (·.2.2)).getD .null
            | none => .null
          ({ changed with sets := [] }, .ok (changed.sets, result))

/-- The connection as a new one finds the database: an open transaction rolled back, no temporary table. -/
def Database.as_new_connection (database : Database) : Database :=
  let restored : List (String × Table) :=
    match database.saved with
    | none => database.tables
    | some saved =>
      database.tables.map fun (name, held) =>
        match saved.find? (·.1 == name) with
        | some (_, rows, _) => (name, { held with rows })
        | none => (name, { held with rows := [] })
  { tables := restored.filter fun (_, held) => !held.temporary }

end SpatialFabric.Stock
