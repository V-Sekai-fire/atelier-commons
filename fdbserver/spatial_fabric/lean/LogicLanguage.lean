/-
 * LogicLanguage.lean
 *
 * This source file is part of the FoundationDB open source project
 *
 * Copyright 2013-2026 Apple Inc. and the FoundationDB project authors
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
# The logic language

Rules and facts, as the relational engine (`fdbserver/netphys/RelEngine.h`) reads them from the cluster. This
file is the language written once: its terms, what a query over a program means (`query`), and the bytes a rule
is stored as (`serializeRule`). The engine in C++ is one implementation of that meaning; the gate holds the two
together by asking both the same questions.

The meaning is the engine's, bound for bound. A search spends fuel, one unit a goal. Rules are expanded only
above a depth bound. A fact scan and a rule scan each have a limit. A search that any of these cut short is
*incomplete*: its answers are some of the answers, and the absence of one means nothing. `query` says which.

Facts are binary, `relation(first, second)`, and are read in key order, which for the text this language
carries is byte order. Three builtins test and never enumerate: `lt` and `le` order unsigned decimal numerals
by value, `ne` holds when two texts differ. `ext_of(path, extension)` computes.
-/
namespace SpatialFabric.Logic

inductive Term where
  | var (index : Nat)
  | const (text : String)
  deriving Repr, BEq, Inhabited

structure Literal where
  predicate : String
  arguments : List Term
  deriving Repr, BEq, Inhabited

structure Rule where
  head : Literal
  body : List Literal
  deriving Repr, BEq, Inhabited

structure Fact where
  relation : String
  first : String
  second : String
  deriving Repr, BEq, Inhabited

/-- Rules of one head are tried in the order they are listed, which is the order of their stored ids. -/
structure Program where
  rules : List Rule
  facts : List Fact
  deriving Inhabited

/-- What bounds a search. The defaults are the engine's. -/
structure Bounds where
  fuel : Nat := 10000
  depth : Nat := 32
  ruleScan : Nat := 1000
  factScan : Nat := 10000

structure Answer where
  /-- Whole argument tuples, in the order found, each once. -/
  rows : List (List String)
  complete : Bool
  deriving Repr, BEq

/-! ## Numerals and builtins -/

def isDecimal (text : String) : Bool :=
  !text.isEmpty && text.all Char.isDigit

def stripZeros (text : String) : String :=
  let stripped := String.ofList (text.toList.dropWhile (· == '0'))
  if stripped.isEmpty then "0" else stripped

/-- Less, equal or greater, by value, whatever the widths. Both must be decimal. -/
def compareDecimal (left right : String) : Ordering :=
  let l := stripZeros left
  let r := stripZeros right
  if l.length != r.length then compare l.length r.length else compare l r

def extensionOf (path : String) : String :=
  match path.splitOn "." with
  | [] | [_] => ""
  | parts => parts.getLast!

def isComparison (literal : Literal) : Bool :=
  literal.arguments.length == 2 && (literal.predicate == "lt" || literal.predicate == "le" || literal.predicate == "ne")

/-! ## The search -/

abbrev Bindings := Array (Option String)

structure Budget where
  fuel : Nat
  incomplete : Bool := false

abbrev Search := StateM Budget

def markIncomplete : Search Unit := modify fun budget => { budget with incomplete := true }

def variableCount (rule : Rule) : Nat :=
  let ofLiteral (literal : Literal) : Nat :=
    literal.arguments.foldl (fun most term => match term with | .var index => max most (index + 1) | .const _ => most) 0
  (rule.head :: rule.body).foldl (fun most literal => max most (ofLiteral literal)) 0

def resolve (bindings : Bindings) : Term → Option String
  | .const text => some text
  | .var index => bindings.getD index none

/-- Binds a literal's arguments to a tuple, or fails where they disagree. -/
def unify (arguments : List Term) (tuple : List String) (bindings : Bindings) : Option Bindings :=
  (arguments.zip tuple).foldlM (init := bindings) fun bound (term, value) =>
    match term with
    | .const text => if text == value then some bound else none
    | .var index =>
      match bound.getD index none with
      | some held => if held == value then some bound else none
      | none => some (bound.setIfInBounds index (some value))

def factsOf (program : Program) (relation : String) : List Fact :=
  program.facts.filter (·.relation == relation)

mutual

/-- One goal: every rule whose head matches, then the stored facts. `gas` only makes the recursion total; a
search is bounded by its fuel and depth long before it. -/
def evaluateGoal (program : Program) (bounds : Bounds) (gas : Nat) (predicate : String)
    (pattern : List (Option String)) (depth : Nat) : Search (List (List String)) := do
  match gas with
  | 0 => markIncomplete; return []
  | gas + 1 =>
    if (← get).fuel == 0 then
      markIncomplete
      return []
    modify fun budget => { budget with fuel := budget.fuel - 1 }
    let rules := program.rules.filter (·.head.predicate == predicate)
    let mut solutions : List (List String) := []
    if depth == 0 then
      -- Below the depth bound rules are not expanded. That only loses answers if there are rules to expand.
      if !rules.isEmpty then markIncomplete
    else
      if rules.length >= bounds.ruleScan then markIncomplete
      for rule in rules.take bounds.ruleScan do
        if rule.head.arguments.length == pattern.length then
          let start : Bindings := Array.replicate (variableCount rule) none
          -- Only the bound positions of the pattern constrain the head.
          let bound := (rule.head.arguments.zip pattern).foldlM (init := start) fun held (term, wanted) =>
            match wanted with
            | none => some held
            | some value => unify [term] [value] held
          if let some bindings := bound then
            solutions := solutions ++ (← continueBody program bounds gas rule 0 bindings depth)
    match pattern with
    | [first, second] =>
      let stored := factsOf program predicate
      match first, second with
      | some a, some b =>
        if stored.any (fun fact => fact.first == a && fact.second == b) then solutions := solutions ++ [[a, b]]
      | some a, none =>
        let found := (stored.filter (·.first == a)).map (·.second) |>.toArray.qsort (· < ·) |>.toList
        if found.length >= bounds.factScan then markIncomplete
        solutions := solutions ++ (found.take bounds.factScan).map fun b => [a, b]
      | none, some b =>
        let found := (stored.filter (·.second == b)).map (·.first) |>.toArray.qsort (· < ·) |>.toList
        if found.length >= bounds.factScan then markIncomplete
        solutions := solutions ++ (found.take bounds.factScan).map fun a => [a, b]
      | none, none =>
        -- The facts of a relation are not enumerated whole, so any there are would be lost.
        if !stored.isEmpty then markIncomplete
    | _ => pure ()
    return solutions

/-- The body of a rule from one literal on; at the end, the head as a solution. -/
def continueBody (program : Program) (bounds : Bounds) (gas : Nat) (rule : Rule) (index : Nat)
    (bindings : Bindings) (depth : Nat) : Search (List (List String)) := do
  match gas with
  | 0 => markIncomplete; return []
  | gas + 1 =>
    if (← get).fuel == 0 then
      markIncomplete
      return []
    match rule.body[index]? with
    | none => return [rule.head.arguments.map fun term => (resolve bindings term).getD ""]
    | some literal =>
      if literal.predicate == "ext_of" && literal.arguments.length == 2 then
        match resolve bindings literal.arguments[0]! with
        | none => return []
        | some path =>
          match unify [literal.arguments[1]!] [extensionOf path] bindings with
          | some extended => continueBody program bounds gas rule (index + 1) extended depth
          | none => return []
      else if isComparison literal then
        let ordering := literal.predicate != "ne"
        match resolve bindings literal.arguments[0]!, resolve bindings literal.arguments[1]! with
        | some left, some right =>
          if ordering && !(isDecimal left && isDecimal right) then
            -- A numeral that is not one is bad data, and cannot be answered "no" with a straight face.
            markIncomplete
            return []
          let holds :=
            if !ordering then left != right
            else if literal.predicate == "lt" then compareDecimal left right == .lt
            else compareDecimal left right != .gt
          if holds then continueBody program bounds gas rule (index + 1) bindings depth else return []
        | _, _ =>
          -- An unbound argument is a rule whose literals are in the wrong order.
          markIncomplete
          return []
      else
        let pattern := literal.arguments.map (resolve bindings)
        let found ← evaluateGoal program bounds gas literal.predicate pattern (depth - 1)
        let mut solutions : List (List String) := []
        for tuple in found do
          if tuple.length == literal.arguments.length then
            if let some extended := unify literal.arguments tuple bindings then
              solutions := solutions ++ (← continueBody program bounds gas rule (index + 1) extended depth)
        return solutions

end

/-- `predicate(pattern)` over `program`: the tuples that satisfy it, and whether the search ran to its end. -/
def query (program : Program) (predicate : String) (pattern : List (Option String)) (bounds : Bounds := {}) : Answer :=
  let gas := (bounds.fuel + 1) * 64
  let (found, budget) := (evaluateGoal program bounds gas predicate pattern bounds.depth).run { fuel := bounds.fuel }
  { rows := found.eraseDups, complete := !budget.incomplete }

/-! ## The stored form -/

def bytesOf (text : String) : List UInt8 := text.toUTF8.toList

/-- One string element of a FoundationDB tuple: 0x02, the bytes with 0x00 written 0x00 0xFF, 0x00. -/
def encodeElement (text : String) : List UInt8 :=
  [0x02] ++ (bytesOf text).flatMap (fun byte => if byte == 0 then [0x00, 0xff] else [byte]) ++ [0x00]

def encodeTuple (elements : List String) : List UInt8 := elements.flatMap encodeElement

def serializeTerm : Term → List UInt8
  | .var index => [0x00, index.toUInt8]
  | .const text =>
    let bytes := bytesOf text
    [0x01, (bytes.length % 256).toUInt8, (bytes.length / 256).toUInt8] ++ bytes

def serializeLiteral (literal : Literal) : List UInt8 :=
  let name := bytesOf literal.predicate
  [name.length.toUInt8] ++ name ++ [literal.arguments.length.toUInt8] ++ literal.arguments.flatMap serializeTerm

/-- `u8 bodyCount, Literal head, Literal body[bodyCount]`, as `deserializeRule` reads it. -/
def serializeRule (rule : Rule) : List UInt8 :=
  [rule.body.length.toUInt8] ++ serializeLiteral rule.head ++ rule.body.flatMap serializeLiteral

structure Row where
  key : List UInt8
  value : List UInt8
  deriving BEq

def padded (value width : Nat) : String :=
  let digits := toString value
  "".pushn '0' (width - digits.length) ++ digits

/-- The rule rows, each rule under `("rule", head, id)` with ids counted per head in three digits. -/
def ruleRows (rules : List Rule) : List Row := Id.run do
  let mut counts : List (String × Nat) := []
  let mut rows : List Row := []
  for rule in rules do
    let head := rule.head.predicate
    let count := (counts.lookup head).getD 0
    counts := (head, count + 1) :: counts.filter (·.1 != head)
    rows := rows ++ [{ key := encodeTuple ["rule", head, padded count 3], value := serializeRule rule }]
  return rows

/-- A fact is two rows: the engine reads children through the reverse one. -/
def factRows (fact : Fact) : List Row :=
  [{ key := encodeTuple ["edb", fact.relation, fact.first, fact.second], value := [] },
   { key := encodeTuple ["edbr", fact.relation, fact.second, fact.first], value := [] }]

end SpatialFabric.Logic
