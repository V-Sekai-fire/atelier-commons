/-
 * MapTrigonometry.lean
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

/-!
# Sine, cosine and arcsine

The stock database places a terrestrial object on a cylinder or a sphere with `RADIANS`, `SIN` and `COS`, and
measures a search's distance with `ASIN`, each on doubles (`design/stock/matrix.md` 4.3, 4.4 and 12;
`terrestrial.md` 2.9). A sine is not rational, and the database takes it from the mathematics library of the
machine it runs on, which no source names. So the model does not work one out. Each of the three is an
operation of the host, opaque here: the model holds its result at the arguments of a table and nowhere else, and
an action that needs it at another argument is one the model does not answer.

Every row of the table is the true value correctly rounded: the double nearest it. The rows at zero are exact.
The others were worked by MPFR 4.2.2 (through gmpy2 2.3.2, at 53 bits, to nearest) and by mpmath 1.4.1 (its own
arithmetic at 400 bits, then to the nearest double), which agree on every one, and `rows_hold` below proves each
again from a series in exact arithmetic. A host whose library is not correctly rounded at one of these arguments
gives another last digit there. The stock engine was asked for all thirteen and gave these doubles, bit for bit
(`design/stock/measured.md`).

`RADIANS` is one multiplication by the double nearest pi over 180. The sources do not show it; the stock engine
gave that product, bit for bit, for every whole degree from -360 to 360.
-/
namespace SpatialFabric.Map

/-- The three operations of the host. `none` where the model does not hold the result. -/
structure Trigonometry where
  sine : Double → Option Double
  cosine : Double → Option Double
  arcsine : Double → Option Double

/-- The double nearest pi over 180. -/
def radians_per_degree : Double := (Double.ofDecimal "0.017453292519943295").getD Double.zero

/-- `RADIANS`: `none` when the product is not finite. -/
def Double.radians (degrees : Double) : Option Double := degrees.multiply radians_per_degree

/-- An argument and the result there, each written as the shortest decimal that reads back as its double. -/
abbrev KnownRow := String × String

/-- The radians of 0, 30, 60, 90 and 180 degrees. -/
def known_sines : List KnownRow :=
  [("0", "0"), ("0.5235987755982988", "0.49999999999999994"), ("1.0471975511965976", "0.8660254037844386"),
   ("1.5707963267948966", "1"), ("3.141592653589793", "1.2246467991473532e-16")]

def known_cosines : List KnownRow :=
  [("0", "1"), ("0.5235987755982988", "0.8660254037844387"), ("1.0471975511965976", "0.5000000000000001"),
   ("1.5707963267948966", "6.123233995736766e-17"), ("3.141592653589793", "-1")]

/-- No chord, a chord of a quarter turn as the doubles of the script make it, and a chord of a half turn. -/
def known_arcsines : List KnownRow :=
  [("0", "0"), ("0.7071067811865475", "0.7853981633974482"), ("1", "1.5707963267948966")]

def known_result (rows : List KnownRow) (argument : Double) : Option Double :=
  rows.findSome? fun (given, result) =>
    if Double.ofDecimal given == some argument then Double.ofDecimal result else none

/-- The host as the model holds it. -/
def host_trigonometry : Trigonometry :=
  { sine := known_result known_sines, cosine := known_result known_cosines, arcsine := known_result known_arcsines }

/-- The cosine and the sine of an angle given in degrees. -/
def cosine_and_sine (trigonometry : Trigonometry) (degrees : Double) : Option (Double × Double) := do
  let angle ← degrees.radians
  pure (← trigonometry.cosine angle, ← trigonometry.sine angle)

/-! ## The proof of a row

A sum whose terms change sign and shrink lies between any two of its partial sums that follow one another. So a
sine, a cosine and an arctangent each lie between two rationals as close together as wanted, and a row holds
when both of them round to it: rounding keeps order, so everything between them rounds to it too. -/

/-- Two partial sums that follow one another, the lesser first: of `first`, then each term the one before it
times `ratio (place)`, for `terms` terms. The terms must shrink from the last one on. -/
def series_bounds (first : Rat) (ratio : Nat → Rat) (terms : Nat) : Rat × Rat :=
  let (sum, term) := (List.range terms).foldl (init := (first, first)) fun (sum, term) place =>
    let next := term * ratio (place + 1)
    (sum + next, next)
  let before := sum - term
  if before < sum then (before, sum) else (sum, before)

def series_terms : Nat := 48

/-- A sine between two rationals. The terms shrink from the second on for an argument of size up to four. -/
def sine_bounds (argument : Rat) : Rat × Rat :=
  series_bounds argument (fun place => -(argument * argument) / (((2 * place) * (2 * place + 1) : Nat) : Rat))
    series_terms

def cosine_bounds (argument : Rat) : Rat × Rat :=
  series_bounds 1 (fun place => -(argument * argument) / (((2 * place - 1) * (2 * place) : Nat) : Rat)) series_terms

/-- The arctangent of one over a whole number of two or more. -/
def arctangent_bounds (inverse : Nat) : Rat × Rat :=
  let small := mkRat 1 inverse
  series_bounds small (fun place => -(small * small) * (((2 * place - 1 : Nat) : Rat) / ((2 * place + 1 : Nat) : Rat)))
    series_terms

/-- Pi between two rationals: sixteen arctangents of a fifth less four of one over 239. -/
def pi_bounds : Rat × Rat :=
  let (fifth_low, fifth_high) := arctangent_bounds 5
  let (small_low, small_high) := arctangent_bounds 239
  (16 * fifth_low - 4 * small_high, 16 * fifth_high - 4 * small_low)

def both_round_to (bounds : Rat × Rat) (claimed : Double) : Bool :=
  Double.round bounds.1 == some claimed && Double.round bounds.2 == some claimed

def within_four (argument : Double) : Bool := magnitudeOf argument.value ≤ 4

def sine_row_holds (argument claimed : Double) : Bool :=
  within_four argument && both_round_to (sine_bounds argument.value) claimed

def cosine_row_holds (argument claimed : Double) : Bool :=
  within_four argument && both_round_to (cosine_bounds argument.value) claimed

/-- An arcsine is proved through the sine, which rises from minus a quarter turn to a quarter turn: the claimed
angle holds when the argument lies strictly between the sines of the two points half way to the doubles next to
it, since every angle strictly between those two points rounds to it. The two doubles are the claimed angle less
and plus one step; that they are doubles, and that none lies between, is checked and not taken on trust. An
argument of one is a quarter turn itself, and is proved from pi. -/
def arcsine_row_holds (argument claimed : Double) : Bool :=
  if argument.value == 1 then both_round_to (pi_bounds.1 / 2, pi_bounds.2 / 2) claimed
  else if argument.is_zero then claimed.is_zero
  else if argument.value < 0 || argument.value > 1 || claimed.value ≤ 0 then false
  else
    let step := twoToThe ((claimed.value.num.natAbs.log2 : Int) - (claimed.value.den.log2 : Int) - 52)
    let below := claimed.value - step
    let above := claimed.value + step
    let rounded (exact : Rat) : Option Rat := (Double.round exact).map (·.value)
    let half_below := claimed.value - step / 2
    let half_above := claimed.value + step / 2
    rounded below == some below && rounded above == some above &&
      (rounded half_below == some below || rounded half_below == some claimed.value) &&
      (rounded half_above == some above || rounded half_above == some claimed.value) &&
      half_above < mkRat 3 2 && (sine_bounds half_below).2 < argument.value &&
      argument.value < (sine_bounds half_above).1

/-- The rows of a table that are not proved, as their arguments. -/
def unproved (rows : List KnownRow) (holds : Double → Double → Bool) : List String :=
  rows.filterMap fun (given, result) =>
    match Double.ofDecimal given, Double.ofDecimal result with
    | some argument, some claimed => if holds argument claimed then none else some given
    | _, _ => some given

/-- Every row of the three tables that the series do not prove. Empty when all hold. -/
def rows_unproved : List String :=
  (unproved known_sines sine_row_holds).map ("the sine of " ++ ·) ++
  (unproved known_cosines cosine_row_holds).map ("the cosine of " ++ ·) ++
  (unproved known_arcsines arcsine_row_holds).map ("the arcsine of " ++ ·)

end SpatialFabric.Map
