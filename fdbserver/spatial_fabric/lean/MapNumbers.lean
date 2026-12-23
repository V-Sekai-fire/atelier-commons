/-
 * MapNumbers.lean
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
# Numbers as JavaScript has them

A JSON number is an IEEE-754 binary64 value. The model holds one exactly, as a rational, and does every step
in integer and rational arithmetic: reading a literal, printing, and arithmetic all round to nearest, ties to
even, with no `Float` anywhere.

Trigonometric functions are not provided: their results are not rational, so they cannot be rounded correctly
by exact arithmetic of this kind.
-/
namespace SpatialFabric.Map

/-- A finite binary64 value, held exactly. Every function here that makes one gives a rational a double holds.

There is one zero. JavaScript prints both of its zeros as `0`, and nothing here tells them apart: a division by
zero is refused whatever the zero's sign, and no other operation of this file depends on it. -/
structure Double where
  value : Rat
  deriving Repr, BEq, Inhabited

/-- The defects a planted control puts in the number handling. The model uses none. -/
structure NumberDefect where
  tiesAwayFromEven : Bool := false
  truncatingPrinter : Bool := false
  seventeenDigits : Bool := false

def twoToThe (power : Int) : Rat :=
  if power ≥ 0 then ((2 ^ power.toNat : Nat) : Rat) else mkRat 1 (2 ^ (-power).toNat)

def tenToThe (power : Int) : Rat :=
  if power ≥ 0 then ((10 ^ power.toNat : Nat) : Rat) else mkRat 1 (10 ^ (-power).toNat)

def magnitudeOf (value : Rat) : Rat := if value < 0 then -value else value

/-- The double nearest a rational, ties to even, subnormals included. `none` when it is not finite. -/
def Double.roundWith (defect : NumberDefect) (exact : Rat) : Option Double :=
  if exact.num == 0 then some { value := 0 }
  else
    let numerator := exact.num.natAbs
    let denominator := exact.den
    -- The quotient lies between 2^(estimate + 51) and 2^(estimate + 53), so one step settles the exponent.
    let estimate : Int := (numerator.log2 : Int) - (denominator.log2 : Int) - 52
    let scaled (power : Int) : Nat × Nat :=
      if power ≥ 0 then (numerator, denominator * 2 ^ power.toNat) else (numerator * 2 ^ (-power).toNat, denominator)
    let settled : Int :=
      let (above, below) := scaled estimate
      if above / below ≥ 2 ^ 53 then estimate + 1 else if above / below < 2 ^ 52 then estimate - 1 else estimate
    let power : Int := if settled < -1074 then -1074 else settled
    let (above, below) := scaled power
    let mantissa := above / below
    let remainder := above % below
    let up := 2 * remainder > below || (2 * remainder == below && (defect.tiesAwayFromEven || mantissa % 2 == 1))
    let magnitude := (((if up then mantissa + 1 else mantissa) : Nat) : Rat) * twoToThe power
    if magnitude ≥ twoToThe 1024 then none
    else some { value := if exact.num < 0 then -magnitude else magnitude }

def Double.round (exact : Rat) : Option Double := Double.roundWith {} exact

def Double.zero : Double := { value := 0 }

/-- An integer as a double: itself up to 2^53, the nearest double beyond. -/
def Double.ofInt (value : Int) : Double := (Double.round (value : Rat)).getD Double.zero

def Double.isNegative (number : Double) : Bool := number.value < 0

/-- An integer of magnitude at most 2^53 - 1: the numbers JavaScript holds as exact integers. `5`, `5.0` and
`5e0` are one such number. -/
def Double.isSafeInteger (number : Double) : Bool :=
  number.value.den == 1 && number.value.num.natAbs ≤ 9007199254740991

/-- The nearest integer, a half going away from zero. Exact for a number that is an integer already. -/
def Double.rounded (number : Double) : Int :=
  let magnitude : Nat := (2 * number.value.num.natAbs + number.value.den) / (2 * number.value.den)
  if number.value.num < 0 then -(magnitude : Int) else magnitude

/-! ## Reading a literal -/

def digitsValue (characters : List Char) : Option Nat :=
  if characters.isEmpty || !characters.all Char.isDigit then none
  else some (characters.foldl (fun value character => value * 10 + (character.toNat - '0'.toNat)) 0)

/-- A JSON number literal as its double: a minus sign, digits, a fraction, an exponent. `none` when the text is
no such literal, and when it rounds to infinity, which `JSON.parse` gives and the service refuses. -/
def Double.ofDecimalWith (defect : NumberDefect) (text : String) : Option Double :=
  let characters := text.toList
  let (negative, unsigned) : Bool × List Char :=
    match characters with
    | '-' :: rest => (true, rest)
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
    | _ :: '-' :: digits => (digitsValue digits).map fun value => -(value : Int)
    | _ :: '+' :: digits => (digitsValue digits).map fun value => (value : Int)
    | _ :: digits => (digitsValue digits).map fun value => (value : Int)
  match digitsValue whole, (if afterWhole.isEmpty then some 0 else digitsValue fraction), exponent with
  | some wholeValue, some fractionValue, some written =>
    let places := if afterWhole.isEmpty then 0 else fraction.length
    let coefficient := wholeValue * 10 ^ places + fractionValue
    let power : Int := written - places
    let order : Int := (toString coefficient).length + power
    -- Far outside what a double holds, the answer is known without raising ten to the power.
    if coefficient == 0 || order < -330 then some Double.zero
    else if order > 310 then none
    else
      let magnitude := (coefficient : Rat) * tenToThe power
      Double.roundWith defect (if negative then -magnitude else magnitude)
  | _, _, _ => none

def Double.ofDecimal (text : String) : Option Double := Double.ofDecimalWith {} text

/-! ## Printing -/

/-- The digits and the place of the point of the shortest decimal that reads back as `magnitude`: the pair
`(digits, point)` stands for `0.digits` times ten to the `point`. Tries one digit, then two, up to seventeen,
which always reads back. Of two decimals of one length that read back, the nearer is taken, and of two equally
near the even one. -/
def shortestDigits (defect : NumberDefect) (magnitude : Rat) (point : Int) : Nat → Nat → Nat × Int
  | 0, _ => (0, point)
  | fuel + 1, count =>
    let scaled := magnitude / tenToThe (point - count)
    let low := scaled.num.natAbs / scaled.den
    let high := low + 1
    let readsBack (digits : Nat) : Bool :=
      (Double.round ((digits : Rat) * tenToThe (point - count))).map (·.value) == some magnitude
    let belowHalf := scaled - (low : Rat) < (high : Rat) - scaled
    let half := scaled - (low : Rat) == (high : Rat) - scaled
    let nearest := if belowHalf || (half && low % 2 == 0) then low else high
    let chosen : Option Nat :=
      if defect.seventeenDigits then (if count == 17 then some nearest else none)
      else if readsBack low && readsBack high then some nearest
      else if readsBack low then some low
      else if readsBack high then some high
      else if count ≥ 17 then some nearest
      else none
    match chosen with
    | none => shortestDigits defect magnitude point fuel (count + 1)
    | some digits =>
      let kept := if defect.truncatingPrinter then low else digits
      if kept == 10 ^ count then (10 ^ (count - 1), point + 1) else (kept, point)

def zeros (count : Int) : String := String.ofList (List.replicate count.toNat '0')

/-- ECMAScript's `Number::toString`: the shortest digits that read back as the same double, written `150`,
`0.5`, `0.000001`, `1e+21`, `1e-7`. -/
def Double.toJavaScriptWith (defect : NumberDefect) (number : Double) : String :=
  if number.value.num == 0 then "0"
  else
    let magnitude := magnitudeOf number.value
    -- Ten to the (guess - 1) is below the magnitude, and ten to the (guess + 1) is above it.
    let guess : Int := ((toString magnitude.num.natAbs).length : Int) - ((toString magnitude.den).length : Int)
    let (value, point) := shortestDigits defect magnitude (if magnitude ≥ tenToThe guess then guess + 1 else guess) 17 1
    let digits := (toString value).toList
    let count : Int := digits.length
    let sign := if number.value < 0 then "-" else ""
    if count ≤ point ∧ point ≤ 21 then sign ++ String.ofList digits ++ zeros (point - count)
    else if 0 < point ∧ point ≤ 21 then
      sign ++ String.ofList (digits.take point.toNat) ++ "." ++ String.ofList (digits.drop point.toNat)
    else if -6 < point ∧ point ≤ 0 then sign ++ "0." ++ zeros (-point) ++ String.ofList digits
    else
      let power := point - 1
      let fraction := digits.drop 1
      sign ++ String.ofList (digits.take 1) ++ (if fraction.isEmpty then "" else "." ++ String.ofList fraction) ++
        (if power < 0 then "e-" else "e+") ++ toString power.natAbs

def Double.toJavaScript (number : Double) : String := Double.toJavaScriptWith {} number

/-! ## Arithmetic

Each result is the double nearest the exact result, ties to even, and `none` when that is not finite. -/

def Double.add (left right : Double) : Option Double := Double.round (left.value + right.value)
def Double.subtract (left right : Double) : Option Double := Double.round (left.value - right.value)
def Double.multiply (left right : Double) : Option Double := Double.round (left.value * right.value)

def Double.divide (left right : Double) : Option Double :=
  if right.value.num == 0 then none else Double.round (left.value / right.value)

def Double.negate (number : Double) : Double := { value := -number.value }

def Double.compare (left right : Double) : Ordering :=
  if left.value < right.value then .lt else if right.value < left.value then .gt else .eq

def squareRootBits : Nat → Nat → Nat → Nat
  | 0, _, root => root
  | bit + 1, square, root =>
    let raised := root + 2 ^ bit
    squareRootBits bit square (if raised * raised ≤ square then raised else root)

/-- The largest integer whose square is at most `square`. -/
def integerSquareRoot (square : Nat) : Nat := squareRootBits (square.log2 / 2 + 1) square 0

/-- The double nearest the square root. `none` for a negative number.

The root is found to more than seventy bits. Where it is not exact, the middle of the two neighbouring
seventy-bit values is rounded in its place: no double and no midpoint of two doubles lies strictly between
them, so it rounds as the root itself does. -/
def Double.squareRoot (number : Double) : Option Double :=
  if number.value < 0 then none
  else if number.value.num == 0 then some Double.zero
  else
    let numerator := number.value.num.natAbs
    let denominator := number.value.den
    let half : Int := ((numerator.log2 : Int) - (denominator.log2 : Int)) / 2
    let shift : Nat := (72 - half).toNat
    let scaled := numerator * 4 ^ shift
    let square := scaled / denominator
    let root := integerSquareRoot square
    if root * root == square && scaled % denominator == 0 then Double.round ((root : Rat) * twoToThe (-(shift : Int)))
    else Double.round (((2 * root + 1 : Nat) : Rat) * twoToThe (-(shift : Int) - 1))

end SpatialFabric.Map
