/-
 * ProcedureEmit.lean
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
import MapProcedures
open SpatialFabric.Map

/-!
`spatial_fabric_procedures <directory>` checks the model of the stock procedures against answers worked by
hand from `design/stock/`, then prints `procedures_gold.txt`: the same script of steps with the model's
answers, for the C++ implementation to replay. A second argument `controls` also lists, for each action of the
celestial and the terrestrial slice, the planted controls caught at its own steps and how many steps it has.

It exits non-zero, printing nothing usable, when a hand-worked answer does not hold, a planted control is not
caught, an action of the celestial or the terrestrial slice has no planted control caught at a step of its own, a
row of sine, cosine or arcsine is not proved, or a stock action is missing from the model's list: a model that is
wrong must not print.

The expected texts below are written out, or put together from written fragments by plain concatenation. They
share no code with the model.
-/

/-! ## Expected texts, by hand -/

def ok : String := r#"{"nResult":0,"aResultSet":[]}"#

/-- No call was made, or the database refused the arguments. -/
def noCall : String := r#"{"nResult":-1,"aResultSet":[]}"#

def failures (rows : List (String × String)) : String :=
  "{\"nResult\":" ++ toString (-1 - (rows.length : Int)) ++ ",\"aResultSet\":[[" ++
    ",".intercalate (rows.map fun (code, message) => "{\"dwError\":" ++ code ++ ",\"sError\":\"" ++ message ++ "\"}") ++
    "]]}"

def refusal (code message : String) : String := failures [(code, message)]

def opened (index : Nat) : String := r#"{"nResult":0,"aResultSet":[[{"twRMPObjectIx":"# ++ toString index ++ "}]]}"

/-- An object's text as the value of `Object`: JSON inside a JSON string. -/
def objectRow (objectText : String) : String :=
  "{\"Object\":\"" ++ (objectText.replace "\\" "\\\\").replace "\"" "\\\"" ++ "\"}"

def sets (rows : List (List String)) : String :=
  "{\"nResult\":0,\"aResultSet\":[" ++ ",".intercalate (rows.map fun row => "[" ++ ",".intercalate row ++ "]") ++ "]}"

def physicalObject (parentClass parentIndex index counter flags : Nat) (fields : String) (children : Nat) : String :=
  r#"{"ObjectHead":{"Parent":{"wClass":"# ++ toString parentClass ++ r#","twObjectIx":"# ++ toString parentIndex ++
  r#"},"Self":{"wClass":73,"twObjectIx":"# ++ toString index ++ r#"},"twEventIz":"# ++ toString counter ++
  r#","wFlags":"# ++ toString flags ++ "}," ++ fields ++ r#","nChildren":"# ++ toString children ++ "}"

def rootObject (counter : Nat) (name : String) : String :=
  r#"{"ObjectHead":{"Parent":{"wClass":0,"twObjectIx":0},"Self":{"wClass":70,"twObjectIx":1},"twEventIz":"# ++
  toString counter ++ r#","wFlags":32},"wsName":""# ++ name ++ r#""}"#

/-- A read of root 1: the root, no celestial child, no terrestrial child, the physical children. -/
def rootRead (counter : Nat) (name : String) (physicalRows : List String) : String :=
  sets [[objectRow (rootObject counter name)], [], [], physicalRows]

def event (type : String) (selfClass selfIndex childClass childIndex flags counter : Nat) (object child : String) :
    String :=
  r#"{"sType":""# ++ type ++ r#"","pControl":{"Self":{"wClass":"# ++ toString selfClass ++ r#","twObjectIx":"# ++
  toString selfIndex ++ r#"},"Child":{"wClass":"# ++ toString childClass ++ r#","twObjectIx":"# ++
  toString childIndex ++ r#"},"wFlags":"# ++ toString flags ++ r#","twEventIz":"# ++ toString counter ++
  r#"},"pObject":{"# ++ object ++ r#"},"pChild":{"# ++ child ++ r#"},"pChange":{}}"#

def openEvent (selfClass selfIndex child counter : Nat) (fields : String) : String :=
  event "RMPOBJECT_OPEN" selfClass selfIndex 73 child 1 counter "" fields

def closeEvent (selfClass selfIndex child counter : Nat) : String :=
  event "RMPOBJECT_CLOSE" selfClass selfIndex 73 child 2 counter "" ""

def changeEvent (type : String) (selfClass selfIndex counter : Nat) (object : String) : String :=
  event type selfClass selfIndex 0 0 16 counter object ""

/-- The fields of an object of type 1, fiction, at the origin, with no resource but a reference. -/
def plainFields (name bound reference : String) : String :=
  r#""bType":1,"bSubtype":0,"bFiction":1,"bMovable":0,"wsName":""# ++ name ++
  r#"","dp3Position":[0,0,0],"dq4Rotation":[0,0,0,1],"dd3Scale":[1,1,1],"dd3Bound":["# ++ bound ++
  r#"],"Resource":{"qwResource":0,"sName":"","sReference":""# ++ reference ++ r#""}"#

def sceneFields : String := plainFields "My First Scene" "150,150,150" ""
def helloFields : String :=
  plainFields "Hello World!" "134.65382385253906,13.596150933846705,129.60743890149325" "/objects/capsule.glb"
def leafFields : String := plainFields "Leaf" "150,150,150" ""
def outerFields : String := plainFields "Outer" "150,150,150" ""
def innerFields : String := plainFields "Inner" "150,150,150" ""
def otherFields : String := plainFields "Other" "150,150,150" ""

def numbersFields : String := plainFields "Numbers" "150,150,150" ""

/-- Object 8 after its transform and its last bound were set. -/
def numbersEdited : String :=
  r#""bType":1,"bSubtype":0,"bFiction":1,"bMovable":0,"wsName":"Numbers","dp3Position":[0.000001,1.5e-7,100000000000000000000],"dq4Rotation":[0,0,0.7071067811865476,0.7071067811865476],"dd3Scale":[123456789012345680000,0.3333333333333333,2.2250738585072014e-308],"dd3Bound":[4188.890450536353,50795864152661500,914438.33223],"Resource":{"qwResource":0,"sName":"","sReference":""}"#

/-- Object 2 after its name, type, resource, transform and bound were each set. -/
def editedFields : String :=
  r#""bType":2,"bSubtype":3,"bFiction":0,"bMovable":1,"wsName":"say \"hi\" O'Brien","dp3Position":[1,2,3],"dq4Rotation":[0,0,0.7071067811865476,0.7071067811865476],"dd3Scale":[2.5,0.5,0.25],"dd3Bound":[1e+21,1e-7,0],"Resource":{"qwResource":7,"sName":"https://abc-cdn.rp1.com/sector/0/123/456/0123456789.json","sReference":"/objects/duck.glb"}"#

/-- An attachment point: `sAttachment` stands where `Resource` would. -/
def portalFields (reference : String) : String :=
  r#""bType":1,"bSubtype":255,"bFiction":0,"bMovable":0,"wsName":"Portal","dp3Position":[0,0,0],"dq4Rotation":[0,0,0,1],"dd3Scale":[1,1,1],"dd3Bound":[150,150,150],"sAttachment":""# ++
  reference ++ "\""

/-! ## Requests -/

def integer (value : Int) : Json := .ofInt value
/-- A number as a request's JSON writes it. -/
def number (literal : String) : Json := .number ((Double.ofDecimal literal).getD Double.zero)
def text (value : String) : Json := .string value

def newObject (name : Json) (type subtype fiction movable : Int) (reference : Json) (bound : List Json) :
    List (String × Json) :=
  [("Name_wsRMPObjectId", name), ("Type_bType", integer type), ("Type_bSubtype", integer subtype),
   ("Type_bFiction", integer fiction), ("Type_bMovable", integer movable), ("Owner_twRPersonaIx", integer 1),
   ("Resource_qwResource", integer 0), ("Resource_sName", text ""), ("Resource_sReference", reference)] ++
  transformNames.zip [integer 0, integer 0, integer 0, integer 0, integer 0, integer 0, integer 1, integer 1,
                      integer 1, integer 1] ++
  boundNames.zip bound

def plainObject (name : String) : List (String × Json) :=
  newObject (text name) 1 0 1 0 (text "") [integer 150, integer 150, integer 150]

def helloObject : List (String × Json) :=
  newObject (text "Hello World!") 1 0 1 0 (text "/objects/capsule.glb")
    [number "134.65382385253906", number "13.596150933846705", number "129.60743890149325"]

def portalObject : List (String × Json) :=
  newObject (text "Portal") 1 255 0 0 (text "/fabric/other.msf.json") [integer 150, integer 150, integer 150]

def replaced (fields changes : List (String × Json)) : List (String × Json) :=
  fields.map fun (name, value) => (name, (changes.lookup name).getD value)

def root (fields : List (String × Json)) : List (String × Json) := ("twRMRootIx", integer 1) :: fields
def physical (index : Int) (fields : List (String × Json)) : List (String × Json) :=
  ("twRMPObjectIx", integer index) :: fields
def close (closed deleteAll : Int) : List (String × Json) :=
  [("twRMPObjectIx_Close", integer closed), ("bDeleteAll", integer deleteAll)]
def parent (parentClass parentIndex : Int) : List (String × Json) :=
  [("wClass", integer parentClass), ("twObjectIx", integer parentIndex)]
def subscription (objectClass : Json) (index : Int) : List (String × Json) :=
  [("wClass_Object", objectClass), ("twObjectIx", integer index)]
def named (name : Json) : List (String × Json) := [("Name_wsRMPObjectId", name)]
def typed (type subtype fiction movable : Json) : List (String × Json) :=
  [("Type_bType", type), ("Type_bSubtype", subtype), ("Type_bFiction", fiction), ("Type_bMovable", movable)]
def resourced (resource name reference : Json) : List (String × Json) :=
  [("Resource_qwResource", resource), ("Resource_sName", name), ("Resource_sReference", reference)]

/-! ## The script

One run of steps on the stock seed. Each expectation was worked by hand from the stock files and depends only
on the steps before it. Persona 0 has not logged in, persona 1 is the administrator, persona 2 is a persona
that is no administrator. -/

structure Step where
  persona : Int
  action : String
  data : List (String × Json)
  acknowledgement : String
  /-- The step's events, or for a `subscribe` that succeeds its `recover` payload. -/
  pushed : List String := []
  /-- The persona the session has after a `login` or a `logout` that sets it. -/
  persona_after : Option Int := none

def step (persona : Int) (action : String) (data : List (String × Json)) (acknowledgement : String)
    (pushed : List String := []) : Step :=
  { persona, action, data, acknowledgement, pushed }

/-- A `login` or a `logout`: it pushes nothing, and may leave the session another persona. -/
def session_step (persona : Int) (action : String) (data : List (String × Json)) (acknowledgement : String)
    (persona_after : Option Int) : Step :=
  { persona, action, data, acknowledgement, persona_after }

def physical_script : List Step :=
  [ -- root.md 3.14, 6.1: a read needs no login; four result sets.
    step 0 "RMRoot:update" (root [])
      r#"{"nResult":0,"aResultSet":[[{"Object":"{\"ObjectHead\":{\"Parent\":{\"wClass\":0,\"twObjectIx\":0},\"Self\":{\"wClass\":70,\"twObjectIx\":1},\"twEventIz\":0,\"wFlags\":32},\"wsName\":\"Root\"}"}],[],[],[]]}"#,
    -- root.md 4.6: a write needs a persona, and one that is an administrator.
    step 0 "RMRoot:rmpobject_open" (root (plainObject "My First Scene")) (refusal "1" "twRPersonaIx is invalid"),
    step 2 "RMRoot:rmpobject_open" (root (plainObject "My First Scene")) (refusal "4" "Invalid rights"),
    -- root.md 6.8: the root's counter was 0.
    step 1 "RMRoot:rmpobject_open" (root (plainObject "My First Scene")) (opened 1) [openEvent 70 1 1 0 sceneFields],
    -- physical.md 6.7: the parent's counter was 0; the sample's second object.
    step 1 "RMPObject:rmpobject_open" (physical 1 helloObject) (opened 2) [openEvent 73 1 2 0 helloFields],
    -- physical.md 3.4, 6.10: the two example texts, canonical.
    step 0 "RMPObject:update" (physical 1 [])
      r#"{"nResult":0,"aResultSet":[[{"Object":"{\"ObjectHead\":{\"Parent\":{\"wClass\":70,\"twObjectIx\":1},\"Self\":{\"wClass\":73,\"twObjectIx\":1},\"twEventIz\":1,\"wFlags\":32},\"bType\":1,\"bSubtype\":0,\"bFiction\":1,\"bMovable\":0,\"wsName\":\"My First Scene\",\"dp3Position\":[0,0,0],\"dq4Rotation\":[0,0,0,1],\"dd3Scale\":[1,1,1],\"dd3Bound\":[150,150,150],\"Resource\":{\"qwResource\":0,\"sName\":\"\",\"sReference\":\"\"},\"nChildren\":1}"}],[{"Object":"{\"ObjectHead\":{\"Parent\":{\"wClass\":73,\"twObjectIx\":1},\"Self\":{\"wClass\":73,\"twObjectIx\":2},\"twEventIz\":0,\"wFlags\":16},\"bType\":1,\"bSubtype\":0,\"bFiction\":1,\"bMovable\":0,\"wsName\":\"Hello World!\",\"dp3Position\":[0,0,0],\"dq4Rotation\":[0,0,0,1],\"dd3Scale\":[1,1,1],\"dd3Bound\":[134.65382385253906,13.596150933846705,129.60743890149325],\"Resource\":{\"qwResource\":0,\"sName\":\"\",\"sReference\":\"/objects/capsule.glb\"},\"nChildren\":0}"}]]}"#,
    step 0 "RMRoot:update" (root []) (rootRead 1 "Root" [objectRow (physicalObject 70 1 1 1 16 sceneFields 1)]),
    -- physical.md 3.5, 3.6: the wire example of a rename, the counter before the change.
    step 1 "RMPObject:name" (physical 2 (named (text "Second"))) ok
      [r#"{"sType":"NAME","pControl":{"Self":{"wClass":73,"twObjectIx":2},"Child":{"wClass":0,"twObjectIx":0},"wFlags":16,"twEventIz":0},"pObject":{"wsName":"Second"},"pChild":{},"pChange":{}}"#],
    -- A string is stored as sent.
    step 1 "RMPObject:name" (physical 2 (named (text "say \"hi\" O'Brien"))) ok
      [changeEvent "NAME" 73 2 1 r#""wsName":"say \"hi\" O'Brien""#],
    -- physical.md 6.2, 5.5.
    step 1 "RMPObject:type" (physical 2 (typed (integer 2) (integer 3) (integer 0) (integer 1))) ok
      [changeEvent "TYPE" 73 2 2 r#""bType":2,"bSubtype":3,"bFiction":0,"bMovable":1"#],
    step 1 "RMPObject:type" (physical 2 (typed (integer 2) (integer 255) (integer 0) (integer 1)))
      (refusal "21" "Type_bSubtype can't change to or from 255"),
    step 1 "RMPObject:type" (physical 2 (typed .null .null (integer 2) .null))
      (failures [("21", "Type_bType is NULL"), ("21", "Type_bSubtype is NULL"), ("21", "Type_bFiction is invalid"),
                 ("21", "Type_bMovable is NULL")]),
    -- physical.md 3.3, 6.3: the name is sent as the sector address.
    step 1 "RMPObject:resource" (physical 2 (resourced (integer 7) (text "~abc:0123456789") (text "/objects/duck.glb"))) ok
      [changeEvent "RESOURCE" 73 2 3
        r#""Resource":{"qwResource":7,"sName":"https://abc-cdn.rp1.com/sector/0/123/456/0123456789.json","sReference":"/objects/duck.glb"}"#],
    -- physical.md 6.4.
    step 1 "RMPObject:transform"
      (physical 2 (transformNames.zip
        [integer 1, integer 2, integer 3, integer 0, integer 0, number "0.7071067811865476",
         number "0.7071067811865476", number "2.5", number "0.5", number "0.25"])) ok
      [changeEvent "TRANSFORM" 73 2 4
        r#""dp3Position":[1,2,3],"dq4Rotation":[0,0,0.7071067811865476,0.7071067811865476],"dd3Scale":[2.5,0.5,0.25]"#],
    -- physical.md 6.6; zero is accepted.
    step 1 "RMPObject:bound" (physical 2 (boundNames.zip [number "1e21", number "1e-7", integer 0])) ok
      [changeEvent "BOUND" 73 2 5 r#""dd3Bound":[1e+21,1e-7,0]"#],
    step 1 "RMPObject:bound" (physical 2 (boundNames.zip [integer (-1), .null, integer 0]))
      (failures [("21", "Bound_dX is invalid"), ("21", "Bound_dY is NULL or NaN")]),
    -- physical.md 6.5, intended: no event, and the counter stays at 6 in the read that follows.
    step 1 "RMPObject:owner" (physical 2 [("Owner_twRPersonaIx", integer 5)]) ok,
    step 0 "RMPObject:update" (physical 2 []) (sets [[objectRow (physicalObject 73 1 2 6 32 editedFields 0)], []]),
    step 1 "RMPObject:owner" (physical 2 [("Owner_twRPersonaIx", integer 0)]) (refusal "21" "Owner_twRPersonaIx is invalid"),
    step 1 "RMPObject:owner" (physical 2 [("Owner_twRPersonaIx", .null)]) (refusal "21" "Owner_twRPersonaIx is NULL"),
    step 1 "RMPObject:rmpobject_open" (physical 2 (plainObject "Leaf")) (opened 3) [openEvent 73 2 3 6 leafFields],
    -- physical.md 6.8.
    step 1 "RMPObject:rmpobject_close" (physical 1 (close 2 0)) (refusal "6" "twRMPObjectIx_Close is not empty"),
    step 1 "RMPObject:rmpobject_close" (physical 1 (close 0 0)) (refusal "5" "twRMPObjectIx_Close is invalid"),
    step 1 "RMPObject:rmpobject_close" (physical 1 (close 99 0)) (refusal "-1" "Failed to delete RMPObject"),
    -- The refusals left object 1's counter at 1. One event, for the closed object only.
    step 1 "RMPObject:rmpobject_close" (physical 1 (close 2 1)) ok [closeEvent 73 1 2 1],
    step 0 "RMPObject:update" (physical 2 []) (refusal "3" "PObject does not exist"),
    step 0 "RMPObject:update" (physical 3 []) (refusal "3" "PObject does not exist"),
    step 0 "RMPObject:update" (physical 1 []) (sets [[objectRow (physicalObject 70 1 1 2 32 sceneFields 0)], []]),
    -- An attachment point; an index is not given out twice.
    step 1 "RMRoot:rmpobject_open" (root portalObject) (opened 4)
      [openEvent 70 1 4 1 (portalFields "/fabric/other.msf.json")],
    step 1 "RMPObject:resource" (physical 4 (resourced (integer 0) (text "") (text "/fabric/new.msf.json"))) ok
      [changeEvent "RESOURCE" 73 4 0 r#""sAttachment":"/fabric/new.msf.json""#],
    step 1 "RMPObject:type" (physical 4 (typed (integer 1) (integer 0) (integer 0) (integer 0)))
      (refusal "21" "Type_bSubtype can't change to or from 255"),
    -- physical.md 6.9: close on the old parent, then open on the new, each with its parent's counter.
    step 1 "RMPObject:parent" (physical 4 (parent 73 1)) ok
      [closeEvent 70 1 4 2, openEvent 73 1 4 2 (portalFields "/fabric/new.msf.json")],
    step 1 "RMPObject:parent" (physical 4 (parent 73 1)) (refusal "99" "The new parent is the same as the current parent"),
    step 1 "RMPObject:parent" (physical 4 (parent 71 1)) (refusal "99" "wClass is invalid"),
    step 1 "RMPObject:parent" (physical 4 (parent 72 1)) (refusal "99" "twObjectIx is invalid"),
    step 1 "RMPObject:parent" (physical 4 (parent 70 2)) (refusal "99" "twObjectIx is invalid"),
    step 1 "RMPObject:parent" (physical 4 (parent 73 99)) (refusal "99" "twObjectIx is invalid"),
    -- The moved object's own counter is the 1 its resource change left.
    step 0 "RMPObject:update" (physical 1 [])
      (sets [[objectRow (physicalObject 70 1 1 3 32 sceneFields 1)],
             [objectRow (physicalObject 73 1 4 1 16 (portalFields "/fabric/new.msf.json") 0)]]),
    -- root.md 6.2, 6.3.
    step 1 "RMRoot:name" (root [("Name_wsRMRootId", text "World")]) ok [changeEvent "NAME" 70 1 3 r#""wsName":"World""#],
    step 1 "RMRoot:owner" (root [("Owner_twRPersonaIx", integer 9)]) ok,
    step 0 "RMRoot:update" (root []) (rootRead 4 "World" [objectRow (physicalObject 70 1 1 3 16 sceneFields 1)]),
    -- root.md 6.9.
    step 1 "RMRoot:rmpobject_close" (root (close 1 0)) (refusal "6" "twRMPObjectIx_Close is not empty"),
    step 1 "RMRoot:rmpobject_close" (root (close 1 1)) ok [closeEvent 70 1 1 4],
    step 0 "RMRoot:update" (root []) (rootRead 5 "World" []),
    -- service.md 3.2: the data goes out as recover, the acknowledgement is empty.
    step 0 "subscribe" (subscription (integer 70) 1) ok [rootRead 5 "World" []],
    -- Rule 8: the class is a number, and its text is none.
    step 0 "subscribe" (subscription (text "70") 1) r#"{"nResult":-1}"#,
    step 0 "subscribe" (subscription (integer 73) 99) (refusal "3" "PObject does not exist"),
    step 0 "subscribe" (subscription (integer 71) 1) (refusal "3" "CObject does not exist"),
    step 0 "subscribe" (subscription (integer 72) 1) (refusal "3" "TObject does not exist"),
    step 0 "subscribe" (subscription (integer 74) 1) r#"{"nResult":-1}"#,
    step 0 "subscribe" [("wClass_Object", integer 73)] noCall,
    step 0 "unsubscribe" (subscription (integer 70) 1) ok,
    -- service.md 3.4: no settings file names the folder.
    step 0 "RMPObject:info" [("sType", text "info"), ("twRMPObjectIx", integer 1)] r#"{"nResult":-2}"#,
    -- service.md 4.3, root.md 0.3: what is not a number, a string or null makes no call.
    step 1 "RMPObject:name" (physical 1 []) noCall,
    step 1 "RMPObject:name" (physical 1 (named (.boolean true))) noCall,
    step 1 "RMPObject:name" (physical 99 (named (text "x"))) (refusal "3" "twRMPObjectIx is unknown"),
    step 1 "RMPObject:name" [("twRMPObjectIx", .null), ("Name_wsRMPObjectId", text "x")]
      (refusal "2" "twRMPObjectIx is invalid"),
    step 0 "RMPObject:update" (physical 0 []) (refusal "2" "PObject is invalid"),
    step 0 "RMRoot:update" [("twRMRootIx", integer 2)] (refusal "3" "Root does not exist"),
    step 0 "RMRoot:update" [("twRMRootIx", integer 0)] (refusal "2" "Root is invalid"),
    step 0 "RMRoot:name" (root [("Name_wsRMRootId", text "x")]) (refusal "1" "twRPersonaIx is invalid"),
    step 1 "RMRoot:name" [("twRMRootIx", integer 2), ("Name_wsRMRootId", text "x")] (refusal "3" "twRMRootIx is unknown"),
    step 1 "RMRoot:name" [("twRMRootIx", integer 0), ("Name_wsRMRootId", text "x")] (refusal "2" "twRMRootIx is invalid"),
    step 1 "RMRoot:name" (root [("Name_wsRMRootId", .null)]) (refusal "21" "Name_wsRMRootId is NULL"),
    step 1 "RMRoot:owner" (root [("Owner_twRPersonaIx", integer 281474976710653)])
      (refusal "21" "Owner_twRPersonaIx is invalid"),
    step 2 "RMRoot:owner" (root [("Owner_twRPersonaIx", integer 3)]) (refusal "4" "Invalid rights"),
    step 1 "RMRoot:rmpobject_close" (root (close 99 1)) (refusal "-1" "Failed to delete RMPObject"),
    step 1 "RMRoot:rmpobject_close" (root (close 0 1)) (refusal "5" "twRMPObjectIx_Close is invalid"),
    -- Three objects for the cases neither the code nor the documents rule on.
    step 1 "RMRoot:rmpobject_open" (root (plainObject "Outer")) (opened 5) [openEvent 70 1 5 5 outerFields],
    step 1 "RMPObject:rmpobject_open" (physical 5 (plainObject "Inner")) (opened 6) [openEvent 73 5 6 0 innerFields],
    step 1 "RMRoot:rmpobject_open" (root (plainObject "Other")) (opened 7) [openEvent 70 1 7 6 otherFields],
    step 1 "RMPObject:name" (physical 6 (named .null)) (refusal "21" "Name_wsRMPObjectId is NULL"),
    -- A name of 49 characters and a type of 256 do not fit their parameters.
    step 1 "RMPObject:name" (physical 6 (named (text (String.ofList (List.replicate 49 'n'))))) noCall,
    step 1 "RMPObject:type" (physical 6 (typed (integer 256) (integer 0) (integer 0) (integer 0))) noCall,
    -- physical.md 6.7: the six validators all run, in the order name, type, owner, resource, transform, bound.
    step 1 "RMPObject:rmpobject_open"
      (physical 5 (replaced (plainObject "Refused")
        [("Name_wsRMPObjectId", .null), ("Owner_twRPersonaIx", integer 0), ("Resource_qwResource", .null),
         ("Resource_sReference", .null), ("Transform_Position_dZ", .null), ("Bound_dY", integer (-1))]))
      (failures [("21", "Name_wsRMPObjectId is NULL"), ("21", "Owner_twRPersonaIx is invalid"),
                 ("21", "Resource_qwResource is NULL"), ("21", "Resource_sReference is NULL"),
                 ("21", "Transform_Position_dZ is NULL or NaN"), ("21", "Bound_dY is invalid")]),
    step 1 "RMPObject:transform"
      (physical 6 (transformNames.zip
        [integer 0, integer 0, integer 0, integer 0, integer 0, integer 0, .null, integer 1, integer 1, integer 1]))
      (refusal "21" "Transform_Rotation_dW is NULL or NaN"),
    step 1 "RMPObject:resource" (physical 6 (resourced .null .null .null))
      (failures [("21", "Resource_qwResource is NULL"), ("21", "Resource_sName is NULL"),
                 ("21", "Resource_sReference is NULL")]),
    -- physical.md 8 U2: moving an object under its own child is not refused.
    step 1 "RMPObject:parent" (physical 5 (parent 73 6)) ok [closeEvent 70 1 5 7, openEvent 73 6 5 0 outerFields],
    step 0 "RMRoot:update" (root []) (rootRead 8 "World" [objectRow (physicalObject 70 1 7 0 16 otherFields 0)]),
    step 0 "RMPObject:update" (physical 5 [])
      (sets [[objectRow (physicalObject 73 6 5 1 32 outerFields 1)], [objectRow (physicalObject 73 5 6 1 16 innerFields 1)]]),
    -- physical.md 8 U2, measured: objects 5 and 6 are each above the other now, and neither can be closed. The
    -- query that gathers what is under one never ends, the database stops it and refuses the call, and they
    -- stay for good. (The close through an object that is not the parent is among the last steps of the script.)
    step 1 "RMPObject:rmpobject_close" (physical 7 (close 5 1)) noCall,
    step 0 "RMPObject:update" (physical 6 [])
      (sets [[objectRow (physicalObject 73 5 6 1 32 innerFields 1)], [objectRow (physicalObject 73 6 5 1 16 outerFields 1)]]),
    step 0 "RMPObject:update" (physical 7 []) (sets [[objectRow (physicalObject 70 1 7 0 32 otherFields 0)], []]),
    -- root.md 0.3, rule 8: a fraction rounds; a text is no number, whether or not it writes one.
    step 0 "RMPObject:update" [("twRMPObjectIx", text "7")] noCall,
    step 0 "RMPObject:update" [("twRMPObjectIx", number "6.5")] (sets [[objectRow (physicalObject 70 1 7 0 32 otherFields 0)], []]),
    step 0 "RMPObject:update" [("twRMPObjectIx", text "seven")] noCall,
    step 0 "subscribe" (subscription (integer 73) 7) ok [sets [[objectRow (physicalObject 70 1 7 0 32 otherFields 0)], []]],
    -- physical.md 8 U1: an object can close itself.
    step 1 "RMPObject:rmpobject_close" (physical 7 (close 7 0)) ok [closeEvent 73 7 7 0],
    step 0 "RMRoot:update" (root []) (rootRead 8 "World" []),
    -- Doubles that are awkward to print. A literal is read as the double nearest it, and printed as the shortest
    -- decimal that reads back as that double.
    step 1 "RMRoot:rmpobject_open" (root (plainObject "Numbers")) (opened 8) [openEvent 70 1 8 8 numbersFields],
    step 1 "RMPObject:bound" (physical 8 (boundNames.zip [number "0.1", number "1e21", number "1e-7"])) ok
      [changeEvent "BOUND" 73 8 0 r#""dd3Bound":[0.1,1e+21,1e-7]"#],
    step 1 "RMPObject:bound"
      (physical 8 (boundNames.zip [number "123456789.123456789", number "5e-324", number "0.30000000000000004"])) ok
      [changeEvent "BOUND" 73 8 1 r#""dd3Bound":[123456789.12345679,5e-324,0.30000000000000004]"#],
    step 1 "RMPObject:bound"
      (physical 8 (boundNames.zip [number "4.9e-324", number "1.7976931348623157e308", number "9007199254740993"])) ok
      [changeEvent "BOUND" 73 8 2 r#""dd3Bound":[5e-324,1.7976931348623157e+308,9007199254740992]"#],
    step 1 "RMPObject:transform"
      (physical 8 (transformNames.zip
        [number "0.000001", number "1.5e-7", number "1e20", integer 0, integer 0, number "0.7071067811865476",
         number "0.7071067811865476", number "123456789012345680000", number "0.3333333333333333",
         number "2.2250738585072014e-308"])) ok
      [changeEvent "TRANSFORM" 73 8 3
        r#""dp3Position":[0.000001,1.5e-7,100000000000000000000],"dq4Rotation":[0,0,0.7071067811865476,0.7071067811865476],"dd3Scale":[123456789012345680000,0.3333333333333333,2.2250738585072014e-308]"#],
    -- Doubles for which the Grisu2 printer in contrib/grisu2 was seen to give a longer text that reads back as
    -- the same double: 751427.2072300001, 145087.67886000001, 580.7343386945211, 4188.8904505363525,
    -- 50795864152661504, 914438.3322300001.
    step 1 "RMPObject:bound"
      (physical 8 (boundNames.zip [number "751427.20723", number "145087.67886", number "580.734338694521"])) ok
      [changeEvent "BOUND" 73 8 4 r#""dd3Bound":[751427.20723,145087.67886,580.734338694521]"#],
    step 1 "RMPObject:bound"
      (physical 8 (boundNames.zip [number "4188.890450536353", number "50795864152661500", number "914438.33223"])) ok
      [changeEvent "BOUND" 73 8 5 r#""dd3Bound":[4188.890450536353,50795864152661500,914438.33223]"#],
    step 0 "RMPObject:update" (physical 8 []) (sets [[objectRow (physicalObject 70 1 8 6 32 numbersEdited 0)], []]) ]

/-! ## Expected texts of celestial and terrestrial objects, by hand -/

def object_head (parent_class parent_index self_class index counter flags : Nat) : String :=
  r#""ObjectHead":{"Parent":{"wClass":"# ++ toString parent_class ++ r#","twObjectIx":"# ++ toString parent_index ++
  r#"},"Self":{"wClass":"# ++ toString self_class ++ r#","twObjectIx":"# ++ toString index ++ r#"},"twEventIz":"# ++
  toString counter ++ r#","wFlags":"# ++ toString flags ++ "}"

def celestial_object (parent_class parent_index index counter flags : Nat) (fields : String) (children : Nat) : String :=
  "{" ++ object_head parent_class parent_index 71 index counter flags ++ "," ++ fields ++ r#","nChildren":"# ++
  toString children ++ "}"

def terrestrial_object (parent_index index counter flags : Nat) (fields : String) (children : Nat) : String :=
  "{" ++ object_head 71 parent_index 72 index counter flags ++ "," ++ fields ++ r#","nChildren":"# ++
  toString children ++ "}"

def opened_as (column : String) (index : Nat) : String :=
  r#"{"nResult":0,"aResultSet":[[{""# ++ column ++ "\":" ++ toString index ++ "}]]}"

def plain_resource : String := r#""Resource":{"qwResource":0,"sName":"","sReference":"""# ++ "}"

/-- No rotation and a scale of one. -/
def unturned : String := r#""dq4Rotation":[0,0,0,1],"dd3Scale":[1,1,1]"#

def no_properties : String := r#""fMass":0,"fGravity":0,"rgbColor":"000000""#

/-- A celestial object's fields in the order the stock text has them: the type, the name, the placement, the
rotation and scale, the bound, the resource, the properties. -/
def celestial_fields (type subtype : Nat) (name placement turn bound resource properties : String) : String :=
  r#""bType":"# ++ toString type ++ r#","bSubtype":"# ++ toString subtype ++ r#","bFiction":0,"wsName":""# ++ name ++
  "\"," ++ placement ++ "," ++ turn ++ r#","dd3Bound":["# ++ bound ++ "]," ++ resource ++ "," ++ properties

def at_origin : String := r#""dp3Position":[0,0,0]"#
def still : String := r#""dv3Precession":[0,0,0]"#

def system_bound : String := "7500000000000,7500000000000,7500000000000"

/-- Object 1 as opened and with each placement it is later given. -/
def system_fields (placement : String) : String :=
  celestial_fields 9 0 "Sol System" placement unturned system_bound plain_resource no_properties

def sun_fields : String :=
  celestial_fields 10 0 "Sun" (still ++ r#","fBrightness":1"#) unturned "696000000,696000000,696000000" plain_resource
    r#""fMass":1.989e+30,"fGravity":274,"fTemperature":5772"#

def earth_system_orbit : String :=
  r#""Orbit":{"dttxPeriod":31557600,"dttxOrigin":0,"dA":149598023000,"dB":149577000000,"d3Precession":[0,0,0],"dv3Axis":[0,0,1]}"#

def earth_system_fields (properties : String) : String :=
  celestial_fields 11 0 "Earth System" earth_system_orbit unturned "1000000000,1000000000,1000000000" plain_resource
    properties

/-- `celestial.md` 2.5: the vendor's example planet, canonical. -/
def earth_fields : String :=
  celestial_fields 12 0 "Earth" (still ++ r#","fBrightness":0,"fReflectivity":0.3"#) unturned "6371000,6371000,6371000"
    plain_resource r#""fMass":5.972e+24,"fGravity":9.81,"rgbColor":"2A5CAA""#

/-- Object 4 after its name, resource, bound, properties, rotation, scale and precession were each set. -/
def terra_fields : String :=
  r#""bType":12,"bSubtype":0,"bFiction":0,"wsName":"Terra","dv3Precession":[0,0,0.00001],"fBrightness":0.5,"fReflectivity":0.25,"dq4Rotation":[1,2,3,4],"dd3Scale":[2,-0.5,0],"dd3Bound":[6378137,6378137,6356752.3],"Resource":{"qwResource":7,"sName":"https://abc-cdn.rp1.com/sector/0/123/456/0123456789.json","sReference":"/objects/earth.glb"},"fMass":5.9722e+24,"fGravity":9.80665,"rgbColor":"FF0000""#

def ground_fields : String :=
  celestial_fields 20 0 "Ground" r#""dp3Position":[0,0,6371000]"# unturned "6371000,6371000,6371000" plain_resource
    no_properties

def moon_fields : String :=
  celestial_fields 14 0 "Moon" (still ++ r#","fBrightness":0,"fReflectivity":0.12"#) unturned "1737400,1737400,1737400"
    plain_resource r#""fMass":7.342e+22,"fGravity":1.62,"rgbColor":"AAAAAA""#

def rings_fields : String :=
  celestial_fields 16 1 "Rings" r#""Ring":{"dInner":70000000,"dOuter":140000000},"fReflectivity":0.5"# unturned
    "140000000,140000000,1000" plain_resource r#""fMass":0,"fGravity":0,"rgbColor":"CCCCCC""#

/-- An attachment point that spins: `sAttachment` stands where `Resource` would. -/
def station_fields : String :=
  celestial_fields 19 255 "Station" r#""Spin":{"dttxPeriod":86400,"dttxOrigin":0},"dp3Position":[1,2,3],"fBrightness":1"#
    unturned "100,100,100" r#""sAttachment":"/fabric/station.msf.json""# r#""fMass":0,"fGravity":0,"rgbColor":"FFFFFF""#

def small_moon_fields (name : String) : String :=
  celestial_fields 14 0 name still unturned "1000,1000,1000" plain_resource no_properties

def sirius_system_fields : String :=
  celestial_fields 9 0 "Sirius System" at_origin unturned "1000000000000,1000000000000,1000000000000" plain_resource
    no_properties

def sirius_fields : String :=
  celestial_fields 10 0 "Sirius" (still ++ r#","fBrightness":25.4"#) unturned "1190000000,1190000000,1190000000"
    plain_resource r#""fMass":4.018e+30,"fGravity":100,"fTemperature":9940"#

def vega_fields : String :=
  celestial_fields 10 0 r#"say \"hi\" O'Brien"# still unturned "1,1,1" plain_resource
    r#""fMass":0,"fGravity":0,"fTemperature":0"#

def terrestrial_fields (type : Nat) (name transform bound flags : String) : String :=
  r#""bType":"# ++ toString type ++ r#","bSubtype":0,"bFiction":0,"wsName":""# ++ name ++ "\"," ++ transform ++
  r#","dd3Bound":["# ++ bound ++ "]," ++ plain_resource ++ "," ++ flags

def no_flags : String := r#""bLockToGround":0,"bYouth":0,"bAdult":0,"bAvatar":0"#

def land_fields : String :=
  terrestrial_fields 3 "Land" r#""dp3Position":[10,20,30],"dq4Rotation":[0,0,0,1],"dd3Scale":[2,3,4]"# "100,100,10"
    r#""bLockToGround":1,"bYouth":0,"bAdult":1,"bAvatar":0"#

/-- `transform` is the one sent, or the one kept. -/
def parcel_fields (transform : String) : String := terrestrial_fields 11 "Parcel" transform "50,50,20" no_flags
def parcel_sent : String :=
  r#""dp3Position":[-5,0.5,1000],"dq4Rotation":[0,0,0.7071067811865476,0.7071067811865476],"dd3Scale":[-1,1,1]"#
def parcel_kept : String :=
  r#""dp3Position":[-5,0.5,1000],"dq4Rotation":[0,0,0,1],"dd3Scale":[1.0000000000000002,1.0000000000000002,1]"#

def offset_fields (transform : String) : String := terrestrial_fields 3 "Offset" transform "1,1,1" no_flags
def offset_sent : String := r#""dp3Position":[1,1,1],"dq4Rotation":[0,0,1,0],"dd3Scale":[5,5,5]"#
def offset_kept : String := r#""dp3Position":[7,8,9],"dq4Rotation":[0,0,0,1],"dd3Scale":[1,1,1]"#

def tilted_fields (transform : String) : String := terrestrial_fields 3 "Tilted" transform "1,1,1" no_flags
def tilted_sent : String := r#""dp3Position":[1,2,3],"dq4Rotation":[0.5,0.5,0.5,0.5],"dd3Scale":[1,2,3]"#
def tilted_kept : String :=
  r#""dp3Position":[1,2,3],"dq4Rotation":[0.7745966692414834,0.5163977794943222,0.2581988897471611,0.2581988897471611],"dd3Scale":[1,2,3]"#

def celestial_open_event (self_class self_index child counter : Nat) (fields : String) : String :=
  event "RMCOBJECT_OPEN" self_class self_index 71 child 1 counter "" fields

def celestial_close_event (self_class self_index child counter : Nat) : String :=
  event "RMCOBJECT_CLOSE" self_class self_index 71 child 2 counter "" ""

def terrestrial_open_event (self_index child counter : Nat) (fields : String) : String :=
  event "RMTOBJECT_OPEN" 71 self_index 72 child 1 counter "" fields

def terrestrial_close_event (self_index child counter : Nat) : String :=
  event "RMTOBJECT_CLOSE" 71 self_index 72 child 2 counter "" ""

/-- A row of a search: the ten columns every row has, then its own. -/
def search_row (parent_class parent_index index counter : Nat) (name : String) (type subtype : Nat) (rest : String) :
    String :=
  r#"{"ObjectHead_wClass_Parent":"# ++ toString parent_class ++ r#","ObjectHead_twParentIx":"# ++
  toString parent_index ++ r#","ObjectHead_wClass_Object":71,"ObjectHead_twObjectIx":"# ++ toString index ++
  r#","ObjectHead_wFlags":32,"ObjectHead_twEventIz":"# ++ toString counter ++ r#","Name_wsRMCObjectId":""# ++ name ++
  r#"","Type_bType":"# ++ toString type ++ r#","Type_bSubtype":"# ++ toString subtype ++ r#","Type_bFiction":0,"# ++
  rest ++ "}"

def found (factor : String) : String := r#""dFactor":"# ++ factor ++ r#","dDistance":-1"#
def above (number : Nat) : String := r#""nAncestor":"# ++ toString number

/-- Objects 1 and 3 as the ancestors of what a search finds, with the counters they have when it runs. -/
def system_above (number : Nat) : String := search_row 70 1 1 2 "Sol System" 9 0 (above number)
def earth_system_above (number : Nat) : String := search_row 71 1 3 6 "Earth System" 11 0 (above number)

/-! ## Requests for celestial and terrestrial objects -/

def integers (values : List Int) : List Json := values.map integer

def new_celestial (name : Json) (type subtype : Int) (reference : String)
    (position orbit_spin bound properties : List Json) : List (String × Json) :=
  [("Name_wsRMCObjectId", name), ("Type_bType", integer type), ("Type_bSubtype", integer subtype),
   ("Type_bFiction", integer 0), ("Owner_twRPersonaIx", integer 1), ("Resource_qwResource", integer 0),
   ("Resource_sName", text ""), ("Resource_sReference", text reference)] ++
  transformNames.zip (position ++ integers [0, 0, 0, 1, 1, 1, 1]) ++
  ["Orbit_Spin_dttxPeriod", "Orbit_Spin_dttxOrigin", "Orbit_Spin_dA", "Orbit_Spin_dB"].zip orbit_spin ++
  boundNames.zip bound ++ celestial_properties_names.zip properties

def nowhere : List Json := integers [0, 0, 0]
def no_orbit : List Json := integers [0, 0, 0, 0]
def dark : List Json := integers [0, 0, 0, -1, -1]

def system_request : List (String × Json) :=
  new_celestial (text "Sol System") 9 0 "" nowhere no_orbit (integers [7500000000000, 7500000000000, 7500000000000]) dark

def sun_request : List (String × Json) :=
  new_celestial (text "Sun") 10 0 "" nowhere no_orbit (integers [696000000, 696000000, 696000000])
    [number "1.989e30", integer 274, integer 5772, integer 1, integer (-1)]

def earth_system_request : List (String × Json) :=
  new_celestial (text "Earth System") 11 0 "" nowhere (integers [31557600, 0, 149598023000, 149577000000])
    (integers [1000000000, 1000000000, 1000000000]) (integers [0, 0, 0, 0, 0])

def earth_request : List (String × Json) :=
  new_celestial (text "Earth") 12 0 "" nowhere no_orbit (integers [6371000, 6371000, 6371000])
    [number "5.972e24", number "9.81", integer 2776234, integer 0, number "0.3"]

def ground_request : List (String × Json) :=
  new_celestial (text "Ground") 20 0 "" (integers [0, 0, 6371000]) no_orbit (integers [6371000, 6371000, 6371000]) dark

def moon_request : List (String × Json) :=
  new_celestial (text "Moon") 14 0 "" nowhere no_orbit (integers [1737400, 1737400, 1737400])
    [number "7.342e22", number "1.62", integer 11184810, integer 0, number "0.12"]

def rings_request : List (String × Json) :=
  new_celestial (text "Rings") 16 1 "" nowhere (integers [0, 0, 140000000, 70000000])
    (integers [140000000, 140000000, 1000]) [integer 0, integer 0, integer 13421772, integer (-1), number "0.5"]

def station_request : List (String × Json) :=
  new_celestial (text "Station") 19 255 "/fabric/station.msf.json" (integers [1, 2, 3]) (integers [86400, 0, 0, 0])
    (integers [100, 100, 100]) (integers [0, 0, 16777215, 1, -1])

def small_moon_request (name : String) : List (String × Json) :=
  new_celestial (text name) 14 0 "" nowhere no_orbit (integers [1000, 1000, 1000]) dark

def sirius_system_request : List (String × Json) :=
  new_celestial (text "Sirius System") 9 0 "" nowhere no_orbit
    (integers [1000000000000, 1000000000000, 1000000000000]) dark

def sirius_request : List (String × Json) :=
  new_celestial (text "Sirius") 10 0 "" nowhere no_orbit (integers [1190000000, 1190000000, 1190000000])
    [number "4.018e30", integer 100, integer 9940, number "25.4", integer (-1)]

def vega_request : List (String × Json) :=
  new_celestial (text "say \"hi\" O'Brien") 10 0 "" nowhere no_orbit (integers [1, 1, 1]) dark

def celestial (index : Int) (fields : List (String × Json)) : List (String × Json) :=
  ("twRMCObjectIx", integer index) :: fields
def close_celestial (closed delete_all : Int) : List (String × Json) :=
  [("twRMCObjectIx_Close", integer closed), ("bDeleteAll", integer delete_all)]
def close_terrestrial (closed delete_all : Int) : List (String × Json) :=
  [("twRMTObjectIx_Close", integer closed), ("bDeleteAll", integer delete_all)]
def celestial_named (name : Json) : List (String × Json) := [("Name_wsRMCObjectId", name)]
def owned (owner : Json) : List (String × Json) := [("Owner_twRPersonaIx", owner)]
def with_properties (values : List Json) : List (String × Json) := celestial_properties_names.zip values
def positioned (values : List Json) : List (String × Json) := position_names.zip values
def turned (values : List Json) : List (String × Json) := rotation_names.zip values
def scaled (values : List Json) : List (String × Json) := scale_names.zip values
def precessing (values : List Json) : List (String × Json) := precession_names.zip values
def spinning (period origin : Json) (position : List Json) : List (String × Json) :=
  [("Spin_dttxPeriod", period), ("Spin_dttxOrigin", origin)] ++ positioned position
def orbiting (period origin first second : Json) (precession axis : List Json) : List (String × Json) :=
  [("Orbit_dttxPeriod", period), ("Orbit_dttxOrigin", origin), ("Orbit_dA", first), ("Orbit_dB", second)] ++
  orbit_precession_names.zip precession ++ orbit_axis_names.zip axis
def ringed (inner outer : Json) : List (String × Json) := [("Ring_dInner", inner), ("Ring_dOuter", outer)]
def retyped (type subtype fiction : Int) : List (String × Json) :=
  [("Type_bType", integer type), ("Type_bSubtype", integer subtype), ("Type_bFiction", integer fiction)]
def searching (index : Json) (words : Json) : List (String × Json) :=
  [("twRMCObjectIx", index), ("dX", integer 0), ("dY", integer 0), ("dZ", integer 0), ("sText", words)]

def new_terrestrial (name : Json) (type : Int) (transform bound : List Json) (flags : List Int) (coordinate : Json)
    (coordinates : List Json) : List (String × Json) :=
  [("Name_wsRMTObjectId", name), ("Type_bType", integer type), ("Type_bSubtype", integer 0),
   ("Type_bFiction", integer 0), ("Owner_twRPersonaIx", integer 1), ("Resource_qwResource", integer 0),
   ("Resource_sName", text ""), ("Resource_sReference", text "")] ++
  transformNames.zip transform ++ boundNames.zip bound ++ terrestrial_properties_names.zip (integers flags) ++
  [("bCoord", coordinate)] ++ ["dA", "dB", "dC"].zip coordinates

def land_request : List (String × Json) :=
  new_terrestrial (text "Land") 3 (integers [10, 20, 30, 0, 0, 0, 1, 2, 3, 4]) (integers [100, 100, 10]) [1, 0, 1, 0]
    (integer 0) [.null, .null, .null]

def parcel_request : List (String × Json) :=
  new_terrestrial (text "Parcel") 11
    [integer (-5), number "0.5", integer 1000, integer 0, integer 0, number "0.7071067811865476",
     number "0.7071067811865476", integer (-1), integer 1, integer 1]
    (integers [50, 50, 20]) [0, 0, 0, 0] (integer 0) nowhere

def offset_request : List (String × Json) :=
  new_terrestrial (text "Offset") 3 (integers [1, 1, 1, 0, 0, 1, 0, 5, 5, 5]) (integers [1, 1, 1]) [0, 0, 0, 0]
    (integer 1) (integers [7, 8, 9])

def tilted_request : List (String × Json) :=
  new_terrestrial (text "Tilted") 3
    [integer 1, integer 2, integer 3, number "0.5", number "0.5", number "0.5", number "0.5", integer 1, integer 2,
     integer 3]
    (integers [1, 1, 1]) [0, 0, 0, 0] (integer 0) nowhere

/-- A terrestrial request with other coordinates. -/
def at_coordinates (kind : Json) (coordinates : List Json) : List (String × Json) :=
  replaced land_request ([("bCoord", kind)] ++ ["dA", "dB", "dC"].zip coordinates)

/-! ## The celestial script

The steps go on from the map the first script leaves: root 1 named `World` with its counter at 9, and physical
object 8 under it. Each expectation was worked by hand from `design/stock/celestial.md`, `root.md` and
`search.md`. The numbers a double or a single arithmetic gives (an orbit's third axis, a single's text, a
transform read back from a matrix) were worked apart from the model, in the machine's own IEEE arithmetic.

Celestial objects, by the index each is given: 1 `Sol System` under the root; 2 `Sun`, a star, and 3
`Earth System`, in orbit, under 1; 4 `Earth`, a planet, 6 `Moon`, 7 `Rings`, a ring, 8 `Station`, an attachment
point that spins, 9 `europa` and 10 `Io` under 3; 5 `Ground`, a surface, under 4; 11 `Sirius System` under the
root and 12 `Sirius` under it; 14 a star under the root, 13 having gone to an open that was refused. Terrestrial objects under 5: 1 `Land`, 2 `Parcel`,
3 `Offset`, 4 `Tilted`. -/

def rights : String := refusal "4" "Invalid rights"
def ring_only : String := refusal "21" "A ring's placement is set by set_RMCObject_Ring"
def precession_only : String := refusal "21" "A body's placement is set by set_RMCObject_Precession"

def celestial_script : List Step :=
  [ -- root.md 4.6, 6.4: a write needs an administrator.
    step 0 "RMRoot:rmcobject_open" (root system_request) (refusal "1" "twRPersonaIx is invalid"),
    step 2 "RMRoot:rmcobject_open" (root system_request) rights,
    -- root.md 6.4: the root's counter was 9. A negative brightness or reflectivity is not sent.
    step 1 "RMRoot:rmcobject_open" (root system_request) (opened_as "twRMCObjectIx" 1)
      [celestial_open_event 70 1 1 9 (system_fields at_origin)],
    -- celestial.md 4.16: each open advances its parent's counter. A star sends its temperature.
    step 1 "RMCObject:rmcobject_open" (celestial 1 sun_request) (opened_as "twRMCObjectIx" 2)
      [celestial_open_event 71 1 2 0 sun_fields],
    -- celestial.md 2.3: an orbit; its axis of 0 and 0 gives a third number of 1.
    step 1 "RMCObject:rmcobject_open" (celestial 1 earth_system_request) (opened_as "twRMCObjectIx" 3)
      [celestial_open_event 71 1 3 1 (earth_system_fields no_properties)],
    step 1 "RMCObject:rmcobject_open" (celestial 3 earth_request) (opened_as "twRMCObjectIx" 4)
      [celestial_open_event 71 3 4 0 earth_fields],
    -- celestial.md 2.5: the example planet, canonical.
    step 0 "RMCObject:update" (celestial 4 [])
      r#"{"nResult":0,"aResultSet":[[{"Object":"{\"ObjectHead\":{\"Parent\":{\"wClass\":71,\"twObjectIx\":3},\"Self\":{\"wClass\":71,\"twObjectIx\":4},\"twEventIz\":0,\"wFlags\":32},\"bType\":12,\"bSubtype\":0,\"bFiction\":0,\"wsName\":\"Earth\",\"dv3Precession\":[0,0,0],\"fBrightness\":0,\"fReflectivity\":0.3,\"dq4Rotation\":[0,0,0,1],\"dd3Scale\":[1,1,1],\"dd3Bound\":[6371000,6371000,6371000],\"Resource\":{\"qwResource\":0,\"sName\":\"\",\"sReference\":\"\"},\"fMass\":5.972e+24,\"fGravity\":9.81,\"rgbColor\":\"2A5CAA\",\"nChildren\":0}"}],[]]}"#,
    step 1 "RMCObject:rmcobject_open" (celestial 4 ground_request) (opened_as "twRMCObjectIx" 5)
      [celestial_open_event 71 4 5 0 ground_fields],
    step 1 "RMCObject:rmcobject_open" (celestial 3 moon_request) (opened_as "twRMCObjectIx" 6)
      [celestial_open_event 71 3 6 1 moon_fields],
    -- celestial.md 2.3: a ring sends its inner radius first, though it is stored second.
    step 1 "RMCObject:rmcobject_open" (celestial 3 rings_request) (opened_as "twRMCObjectIx" 7)
      [celestial_open_event 71 3 7 2 rings_fields],
    step 1 "RMCObject:rmcobject_open" (celestial 3 station_request) (opened_as "twRMCObjectIx" 8)
      [celestial_open_event 71 3 8 3 station_fields],
    step 1 "RMCObject:rmcobject_open" (celestial 3 (small_moon_request "europa")) (opened_as "twRMCObjectIx" 9)
      [celestial_open_event 71 3 9 4 (small_moon_fields "europa")],
    step 1 "RMCObject:rmcobject_open" (celestial 3 (small_moon_request "Io")) (opened_as "twRMCObjectIx" 10)
      [celestial_open_event 71 3 10 5 (small_moon_fields "Io")],
    step 1 "RMRoot:rmcobject_open" (root sirius_system_request) (opened_as "twRMCObjectIx" 11)
      [celestial_open_event 70 1 11 10 sirius_system_fields],
    step 1 "RMCObject:rmcobject_open" (celestial 11 sirius_request) (opened_as "twRMCObjectIx" 12)
      [celestial_open_event 71 11 12 0 sirius_fields],
    -- root.md 6.1: the root's second result set is its celestial children.
    step 0 "RMRoot:update" (root [])
      (sets [[objectRow (rootObject 11 "World")],
             [objectRow (celestial_object 70 1 1 2 16 (system_fields at_origin) 2),
              objectRow (celestial_object 70 1 11 1 16 sirius_system_fields 1)],
             [], [objectRow (physicalObject 70 1 8 6 16 numbersEdited 0)]]),
    -- celestial.md 4.2: the object, then its celestial children in rising index order.
    step 0 "RMCObject:update" (celestial 3 [])
      (sets [[objectRow (celestial_object 71 1 3 6 32 (earth_system_fields no_properties) 6)],
             [objectRow (celestial_object 71 3 4 1 16 earth_fields 1),
              objectRow (celestial_object 71 3 6 0 16 moon_fields 0),
              objectRow (celestial_object 71 3 7 0 16 rings_fields 0),
              objectRow (celestial_object 71 3 8 0 16 station_fields 0),
              objectRow (celestial_object 71 3 9 0 16 (small_moon_fields "europa") 0),
              objectRow (celestial_object 71 3 10 0 16 (small_moon_fields "Io") 0)]]),
    step 0 "subscribe" (subscription (integer 71) 12) ok
      [sets [[objectRow (celestial_object 71 11 12 0 32 sirius_fields 0)], []]],
    step 0 "subscribe" (subscription (integer 71) 99) (refusal "3" "CObject does not exist"),
    step 0 "RMCObject:update" (celestial 0 []) (refusal "2" "CObject is invalid"),
    step 0 "RMCObject:update" (celestial 99 []) (refusal "3" "CObject does not exist"),
    step 0 "RMCObject:update" [] noCall,
    -- celestial.md 0: no settings file names the folder.
    step 0 "RMCObject:info" [("sType", text "info"), ("twRMCObjectIx", integer 1)] r#"{"nResult":-2}"#,
    -- search.md 7: under object 1, a name that starts with the text in either case, a type above the object's
    -- and at most 18. `Sirius` and `Sirius System` are not under object 1, `Sol System` is the object itself and
    -- `Station` is a transport. Then the celestial objects above what was found.
    step 0 "RMCObject:search" (searching (integer 1) (text "s"))
      (sets [[search_row 71 1 2 0 "Sun" 10 0 (found "64")], [system_above 1]]),
    -- By rising type, then by name with no regard to case: `europa`, `Io`, `Moon`.
    step 0 "RMCObject:search" (searching (integer 1) (text "%"))
      (sets [[search_row 71 1 2 0 "Sun" 10 0 (found "64"), search_row 71 1 3 6 "Earth System" 11 0 (found "256"),
              search_row 71 3 4 1 "Earth" 12 0 (found "1024"), search_row 71 3 9 0 "europa" 14 0 (found "16384"),
              search_row 71 3 10 0 "Io" 14 0 (found "16384"), search_row 71 3 6 0 "Moon" 14 0 (found "16384"),
              search_row 71 3 7 0 "Rings" 16 1 (found "262144")],
             [system_above 1, system_above 1, earth_system_above 1, system_above 2, earth_system_above 1,
              system_above 2, earth_system_above 1, system_above 2, earth_system_above 1, system_above 2,
              earth_system_above 1, system_above 2]]),
    -- The spaces at the two ends go, and `_` is any one character.
    step 0 "RMCObject:search" (searching (integer 3) (text "  _o "))
      (sets [[search_row 71 3 10 0 "Io" 14 0 (found "16384"), search_row 71 3 6 0 "Moon" 14 0 (found "16384")],
             [earth_system_above 1, system_above 2, earth_system_above 1, system_above 2]]),
    -- A backslash takes the `%` after it as itself, and no name starts with one.
    step 0 "RMCObject:search" (searching (integer 1) (text "\\%")) (sets [[], []]),
    step 0 "RMCObject:search" (searching (integer 6) (text "%")) (sets [[], []]),
    step 0 "RMCObject:search" (searching (integer 1) (text "   ")) (sets [[], []]),
    step 0 "RMCObject:search" (searching (integer 1) .null) (sets [[], []]),
    step 0 "RMCObject:search" (searching (integer 99) (text "s")) (refusal "1" "twRMCObjectIx is invalid"),
    step 0 "RMCObject:search" (searching .null (text "s")) (refusal "1" "twRMCObjectIx is invalid"),
    step 0 "RMCObject:search" [("twRMCObjectIx", integer 1), ("sText", text "s")] noCall,
    -- celestial.md 3.2: the eight validators all run, in the order name, type, owner, resource, transform,
    -- orbit and spin, bound, properties.
    step 1 "RMRoot:rmcobject_open"
      (root (replaced system_request
        [("Name_wsRMCObjectId", .null), ("Type_bType", .null), ("Type_bSubtype", .null), ("Type_bFiction", integer 2),
         ("Owner_twRPersonaIx", .null), ("Resource_sName", .null), ("Transform_Scale_dY", .null),
         ("Orbit_Spin_dttxPeriod", .null), ("Orbit_Spin_dttxOrigin", .null), ("Orbit_Spin_dA", integer (-1)),
         ("Orbit_Spin_dB", .null), ("Bound_dZ", integer (-1)), ("Properties_fMass", integer (-1)),
         ("Properties_fGravity", .null), ("Properties_fColor", integer (-1)), ("Properties_fBrightness", .null),
         ("Properties_fReflectivity", .null)]))
      (failures [("21", "Name_wsRMCObjectId is NULL"), ("21", "Type_bType is NULL"), ("21", "Type_bSubtype is NULL"),
                 ("21", "Type_bFiction is invalid"), ("21", "Owner_twRPersonaIx is NULL"),
                 ("21", "Resource_sName is NULL"), ("21", "Transform_Scale_dY is NULL or NaN"),
                 ("21", "Orbit_Spin_dttxPeriod is NULL"), ("21", "Orbit_Spin_dttxOrigin is NULL"),
                 ("21", "Orbit_Spin_dA is invalid"), ("21", "Orbit_Spin_dB is NULL or NaN"),
                 ("21", "Bound_dZ is invalid"), ("21", "Properties_fMass is invalid"),
                 ("21", "Properties_fGravity is NULL or NaN"), ("21", "Properties_fColor is invalid"),
                 ("21", "Properties_fBrightness is NULL or NaN"), ("21", "Properties_fReflectivity is NULL or NaN")]),
    -- An origin lies from 0 to the size of the period.
    step 1 "RMRoot:rmcobject_open"
      (root (replaced system_request
        [("Type_bFiction", .null), ("Owner_twRPersonaIx", integer 0), ("Orbit_Spin_dttxPeriod", integer 10),
         ("Orbit_Spin_dttxOrigin", integer 11), ("Orbit_Spin_dA", .null), ("Orbit_Spin_dB", integer (-1)),
         ("Properties_fMass", .null), ("Properties_fGravity", integer (-1)), ("Properties_fColor", .null)]))
      (failures [("21", "Type_bFiction is NULL"), ("21", "Owner_twRPersonaIx is invalid"),
                 ("21", "Orbit_Spin_dttxOrigin is invalid"), ("21", "Orbit_Spin_dA is NULL or NaN"),
                 ("21", "Orbit_Spin_dB is invalid"), ("21", "Properties_fMass is NULL or NaN"),
                 ("21", "Properties_fGravity is invalid"), ("21", "Properties_fColor is NULL or NaN")]),
    -- celestial.md 3.2.8: the placement a new object's type allows, checked when nothing else failed.
    step 1 "RMRoot:rmcobject_open"
      (root (new_celestial (text "x") 16 1 "" (integers [1, 0, 0]) (integers [0, 0, 2, 1]) (integers [1, 1, 1]) dark))
      (refusal "21" "A ring has no orbit, spin or position"),
    step 1 "RMRoot:rmcobject_open"
      (root (new_celestial (text "x") 16 1 "" nowhere (integers [0, 0, 1, 1]) (integers [1, 1, 1]) dark))
      (refusal "21" "A ring needs 0 < Orbit_Spin_dB < Orbit_Spin_dA"),
    step 1 "RMRoot:rmcobject_open"
      (root (new_celestial (text "x") 12 0 "" nowhere (integers [5, 0, 0, 0]) (integers [1, 1, 1]) dark))
      (refusal "21" "A body has no orbit or spin"),
    -- The axis is tested as the two singles kept: 0.6 and 0.8 as singles reach past the unit circle.
    step 1 "RMRoot:rmcobject_open"
      (root (new_celestial (text "x") 9 0 "" nowhere (integers [5, 0, 2, 1]) (integers [1, 1, 1])
        [integer 0, integer 0, integer 0, number "0.6", number "0.8"]))
      (refusal "21" "An orbit's axis (Properties_fBrightness, Properties_fReflectivity) is invalid"),
    step 1 "RMRoot:rmcobject_open"
      (root (new_celestial (text "x") 9 0 "" nowhere (integers [5, 0, 2, 0]) (integers [1, 1, 1]) dark))
      (refusal "21" "An orbit needs Orbit_Spin_dA and Orbit_Spin_dB, a spin neither"),
    step 1 "RMRoot:rmcobject_open"
      (root (new_celestial (text "x") 9 0 "" nowhere (integers [0, 0, 2, 0]) (integers [1, 1, 1]) dark))
      (refusal "21" "A position has no Orbit_Spin_dA or Orbit_Spin_dB"),
    step 1 "RMRoot:rmcobject_open"
      (root (new_celestial .null 16 1 "" (integers [1, 0, 0]) (integers [0, 0, 2, 1]) (integers [1, 1, 1]) dark))
      (refusal "21" "Name_wsRMCObjectId is NULL"),
    -- root.md 0.3: a number too large for a single makes no answer but -1, and so does a member left out.
    step 1 "RMRoot:rmcobject_open" (root (replaced system_request [("Properties_fMass", number "1e39")])) noCall,
    step 1 "RMRoot:rmcobject_open" (root (system_request.filter (·.1 != "Orbit_Spin_dB"))) noCall,
    -- celestial.md 2.2: the colour is put in a 32-bit integer to be written, and this one does not fit. Measured:
    -- the row is made before the text is, so the refusal has used index 13.
    step 1 "RMRoot:rmcobject_open" (root (replaced system_request [("Properties_fColor", integer 3000000000)])) noCall,
    -- celestial.md 1.3: the three rules that tie a new object's type to a celestial parent's.
    step 1 "RMCObject:rmcobject_open" (celestial 5 (small_moon_request "x"))
      (refusal "21" "A surface can't have celestial children"),
    step 1 "RMCObject:rmcobject_open" (celestial 3 sun_request)
      (refusal "21" "Type_bType must be greater than or equal to its parent's Type_bType"),
    step 1 "RMCObject:rmcobject_open" (celestial 4 earth_request)
      (refusal "21" "Type_bSubtype must be greater than its parent's Type_bType"),
    step 1 "RMCObject:rmcobject_open"
      (celestial 5 (replaced (small_moon_request "x") [("Name_wsRMCObjectId", .null), ("Owner_twRPersonaIx", .null)]))
      (failures [("21", "Name_wsRMCObjectId is NULL"), ("21", "A surface can't have celestial children"),
                 ("21", "Owner_twRPersonaIx is NULL")]),
    step 0 "RMCObject:rmcobject_open" (celestial 3 (small_moon_request "x")) (refusal "1" "twRPersonaIx is invalid"),
    step 2 "RMCObject:rmcobject_open" (celestial 3 (small_moon_request "x")) rights,
    step 1 "RMCObject:rmcobject_open" (celestial 0 (small_moon_request "x")) (refusal "2" "twRMCObjectIx is invalid"),
    step 1 "RMCObject:rmcobject_open" (celestial 99 (small_moon_request "x")) (refusal "3" "twRMCObjectIx is unknown"),
    -- celestial.md 4.4: object 4's counter was 1.
    step 1 "RMCObject:name" (celestial 4 (celestial_named (text "Terra"))) ok
      [changeEvent "NAME" 71 4 1 r#""wsName":"Terra""#],
    step 1 "RMCObject:name" (celestial 4 (celestial_named .null)) (refusal "21" "Name_wsRMCObjectId is NULL"),
    step 2 "RMCObject:name" (celestial 4 (celestial_named (text "x"))) rights,
    step 0 "RMCObject:name" (celestial 4 (celestial_named (text "x"))) (refusal "1" "twRPersonaIx is invalid"),
    step 1 "RMCObject:name" (celestial 99 (celestial_named (text "x"))) (refusal "3" "twRMCObjectIx is unknown"),
    step 1 "RMCObject:name" (celestial 0 (celestial_named (text "x"))) (refusal "2" "twRMCObjectIx is invalid"),
    step 1 "RMCObject:name" (celestial 4 (celestial_named (text (String.ofList (List.replicate 49 'n'))))) noCall,
    -- An empty name is a name.
    step 1 "RMCObject:name" (celestial 6 (celestial_named (text ""))) ok [changeEvent "NAME" 71 6 0 r#""wsName":"""#],
    -- celestial.md 4.5, intended: no event, and the counter stays.
    step 1 "RMCObject:owner" (celestial 4 (owned (integer 7))) ok,
    step 1 "RMCObject:owner" (celestial 4 (owned .null)) (refusal "21" "Owner_twRPersonaIx is NULL"),
    step 1 "RMCObject:owner" (celestial 4 (owned (integer 0))) (refusal "21" "Owner_twRPersonaIx is invalid"),
    step 2 "RMCObject:owner" (celestial 4 (owned (integer 7))) rights,
    -- celestial.md 4.6: the counter was 2, so the owner change did not move it.
    step 1 "RMCObject:resource"
      (celestial 4 (resourced (integer 7) (text "~abc:0123456789") (text "/objects/earth.glb"))) ok
      [changeEvent "RESOURCE" 71 4 2
        r#""Resource":{"qwResource":7,"sName":"https://abc-cdn.rp1.com/sector/0/123/456/0123456789.json","sReference":"/objects/earth.glb"}"#],
    step 1 "RMCObject:resource" (celestial 8 (resourced (integer 0) (text "") (text "/fabric/new.msf.json"))) ok
      [changeEvent "RESOURCE" 71 8 0 r#""sAttachment":"/fabric/new.msf.json""#],
    step 1 "RMCObject:resource" (celestial 4 (resourced .null .null .null))
      (failures [("21", "Resource_qwResource is NULL"), ("21", "Resource_sName is NULL"),
                 ("21", "Resource_sReference is NULL")]),
    step 2 "RMCObject:resource" (celestial 4 (resourced (integer 0) (text "") (text ""))) rights,
    -- celestial.md 4.7.
    step 1 "RMCObject:bound" (celestial 4 (boundNames.zip [integer 6378137, integer 6378137, number "6356752.3"])) ok
      [changeEvent "BOUND" 71 4 3 r#""dd3Bound":[6378137,6378137,6356752.3]"#],
    step 1 "RMCObject:bound" (celestial 4 (boundNames.zip [integer (-1), .null, integer 0]))
      (failures [("21", "Bound_dX is invalid"), ("21", "Bound_dY is NULL or NaN")]),
    step 2 "RMCObject:bound" (celestial 4 (boundNames.zip (integers [1, 1, 1]))) rights,
    -- celestial.md 4.8: the mass, the gravity and the colour, then the whole placement.
    step 1 "RMCObject:properties"
      (celestial 4 (with_properties [number "5.9722e24", number "9.80665", integer 16711680, number "0.5", number "0.25"]))
      ok
      [changeEvent "PROPERTIES" 71 4 4
        r#""fMass":5.9722e+24,"fGravity":9.80665,"rgbColor":"FF0000","dv3Precession":[0,0,0],"fBrightness":0.5,"fReflectivity":0.25"#],
    -- A star's temperature is sent as a whole number: the single nearest 5772.4 is 5772.39990234375.
    step 1 "RMCObject:properties"
      (celestial 2 (with_properties [number "1.989e30", integer 274, number "5772.4", integer 1, integer (-1)])) ok
      [changeEvent "PROPERTIES" 71 2 0
        r#""fMass":1.989e+30,"fGravity":274,"fTemperature":5772,"dv3Precession":[0,0,0],"fBrightness":1"#],
    -- An object in orbit keeps its axis: the brightness and the reflectivity sent are dropped.
    step 1 "RMCObject:properties"
      (celestial 3 (with_properties [integer 1, integer 2, integer 255, number "0.9", number "0.9"])) ok
      [changeEvent "PROPERTIES" 71 3 6 (r#""fMass":1,"fGravity":2,"rgbColor":"0000FF","# ++ earth_system_orbit)],
    -- root.md 3.3: singles. A third is sent with eight digits; 16777217 is the single 16777216; the single
    -- nearest 0.123456789 is sent with eight digits.
    step 1 "RMCObject:properties"
      (celestial 6 (with_properties
        [number "0.1", number "0.3333333333333333", integer 16777215, integer 16777217, number "0.123456789"])) ok
      [changeEvent "PROPERTIES" 71 6 1
        r#""fMass":0.1,"fGravity":0.33333334,"rgbColor":"FFFFFF","dv3Precession":[0,0,0],"fBrightness":16777216,"fReflectivity":0.12345679"#],
    step 1 "RMCObject:properties"
      (celestial 4 (with_properties [integer (-1), .null, integer (-1), .null, .null]))
      (failures [("21", "Properties_fMass is invalid"), ("21", "Properties_fGravity is NULL or NaN"),
                 ("21", "Properties_fColor is invalid"), ("21", "Properties_fBrightness is NULL or NaN"),
                 ("21", "Properties_fReflectivity is NULL or NaN")]),
    step 2 "RMCObject:properties" (celestial 4 (with_properties (integers [0, 0, 0, 0, 0]))) rights,
    step 1 "RMCObject:properties"
      (celestial 4 (with_properties [number "1e39", integer 0, integer 0, integer 0, integer 0])) noCall,
    step 1 "RMCObject:properties" (celestial 4 (with_properties (integers [0, 0, 3000000000, 0, 0]))) noCall,
    -- celestial.md 4.14: any four numbers.
    step 1 "RMCObject:rotation"
      (celestial 4 (turned [integer 0, integer 0, number "0.7071067811865476", number "0.7071067811865476"])) ok
      [changeEvent "ROTATION" 71 4 5 r#""dq4Rotation":[0,0,0.7071067811865476,0.7071067811865476]"#],
    step 1 "RMCObject:rotation" (celestial 4 (turned (integers [1, 2, 3, 4]))) ok
      [changeEvent "ROTATION" 71 4 6 r#""dq4Rotation":[1,2,3,4]"#],
    step 1 "RMCObject:rotation" (celestial 4 (turned [integer 0, integer 0, integer 0, .null]))
      (refusal "21" "Transform_Rotation_dW is NULL or NaN"),
    step 2 "RMCObject:rotation" (celestial 4 (turned (integers [0, 0, 0, 1]))) rights,
    -- celestial.md 4.15: any three numbers.
    step 1 "RMCObject:scale" (celestial 4 (scaled [integer 2, number "-0.5", integer 0])) ok
      [changeEvent "SCALE" 71 4 7 r#""dd3Scale":[2,-0.5,0]"#],
    step 1 "RMCObject:scale" (celestial 4 (scaled [.null, integer 1, .null]))
      (failures [("21", "Transform_Scale_dX is NULL or NaN"), ("21", "Transform_Scale_dZ is NULL or NaN")]),
    step 2 "RMCObject:scale" (celestial 4 (scaled (integers [1, 1, 1]))) rights,
    -- celestial.md 4.9: object 1 is no body, so it has a position. Its counter was 2.
    step 1 "RMCObject:position" (celestial 1 (positioned [number "1.5", integer (-2), number "1e21"])) ok
      [changeEvent "POSITION" 71 1 2 r#""dp3Position":[1.5,-2,1e+21]"#],
    step 1 "RMCObject:position" (celestial 7 (positioned nowhere)) ring_only,
    step 1 "RMCObject:position" (celestial 4 (positioned [.null, integer 0, integer 0]))
      (failures [("21", "A body's placement is set by set_RMCObject_Precession"),
                 ("21", "Transform_Position_dX is NULL or NaN")]),
    step 1 "RMCObject:position" (celestial 1 (positioned [integer 0, .null, integer 0]))
      (refusal "21" "Transform_Position_dY is NULL or NaN"),
    step 2 "RMCObject:position" (celestial 1 (positioned nowhere)) rights,
    -- celestial.md 4.10: a negative period turns the other way, and the origin may be as large as its size.
    step 1 "RMCObject:spin" (celestial 1 (spinning (integer (-86400)) (integer 86400) (integers [1, 2, 3]))) ok
      [changeEvent "SPIN" 71 1 3 r#""Spin":{"dttxPeriod":-86400,"dttxOrigin":86400},"dp3Position":[1,2,3]"#],
    step 1 "RMCObject:spin" (celestial 7 (spinning (integer 1) (integer 0) nowhere)) ring_only,
    step 1 "RMCObject:spin" (celestial 2 (spinning (integer 1) (integer 0) nowhere)) precession_only,
    step 1 "RMCObject:spin" (celestial 1 (spinning .null .null [.null, integer 0, integer 0]))
      (failures [("21", "Spin_dttxPeriod is NULL"), ("21", "Spin_dttxOrigin is NULL"),
                 ("21", "Transform_Position_dX is NULL or NaN")]),
    step 1 "RMCObject:spin" (celestial 1 (spinning (integer 0) (integer 5) nowhere))
      (failures [("21", "Spin_dttxPeriod is invalid"), ("21", "Spin_dttxOrigin is invalid")]),
    step 1 "RMCObject:spin" (celestial 1 (spinning (integer 10) (integer 11) nowhere))
      (refusal "21" "Spin_dttxOrigin is invalid"),
    step 1 "RMCObject:spin" (celestial 1 (spinning (integer 10) (integer (-1)) nowhere))
      (refusal "21" "Spin_dttxOrigin is invalid"),
    step 2 "RMCObject:spin" (celestial 1 (spinning (integer 1) (integer 0) nowhere)) rights,
    -- celestial.md 4.11, 2.3: the axis is kept as two singles and sent as the doubles they widen to; the third
    -- number is the root of 1 less their squares.
    step 1 "RMCObject:orbit"
      (celestial 1 (orbiting (integer 1000) (integer 500) (integer 2) (number "1.5")
        [number "0.001", integer 0, number "-0.001"] [number "0.1", number "0.2"])) ok
      [changeEvent "ORBIT" 71 1 4
        r#""Orbit":{"dttxPeriod":1000,"dttxOrigin":500,"dA":2,"dB":1.5,"d3Precession":[0.001,0,-0.001],"dv3Axis":[0.10000000149011612,0.20000000298023224,0.974679433716483]}"#],
    step 0 "RMCObject:update" (celestial 1 [])
      (sets [[objectRow (celestial_object 70 1 1 5 32
               (system_fields r#""Orbit":{"dttxPeriod":1000,"dttxOrigin":500,"dA":2,"dB":1.5,"d3Precession":[0.001,0,-0.001],"dv3Axis":[0.10000000149011612,0.20000000298023224,0.974679433716483]}"#) 2)],
             [objectRow (celestial_object 71 1 2 1 16 sun_fields 0),
              objectRow (celestial_object 71 1 3 7 16
                (earth_system_fields r#""fMass":1,"fGravity":2,"rgbColor":"0000FF""#) 6)]]),
    -- celestial.md 4.10: the axis is no brightness, so both go to 0 when the orbit goes, and 0 is sent.
    step 1 "RMCObject:spin" (celestial 1 (spinning (integer 64) (integer 0) nowhere)) ok
      [changeEvent "SPIN" 71 1 5
        r#""Spin":{"dttxPeriod":64,"dttxOrigin":0},"dp3Position":[0,0,0],"fBrightness":0,"fReflectivity":0"#],
    step 1 "RMCObject:orbit"
      (celestial 1 (orbiting (integer (-1000)) (integer 0) (integer 3) (integer 3) nowhere (integers [1, 0]))) ok
      [changeEvent "ORBIT" 71 1 6
        r#""Orbit":{"dttxPeriod":-1000,"dttxOrigin":0,"dA":3,"dB":3,"d3Precession":[0,0,0],"dv3Axis":[1,0,0]}"#],
    -- The axis is tested as the two doubles sent: 0.36 and 0.64 add to 1 exactly in doubles. As singles their
    -- squares pass 1, so the third number is the root of 0.
    step 1 "RMCObject:orbit"
      (celestial 1 (orbiting (integer 7) (integer 7) (integer 3) (integer 3) nowhere [number "0.6", number "0.8"])) ok
      [changeEvent "ORBIT" 71 1 7
        r#""Orbit":{"dttxPeriod":7,"dttxOrigin":7,"dA":3,"dB":3,"d3Precession":[0,0,0],"dv3Axis":[0.6000000238418579,0.800000011920929,0]}"#],
    step 1 "RMCObject:position" (celestial 1 (positioned (integers [4, 5, 6]))) ok
      [changeEvent "POSITION" 71 1 8 r#""dp3Position":[4,5,6],"fBrightness":0,"fReflectivity":0"#],
    step 1 "RMCObject:orbit"
      (celestial 7 (orbiting (integer 1) (integer 0) (integer 1) (integer 1) nowhere [integer 2, integer 2])) ring_only,
    step 1 "RMCObject:orbit"
      (celestial 4 (orbiting (integer 1) (integer 0) (integer 1) (integer 1) nowhere (integers [0, 0]))) precession_only,
    step 1 "RMCObject:orbit"
      (celestial 1 (orbiting .null .null .null .null [integer 0, .null, integer 0] [.null, integer 0]))
      (failures [("21", "Orbit_dttxPeriod is NULL"), ("21", "Orbit_dttxOrigin is NULL"),
                 ("21", "Orbit_dA is NULL or NaN"), ("21", "Orbit_dB is NULL or NaN"),
                 ("21", "Orbit_Precession_dY is NULL or NaN"), ("21", "Orbit_Axis_dX is NULL or NaN")]),
    step 1 "RMCObject:orbit"
      (celestial 1 (orbiting (integer 0) (integer 1) (integer 0) (integer (-1)) nowhere (integers [0, 0])))
      (failures [("21", "Orbit_dttxPeriod is invalid"), ("21", "Orbit_dttxOrigin is invalid"),
                 ("21", "Orbit_dA is invalid"), ("21", "Orbit_dB is invalid")]),
    step 1 "RMCObject:orbit"
      (celestial 1 (orbiting (integer 1) (integer 0) (integer 1) (integer 1) nowhere [number "0.8", number "0.7"]))
      (refusal "21" "Orbit_Axis is invalid"),
    step 2 "RMCObject:orbit"
      (celestial 1 (orbiting (integer 1) (integer 0) (integer 1) (integer 1) nowhere (integers [0, 0]))) rights,
    -- celestial.md 4.12: a body's three numbers are its precession. Object 4's counter was 8.
    step 1 "RMCObject:precession" (celestial 4 (precessing [integer 0, integer 0, number "0.00001"])) ok
      [changeEvent "PRECESSION" 71 4 8 r#""dv3Precession":[0,0,0.00001],"fBrightness":0.5,"fReflectivity":0.25"#],
    step 1 "RMCObject:precession" (celestial 7 (precessing nowhere)) ring_only,
    step 1 "RMCObject:precession" (celestial 1 (precessing nowhere)) (refusal "21" "The object isn't a body"),
    step 1 "RMCObject:precession" (celestial 4 (precessing [integer 0, integer 0, .null]))
      (refusal "21" "Precession_dZ is NULL or NaN"),
    step 2 "RMCObject:precession" (celestial 4 (precessing nowhere)) rights,
    -- celestial.md 4.13.
    step 1 "RMCObject:ring" (celestial 7 (ringed (integer 80000000) (integer 150000000))) ok
      [changeEvent "RING" 71 7 0 r#""Ring":{"dInner":80000000,"dOuter":150000000},"fReflectivity":0.5"#],
    step 1 "RMCObject:ring" (celestial 4 (ringed (integer 1) (integer 2))) (refusal "21" "The object isn't a ring"),
    step 1 "RMCObject:ring" (celestial 7 (ringed .null .null))
      (failures [("21", "Ring_dInner is NULL or NaN"), ("21", "Ring_dOuter is NULL or NaN")]),
    step 1 "RMCObject:ring" (celestial 7 (ringed (integer 0) (integer 5))) (refusal "21" "Ring_dInner is invalid"),
    step 1 "RMCObject:ring" (celestial 7 (ringed (integer 5) (integer 5))) (refusal "21" "Ring_dOuter is invalid"),
    step 2 "RMCObject:ring" (celestial 7 (ringed (integer 1) (integer 2))) rights,
    -- celestial.md 4.17: a type is never changed, whatever is sent.
    step 1 "RMCObject:type" (celestial 4 (retyped 12 0 0)) (refusal "21" "A celestial object's type can't be changed"),
    step 2 "RMCObject:type" (celestial 4 (retyped 12 0 0)) rights,
    step 1 "RMCObject:type" (celestial 99 (retyped 12 0 0)) (refusal "3" "twRMCObjectIx is unknown"),
    step 1 "RMCObject:type" (celestial 4 (retyped 256 0 0)) noCall,
    step 0 "RMCObject:update" (celestial 4 [])
      (sets [[objectRow (celestial_object 71 3 4 9 32 terra_fields 1)],
             [objectRow (celestial_object 71 4 5 0 16 ground_fields 0)]]),
    -- celestial.md 4.16, root.md 5.5: a terrestrial object under a surface. The event carries the transform
    -- sent; the coordinates are read by nothing when the kind is 0.
    step 1 "RMCObject:rmtobject_open" (celestial 5 land_request) (opened_as "twRMTObjectIx" 1)
      [terrestrial_open_event 5 1 0 land_fields],
    step 1 "RMCObject:rmtobject_open" (celestial 5 parcel_request) (opened_as "twRMTObjectIx" 2)
      [terrestrial_open_event 5 2 1 (parcel_fields parcel_sent)],
    -- Cartesian coordinates: the transform sent is in the event and nowhere else.
    step 1 "RMCObject:rmtobject_open" (celestial 5 offset_request) (opened_as "twRMTObjectIx" 3)
      [terrestrial_open_event 5 3 2 (offset_fields offset_sent)],
    step 1 "RMCObject:rmtobject_open" (celestial 5 tilted_request) (opened_as "twRMTObjectIx" 4)
      [terrestrial_open_event 5 4 3 (tilted_fields tilted_sent)],
    -- celestial.md 4.2: a surface lists its terrestrial children. root.md 5.5: each keeps the transform read
    -- back from its matrix: a negative scale comes back positive, and a scale that is not even bends the rotation.
    step 0 "RMCObject:update" (celestial 5 [])
      (sets [[objectRow (celestial_object 71 4 5 4 32 ground_fields 4)],
             [objectRow (terrestrial_object 5 1 0 16 land_fields 0),
              objectRow (terrestrial_object 5 2 0 16 (parcel_fields parcel_kept) 0),
              objectRow (terrestrial_object 5 3 0 16 (offset_fields offset_kept) 0),
              objectRow (terrestrial_object 5 4 0 16 (tilted_fields tilted_kept) 0)]]),
    -- A surface as a child: its count is of terrestrial children too.
    step 0 "RMCObject:update" (celestial 4 [])
      (sets [[objectRow (celestial_object 71 3 4 9 32 terra_fields 1)],
             [objectRow (celestial_object 71 4 5 4 16 ground_fields 4)]]),
    step 1 "RMCObject:rmtobject_open" (celestial 4 land_request)
      (refusal "21" "Parent's Type_bType must be equal to SURFACE when its parent's class is RMCOBJECT"),
    -- root.md 5.2: name, type, owner, resource, bound, properties, then the coordinate kind's own validator.
    step 1 "RMCObject:rmtobject_open"
      (celestial 5 (replaced land_request
        [("Name_wsRMTObjectId", .null), ("Type_bType", .null), ("Type_bSubtype", .null), ("Type_bFiction", integer 2),
         ("Owner_twRPersonaIx", integer 0), ("Resource_sReference", .null), ("Bound_dX", integer (-1)),
         ("Properties_bLockToGround", .null), ("Properties_bYouth", integer 2), ("Properties_bAdult", .null),
         ("Properties_bAvatar", integer 2), ("Transform_Position_dX", .null)]))
      (failures [("21", "Name_wsRMTObjectId is NULL"), ("21", "Type_bType is NULL"), ("21", "Type_bSubtype is NULL"),
                 ("21", "Type_bFiction is invalid"), ("21", "Owner_twRPersonaIx is invalid"),
                 ("21", "Resource_sReference is NULL"), ("21", "Bound_dX is invalid"),
                 ("21", "Properties_bLockToGround is NULL"), ("21", "Properties_bYouth is invalid"),
                 ("21", "Properties_bAdult is NULL"), ("21", "Properties_bAvatar is invalid"),
                 ("21", "Transform_Position_dX is NULL or NaN")]),
    step 1 "RMCObject:rmtobject_open" (celestial 5 (at_coordinates (integer 1) [.null, integer 0, .null]))
      (failures [("21", "dX is NULL or NaN"), ("21", "dZ is NULL or NaN")]),
    step 1 "RMCObject:rmtobject_open" (celestial 5 (at_coordinates (integer 2) [integer 181, .null, integer 0]))
      (failures [("21", "dTheta is invalid"), ("21", "dY is NULL or NaN"), ("21", "dRadius is invalid")]),
    step 1 "RMCObject:rmtobject_open" (celestial 5 (at_coordinates (integer 2) [.null, integer 0, .null]))
      (failures [("21", "dTheta is NULL or NaN"), ("21", "dRadius is NULL or NaN")]),
    step 1 "RMCObject:rmtobject_open" (celestial 5 (at_coordinates (integer 3) [integer (-181), number "180.5", .null]))
      (failures [("21", "dLatitude is invalid"), ("21", "dLongitude is invalid"), ("21", "dRadius is NULL or NaN")]),
    step 1 "RMCObject:rmtobject_open" (celestial 5 (at_coordinates (integer 3) [.null, .null, integer 0]))
      (failures [("21", "dLatitude is NULL or NaN"), ("21", "dLongitude is NULL or NaN"),
                 ("21", "dRadius is invalid")]),
    step 1 "RMCObject:rmtobject_open" (celestial 5 (at_coordinates (integer 4) nowhere)) (refusal "99" "bCoord is invalid"),
    step 1 "RMCObject:rmtobject_open" (celestial 5 (at_coordinates .null nowhere)) (refusal "99" "bCoord is invalid"),
    -- With coordinates nothing checks the transform, and the row cannot hold one that is NULL.
    step 1 "RMCObject:rmtobject_open"
      (celestial 5 (replaced (at_coordinates (integer 1) nowhere) [("Transform_Scale_dX", .null)])) noCall,
    step 2 "RMCObject:rmtobject_open" (celestial 5 land_request) rights,
    step 1 "RMCObject:rmtobject_open" (celestial 99 land_request) (refusal "3" "twRMCObjectIx is unknown"),
    -- physical.md 6.9: a physical object goes under a terrestrial object that is a parcel, and no other.
    step 1 "RMPObject:parent" (physical 8 (parent 72 1))
      (refusal "21" "Parent's Type_bType must be equal to PARCEL when its parent's class is RMTOBJECT"),
    step 1 "RMPObject:parent" (physical 8 (parent 72 99)) (refusal "99" "twObjectIx is invalid"),
    step 1 "RMPObject:parent" (physical 8 (parent 72 2)) ok [closeEvent 70 1 8 11, openEvent 72 2 8 0 numbersEdited],
    step 0 "RMCObject:update" (celestial 5 [])
      (sets [[objectRow (celestial_object 71 4 5 4 32 ground_fields 4)],
             [objectRow (terrestrial_object 5 1 0 16 land_fields 0),
              objectRow (terrestrial_object 5 2 1 16 (parcel_fields parcel_kept) 1),
              objectRow (terrestrial_object 5 3 0 16 (offset_fields offset_kept) 0),
              objectRow (terrestrial_object 5 4 0 16 (tilted_fields tilted_kept) 0)]]),
    -- celestial.md 4.16: a terrestrial object that holds a physical object is not empty.
    step 1 "RMCObject:rmtobject_close" (celestial 5 (close_terrestrial 2 0)) (refusal "6" "twRMTObjectIx_Close is not empty"),
    step 1 "RMCObject:rmtobject_close" (celestial 5 (close_terrestrial 0 1)) (refusal "5" "twRMTObjectIx_Close is invalid"),
    step 1 "RMCObject:rmtobject_close" (celestial 5 (close_terrestrial 99 1)) (refusal "-1" "Failed to delete RMTObject"),
    step 2 "RMCObject:rmtobject_close" (celestial 5 (close_terrestrial 2 1)) rights,
    -- The physical object under it goes with it, with no event of its own.
    step 1 "RMCObject:rmtobject_close" (celestial 5 (close_terrestrial 2 1)) ok [terrestrial_close_event 5 2 4],
    step 0 "RMPObject:update" (physical 8 []) (refusal "3" "PObject does not exist"),
    -- celestial.md 8 item 6: a close through an object that is no surface and not the parent; the event is on
    -- the object named, whose counter was 9.
    step 1 "RMCObject:rmtobject_close" (celestial 4 (close_terrestrial 3 0)) ok [terrestrial_close_event 4 3 9],
    step 0 "RMCObject:update" (celestial 5 [])
      (sets [[objectRow (celestial_object 71 4 5 5 32 ground_fields 2)],
             [objectRow (terrestrial_object 5 1 0 16 land_fields 0),
              objectRow (terrestrial_object 5 4 0 16 (tilted_fields tilted_kept) 0)]]),
    -- celestial.md 4.16: a celestial object that holds a terrestrial object is not empty.
    step 1 "RMCObject:rmcobject_close" (celestial 4 (close_celestial 5 0)) (refusal "6" "twRMCObjectIx_Close is not empty"),
    step 1 "RMRoot:rmcobject_close" (root (close_celestial 5 0)) (refusal "6" "twRMCObjectIx_Close is not empty"),
    step 1 "RMCObject:rmcobject_close" (celestial 4 (close_celestial 0 1)) (refusal "5" "twRMCObjectIx_Close is invalid"),
    step 1 "RMCObject:rmcobject_close" (celestial 4 (close_celestial 99 1)) (refusal "-1" "Failed to delete RMCObject"),
    step 2 "RMCObject:rmcobject_close" (celestial 4 (close_celestial 5 1)) rights,
    step 1 "RMRoot:rmcobject_close" (root (close_celestial 0 1)) (refusal "5" "twRMCObjectIx_Close is invalid"),
    step 1 "RMRoot:rmcobject_close" (root (close_celestial 99 1)) (refusal "-1" "Failed to delete RMCObject"),
    step 2 "RMRoot:rmcobject_close" (root (close_celestial 1 1)) rights,
    step 0 "RMRoot:rmcobject_close" (root (close_celestial 1 1)) (refusal "1" "twRPersonaIx is invalid"),
    step 1 "RMCObject:rmcobject_close" (celestial 3 (close_celestial 3 0)) (refusal "6" "twRMCObjectIx_Close is not empty"),
    -- celestial.md 4.16: an object can close itself. Its counter was 0.
    step 1 "RMCObject:rmcobject_close" (celestial 10 (close_celestial 10 0)) ok [celestial_close_event 71 10 10 0],
    step 0 "RMCObject:update" (celestial 10 []) (refusal "3" "CObject does not exist"),
    -- A close through an object that is not the parent: the event is on the object named, whose counter was 1.
    step 1 "RMCObject:rmcobject_close" (celestial 2 (close_celestial 7 0)) ok [celestial_close_event 71 2 7 1],
    -- The surface goes with the terrestrial objects under it. Object 4's counter was 10.
    step 1 "RMCObject:rmcobject_close" (celestial 4 (close_celestial 5 1)) ok [celestial_close_event 71 4 5 10],
    step 0 "RMCObject:update" (celestial 5 []) (refusal "3" "CObject does not exist"),
    step 0 "subscribe" (subscription (integer 72) 1) (refusal "3" "TObject does not exist"),
    step 0 "RMCObject:update" (celestial 4 []) (sets [[objectRow (celestial_object 71 3 4 11 32 terra_fields 0)], []]),
    -- root.md 6.5: the root's counter was 12 after the physical object left it.
    step 1 "RMRoot:rmcobject_close" (root (close_celestial 1 0)) (refusal "6" "twRMCObjectIx_Close is not empty"),
    step 1 "RMRoot:rmcobject_close" (root (close_celestial 1 1)) ok [celestial_close_event 70 1 1 12],
    step 0 "RMCObject:update" (celestial 4 []) (refusal "3" "CObject does not exist"),
    step 0 "RMRoot:update" (root [])
      (sets [[objectRow (rootObject 13 "World")], [objectRow (celestial_object 70 1 11 1 16 sirius_system_fields 1)],
             [], []]),
    -- An index is not given out twice, and the open refused for its colour used 13. Under a root a body needs no
    -- parent's leave, and a string is kept as sent.
    step 1 "RMRoot:rmcobject_open" (root vega_request) (opened_as "twRMCObjectIx" 14)
      [celestial_open_event 70 1 14 13 vega_fields],
    -- root.md 6.5: a close through the root of an object that is not its child.
    step 1 "RMRoot:rmcobject_close" (root (close_celestial 12 0)) ok [celestial_close_event 70 1 12 14],
    step 0 "RMRoot:update" (root [])
      (sets [[objectRow (rootObject 15 "World")],
             [objectRow (celestial_object 70 1 11 1 16 sirius_system_fields 0),
              objectRow (celestial_object 70 1 14 0 16 vega_fields 0)],
             [], []]) ]

/-! ## Expected texts of the terrestrial script, by hand -/

def terrestrial_object_under (parent_class parent_index index counter flags : Nat) (fields : String) (children : Nat) :
    String :=
  "{" ++ object_head parent_class parent_index 72 index counter flags ++ "," ++ fields ++ r#","nChildren":"# ++
  toString children ++ "}"

/-- A terrestrial object's fields in the order the stock text has them: the type, the name, the transform, the
bound, the resource, the four flags. -/
def terrestrial_text_fields (type subtype fiction : Nat) (name transform bound resource flags : String) : String :=
  r#""bType":"# ++ toString type ++ r#","bSubtype":"# ++ toString subtype ++ r#","bFiction":"# ++ toString fiction ++
  r#","wsName":""# ++ name ++ "\"," ++ transform ++ r#","dd3Bound":["# ++ bound ++ "]," ++ resource ++ "," ++ flags

/-- No position, no rotation and a scale of one. -/
def at_rest : String := r#""dp3Position":[0,0,0],"dq4Rotation":[0,0,0,1],"dd3Scale":[1,1,1]"#

def mantle_fields : String := terrestrial_fields 1 "Mantle" at_rest "12742000,12742000,12742000" no_flags

def island_fields (transform : String) : String := terrestrial_fields 3 "Null Island" transform "100,100,10" no_flags
def island_sent : String := r#""dp3Position":[1,2,3],"dq4Rotation":[0,0,0,1],"dd3Scale":[1,1,1]"#
/-- Latitude 0 and longitude 0: the origin on the X axis, the object's own Z along it. -/
def island_kept : String := r#""dp3Position":[6371000,0,0],"dq4Rotation":[0.5,0.5,0.5,0.5],"dd3Scale":[1,1,1]"#
/-- A cylinder's angle of 180 degrees, a height of 2 and a radius of 4. -/
def island_moved : String :=
  r#""dp3Position":[-4,4.898587196589413e-16,2],"dq4Rotation":[-0.5,0.5000000000000001,0.5,-0.5],"dd3Scale":[1,1,1]"#

def mainland_fields (transform : String) : String :=
  terrestrial_fields 3 "Mainland" transform "1000,1000,100" r#""bLockToGround":1,"bYouth":0,"bAdult":1,"bAvatar":0"#
def mainland_sent : String :=
  r#""dp3Position":[10,20,30],"dq4Rotation":[0,0,0.7071067811865476,0.7071067811865476],"dd3Scale":[2,2,2]"#
/-- A scale of two is still in the matrix when the rotation is read from it, so a quarter turn comes back as
another turn. -/
def mainland_kept : String :=
  r#""dp3Position":[10,20,30],"dq4Rotation":[0,0,0.8000000000000002,0.5999999999999999],"dd3Scale":[2.0000000000000004,2.0000000000000004,2]"#

def city_fields (transform : String) : String := terrestrial_fields 8 "City" transform "50,50,20" no_flags
def city_sent : String := r#""dp3Position":[100,-50,0.25],"dq4Rotation":[0,0,0,1],"dd3Scale":[0.5,0.5,0.5]"#
def city_turned_sent : String :=
  r#""dp3Position":[5,6,7],"dq4Rotation":[0,0,0.7071067811865476,0.7071067811865476],"dd3Scale":[2,2,2]"#
def city_turned_kept : String :=
  r#""dp3Position":[5,6,7],"dq4Rotation":[0,0,0.8000000000000002,0.5999999999999999],"dd3Scale":[2.0000000000000004,2.0000000000000004,2]"#

def outpost_fields (transform : String) : String := terrestrial_fields 9 "Outpost" transform "1,1,1" no_flags
def outpost_sent : String := r#""dp3Position":[1,1,1],"dq4Rotation":[0,0,1,0],"dd3Scale":[5,5,5]"#
/-- The point (7, 8, 9) of the top object's frame, in the frame of `Mainland`. -/
def outpost_kept : String :=
  r#""dp3Position":[-5.999999999999998,1.5000000000000009,-10.5],"dq4Rotation":[0,0,-0.5547001962252291,0.8320502943378438],"dd3Scale":[0.4999999999999999,0.4999999999999999,0.5]"#
/-- Latitude 30 and longitude 60 on the sphere, in the frame of `Mainland`. -/
def outpost_moved : String :=
  r#""dp3Position":[2389114.999999999,-1379356.9618776652,1592734.9999999998],"dq4Rotation":[0.34114411961050667,0.1969596492895838,0.34114411961050645,0.8534918135881966],"dd3Scale":[0.4999999999999999,0.49999999999999994,0.49999999999999994]"#

def tower_fields (transform : String) : String := terrestrial_fields 8 "Tower" transform "10,10,100" no_flags
/-- A cylinder's angle of 90 degrees, a height of 100 and a radius of -50, which faces the axis. -/
def tower_kept : String :=
  r#""dp3Position":[3.061616997868383e-15,50,100],"dq4Rotation":[0.7071067811865475,-2.164890140588733e-17,-2.164890140588733e-17,0.7071067811865476],"dd3Scale":[1,1,1]"#
def tower_sent_again : String := r#""dp3Position":[9,9,9],"dq4Rotation":[0,0,0,1],"dd3Scale":[1,1,1]"#
def tower_moved : String := r#""dp3Position":[3,0,7],"dq4Rotation":[0.5,0.5,0.5,0.5],"dd3Scale":[1,1,1]"#

def shore_fields : String := terrestrial_text_fields 3 1 0 "Shore" at_rest "1,1,1" plain_resource no_flags

/-- Object 11 after its name, type, resource, bound and properties were each set. -/
def shore_edited : String :=
  terrestrial_text_fields 4 2 1 r#"O'Hare \"Field\""# at_rest "2.5,0,1e+21"
    r#""Resource":{"qwResource":7,"sName":"https://abc-cdn.rp1.com/sector/0/123/456/0123456789.json","sReference":"/objects/shore.glb"}"#
    r#""bLockToGround":1,"bYouth":1,"bAdult":0,"bAvatar":1"#

def port_fields (type : Nat) (name transform : String) : String := terrestrial_fields type name transform "1,1,1" no_flags
def port_zero_kept : String := island_kept
def port_east_kept : String :=
  r#""dp3Position":[3.901112378683894e-10,6371000,0],"dq4Rotation":[2.1648901405887332e-17,0.7071067811865475,0.7071067811865476,2.1648901405887332e-17],"dd3Scale":[1,1,1]"#
def port_far_kept : String :=
  r#""dp3Position":[-6371000,7.802224757367787e-10,0],"dq4Rotation":[-0.5,0.5000000000000001,0.5,-0.5],"dd3Scale":[1,1,1]"#
def port_sector_kept : String := r#""dp3Position":[6371000,0,0],"dq4Rotation":[0,0,0,1],"dd3Scale":[1,1,1]"#

def plot_fields (type : Nat) (transform : String) : String := terrestrial_fields type "Plot" transform "20,20,10" no_flags
def plot_sent : String := r#""dp3Position":[1,2,3],"dq4Rotation":[0,0,0,1],"dd3Scale":[1,1,1]"#
def plot_kept : String :=
  r#""dp3Position":[0.9999999999999716,2.000000000000014,3],"dq4Rotation":[0,0,0,1],"dd3Scale":[1,1,1]"#

/-- An attachment point: `sAttachment` stands where `Resource` would. -/
def gate_fields (transform reference : String) : String :=
  terrestrial_text_fields 9 255 0 "Gate" transform "1,1,1" (r#""sAttachment":""# ++ reference ++ "\"") no_flags
def gate_kept : String :=
  r#""dp3Position":[-2.842170943040401e-14,1.4210854715202004e-14,0],"dq4Rotation":[0,0,0,1],"dd3Scale":[1,1,1]"#

def plain_fields : String :=
  celestial_fields 20 0 "Plain" at_origin unturned "1000,1000,1000" plain_resource no_properties

def drum_fields (type : Nat) (transform : String) : String := terrestrial_fields type "Drum" transform "1,1,1" no_flags
/-- A cylinder's angle of 0, a height of 5 and a radius of 10. -/
def drum_kept : String := r#""dp3Position":[10,0,5],"dq4Rotation":[0.5,0.5,0.5,0.5],"dd3Scale":[1,1,1]"#
def drum_moved : String := r#""dp3Position":[1,2,3],"dq4Rotation":[0,0,0,1],"dd3Scale":[1,1,1]"#

def hollow_fields (transform : String) : String := terrestrial_fields 3 "Hollow" transform "1,1,1" no_flags
/-- Latitude 0, longitude 0 and a radius of -6371000, which faces the centre. -/
def hollow_kept : String := r#""dp3Position":[6371000,0,0],"dq4Rotation":[-0.5,0.5,0.5,-0.5],"dd3Scale":[1,1,1]"#

def bench_fields : String := plainFields "Bench" "150,150,150" ""
def cushion_fields : String := plainFields "Cushion" "150,150,150" ""
def lamp_fields : String := plainFields "Lamp" "150,150,150" ""

def terrestrial_open_under (self_class self_index child counter : Nat) (fields : String) : String :=
  event "RMTOBJECT_OPEN" self_class self_index 72 child 1 counter "" fields

def terrestrial_close_under (self_class self_index child counter : Nat) : String :=
  event "RMTOBJECT_CLOSE" self_class self_index 72 child 2 counter "" ""

/-- A row of a terrestrial search: the ten columns every row has, then its own. -/
def terrestrial_search_row (parent_class parent_index index counter : Nat) (name : String) (type subtype : Nat)
    (rest : String) : String :=
  r#"{"ObjectHead_wClass_Parent":"# ++ toString parent_class ++ r#","ObjectHead_twParentIx":"# ++
  toString parent_index ++ r#","ObjectHead_wClass_Object":72,"ObjectHead_twObjectIx":"# ++ toString index ++
  r#","ObjectHead_wFlags":32,"ObjectHead_twEventIz":"# ++ toString counter ++ r#","Name_wsRMTObjectId":""# ++ name ++
  r#"","Type_bType":"# ++ toString type ++ r#","Type_bSubtype":"# ++ toString subtype ++ r#","Type_bFiction":0,"# ++
  rest ++ "}"

def placed (order : Nat) (factor distance : String) : String :=
  r#""nOrder":"# ++ toString order ++ r#","dFactor":"# ++ factor ++ r#","dDistance":"# ++ distance
def over (order number : Nat) : String := r#""nOrder":"# ++ toString order ++ r#","nAncestor":"# ++ toString number

/-- The terrestrial objects as a search's rows, with the counters they have when the searches run. -/
def mantle_row (rest : String) : String := terrestrial_search_row 70 1 5 7 "Mantle" 1 0 rest
def mainland_row (rest : String) : String := terrestrial_search_row 72 5 7 3 "Mainland" 3 0 rest
def city_row (rest : String) : String := terrestrial_search_row 72 7 8 2 "City" 8 0 rest
def outpost_row (rest : String) : String := terrestrial_search_row 72 7 9 0 "Outpost" 9 0 rest
def tower_row (rest : String) : String := terrestrial_search_row 72 5 10 0 "Tower" 8 0 rest
def shore_row (rest : String) : String := terrestrial_search_row 72 7 11 0 "Shore" 3 1 rest
def port_zero_row (rest : String) : String := terrestrial_search_row 72 5 12 1 "Port Zero" 8 0 rest
def port_east_row (rest : String) : String := terrestrial_search_row 72 5 13 0 "Port East" 8 0 rest
def port_far_row (rest : String) : String := terrestrial_search_row 72 5 14 0 "Port Far" 8 0 rest
def port_origin_row (rest : String) : String := terrestrial_search_row 72 5 15 0 "port origin" 8 0 rest
def port_parcel_row (rest : String) : String := terrestrial_search_row 72 12 16 0 "Port Parcel" 11 0 rest
def plot_row (rest : String) : String := terrestrial_search_row 72 8 18 0 "Plot" 11 0 rest
def gate_row (rest : String) : String := terrestrial_search_row 72 8 19 0 "Gate" 9 255 rest

/-- The radius every search measures on. -/
def radius : String := "6371000"

/-! ## Requests of the terrestrial script -/

def terrestrial (index : Int) (fields : List (String × Json)) : List (String × Json) :=
  ("twRMTObjectIx", integer index) :: fields
def terrestrial_named (name : Json) : List (String × Json) := [("Name_wsRMTObjectId", name)]
def with_flags (values : List Json) : List (String × Json) := terrestrial_properties_names.zip values
def token (value : Json) : List (String × Json) := [("acToken64U_RP1", value)]

def resting : List Json := integers [0, 0, 0, 0, 0, 0, 1, 1, 1, 1]
def no_coordinates : List Json := [.null, .null, .null]
def quarter_turn : Json := number "0.7071067811865476"

/-- The values of `RMTObject:transform` after the object's index. -/
def transformed (transform : List Json) (kind : Json) (coordinates : List Json) : List (String × Json) :=
  transformNames.zip transform ++ [("bCoord", kind)] ++ ["dA", "dB", "dC"].zip coordinates

def searching_terrestrial (index : Json) (position : List Json) (words : Json) : List (String × Json) :=
  [("twRMTObjectIx", index)] ++ ["dX", "dY", "dZ"].zip position ++ [("sText", words)]

def mantle_request : List (String × Json) :=
  new_terrestrial (text "Mantle") 1 resting (integers [12742000, 12742000, 12742000]) [0, 0, 0, 0] (integer 0)
    no_coordinates

def island_request : List (String × Json) :=
  new_terrestrial (text "Null Island") 3 (integers [1, 2, 3, 0, 0, 0, 1, 1, 1, 1]) (integers [100, 100, 10]) [0, 0, 0, 0]
    (integer 3) (integers [0, 0, 6371000])

def mainland_request : List (String × Json) :=
  new_terrestrial (text "Mainland") 3
    [integer 10, integer 20, integer 30, integer 0, integer 0, quarter_turn, quarter_turn, integer 2, integer 2, integer 2]
    (integers [1000, 1000, 100]) [1, 0, 1, 0] (integer 0) no_coordinates

def city_request : List (String × Json) :=
  new_terrestrial (text "City") 8
    [integer 100, integer (-50), number "0.25", integer 0, integer 0, integer 0, integer 1, number "0.5", number "0.5",
     number "0.5"]
    (integers [50, 50, 20]) [0, 0, 0, 0] (integer 0) no_coordinates

def outpost_request : List (String × Json) :=
  new_terrestrial (text "Outpost") 9 (integers [1, 1, 1, 0, 0, 1, 0, 5, 5, 5]) (integers [1, 1, 1]) [0, 0, 0, 0]
    (integer 1) (integers [7, 8, 9])

def tower_request : List (String × Json) :=
  new_terrestrial (text "Tower") 8 resting (integers [10, 10, 100]) [0, 0, 0, 0] (integer 2) (integers [90, 100, -50])

def shore_request : List (String × Json) :=
  replaced (new_terrestrial (text "Shore") 3 resting (integers [1, 1, 1]) [0, 0, 0, 0] (integer 0) no_coordinates)
    [("Type_bSubtype", integer 1)]

/-- An object of the search: nothing sent but its name, its type and where it is. -/
def port_request (name : String) (type : Int) (kind : Int) (coordinates : List Json) : List (String × Json) :=
  new_terrestrial (text name) type resting (integers [1, 1, 1]) [0, 0, 0, 0] (integer kind) coordinates

def plot_request : List (String × Json) :=
  new_terrestrial (text "Plot") 11 (integers [1, 2, 3, 0, 0, 0, 1, 1, 1, 1]) (integers [20, 20, 10]) [0, 0, 0, 0] (integer 0)
    no_coordinates

def gate_request : List (String × Json) :=
  replaced (new_terrestrial (text "Gate") 9 resting (integers [1, 1, 1]) [0, 0, 0, 0] (integer 0) no_coordinates)
    [("Type_bSubtype", integer 255), ("Resource_sReference", text "/fabric/gate.msf.json")]

def plain_request : List (String × Json) :=
  new_celestial (text "Plain") 20 0 "" nowhere no_orbit (integers [1000, 1000, 1000]) dark

def drum_request : List (String × Json) := port_request "Drum" 3 2 (integers [0, 5, 10])
def hollow_request : List (String × Json) := port_request "Hollow" 3 3 (integers [0, 0, -6371000])

/-! ## The terrestrial script

The steps go on from the map the second script leaves: root 1 named `World` with its counter at 15, celestial
objects 11 and 14 under it, and nothing else. Each expectation was worked by hand from
`design/stock/terrestrial.md`, `matrix.md`, `root.md`, `search.md` and `service.md`. The numbers a matrix gives (a
transform read back, a distance) were worked apart from the model, in the machine's own IEEE arithmetic, with
each sine, cosine and arcsine taken from MPFR and held against mpmath.

Terrestrial objects, by the index each is given: 5 `Mantle` and 6 `Null Island` under the root; 7 `Mainland`,
10 `Tower`, 12 `Port Zero`, 13 `Port East`, 14 `Port Far`, 15 `port origin` and 17 `Port Sector` under 5; 8 `City`,
9 `Outpost` and 11 `Shore` under 7; 18 `Plot`, a parcel, and 19 `Gate`, an attachment point, under 8; 16
`Port Parcel` under 12; 20 `Drum` and 21 `Hollow` under celestial object 15, a surface. Physical objects 9 to 12
are opened under 18.

The steps of `login` and `logout` are one session's, in order: the persona each is given is the one that
session has by then. -/

def unknown_terrestrial : String := refusal "3" "twRMTObjectIx is unknown"
def nobody : String := refusal "1" "twRPersonaIx is invalid"
def below_parent : String := refusal "21" "Type_bType must be greater than or equal to its parent's Type_bType"
def subtype_not_above : String := refusal "21" "Type_bSubtype must be greater than its parent's Type_bType"
def attachment_fixed : String := refusal "21" "Type_bSubtype can't change to or from 255"
def parcel_only : String :=
  refusal "21" "Parent's Type_bType must be equal to PARCEL when its parent's class is RMTOBJECT"

def terrestrial_script : List Step :=
  [ -- service.md 6: a session is nobody until it sends the key, and is nobody again after `logout`. A wrong key
    -- leaves it as it was.
    session_step 0 "logout" [] r#"{"nResult":0}"# (some 0),
    session_step 0 "login" (token (text "not the key")) r#"{"nResult":-1}"# none,
    session_step 0 "login" [] r#"{"nResult":-1}"# none,
    session_step 0 "login" (token .null) r#"{"nResult":-1}"# none,
    session_step 0 "login" (token (text "gate-key")) r#"{"nResult":0,"sSessionToken":"gate-key"}"# (some 1),
    session_step 1 "login" (token (text "not the key")) r#"{"nResult":-1}"# none,
    session_step 1 "logout" [] r#"{"nResult":0}"# (some 0),
    -- root.md 4.6, 6.6: a write needs an administrator.
    step 0 "RMRoot:rmtobject_open" (root mantle_request) nobody,
    step 2 "RMRoot:rmtobject_open" (root mantle_request) rights,
    step 1 "RMRoot:rmtobject_open" (("twRMRootIx", integer 2) :: mantle_request) (refusal "3" "twRMRootIx is unknown"),
    step 1 "RMRoot:rmtobject_open" (("twRMRootIx", integer 0) :: mantle_request) (refusal "2" "twRMRootIx is invalid"),
    -- root.md 6.6: the root's counter was 15. Under a root no rule ties the type to the parent.
    step 1 "RMRoot:rmtobject_open" (root mantle_request) (opened_as "twRMTObjectIx" 5)
      [terrestrial_open_under 70 1 5 15 mantle_fields],
    -- matrix.md 4.4: geographic coordinates. The sine of 0 is 0 and the cosine 1, with no library to ask. The
    -- event carries the transform sent, which is read by nothing else.
    step 1 "RMRoot:rmtobject_open" (root island_request) (opened_as "twRMTObjectIx" 6)
      [terrestrial_open_under 70 1 6 16 (island_fields island_sent)],
    -- root.md 6.1: the root's third result set is its terrestrial children, each with the transform kept.
    step 0 "RMRoot:update" (root [])
      (sets [[objectRow (rootObject 17 "World")],
             [objectRow (celestial_object 70 1 11 1 16 sirius_system_fields 0),
              objectRow (celestial_object 70 1 14 0 16 vega_fields 0)],
             [objectRow (terrestrial_object_under 70 1 5 0 16 mantle_fields 0),
              objectRow (terrestrial_object_under 70 1 6 0 16 (island_fields island_kept) 0)],
             []]),
    -- root.md 5.2: name, type, owner, resource, bound, properties, then the coordinate kind's own validator.
    step 1 "RMRoot:rmtobject_open"
      (root (replaced mantle_request
        [("Name_wsRMTObjectId", .null), ("Type_bType", .null), ("Type_bSubtype", .null), ("Type_bFiction", integer 2),
         ("Owner_twRPersonaIx", integer 0), ("Resource_sReference", .null), ("Bound_dX", integer (-1)),
         ("Properties_bLockToGround", .null), ("Properties_bYouth", integer 2), ("Properties_bAdult", .null),
         ("Properties_bAvatar", integer 2), ("Transform_Position_dX", .null)]))
      (failures [("21", "Name_wsRMTObjectId is NULL"), ("21", "Type_bType is NULL"), ("21", "Type_bSubtype is NULL"),
                 ("21", "Type_bFiction is invalid"), ("21", "Owner_twRPersonaIx is invalid"),
                 ("21", "Resource_sReference is NULL"), ("21", "Bound_dX is invalid"),
                 ("21", "Properties_bLockToGround is NULL"), ("21", "Properties_bYouth is invalid"),
                 ("21", "Properties_bAdult is NULL"), ("21", "Properties_bAvatar is invalid"),
                 ("21", "Transform_Position_dX is NULL or NaN")]),
    step 1 "RMRoot:rmtobject_open" (root (replaced mantle_request [("bCoord", integer 4)])) (refusal "99" "bCoord is invalid"),
    -- With coordinates nothing checks the transform, and the row cannot hold one that is NULL.
    step 1 "RMRoot:rmtobject_open" (root (replaced island_request [("Transform_Scale_dX", .null)])) noCall,
    -- terrestrial.md 5.1, 10.7.
    step 0 "RMTObject:rmtobject_open" (terrestrial 5 mainland_request) nobody,
    step 2 "RMTObject:rmtobject_open" (terrestrial 5 mainland_request) rights,
    step 1 "RMTObject:rmtobject_open" (terrestrial 99 mainland_request) unknown_terrestrial,
    step 1 "RMTObject:rmtobject_open" (terrestrial 0 mainland_request) (refusal "2" "twRMTObjectIx is invalid"),
    -- terrestrial.md 10.7: object 5's counter was 0. The event carries the transform sent.
    step 1 "RMTObject:rmtobject_open" (terrestrial 5 mainland_request) (opened_as "twRMTObjectIx" 7)
      [terrestrial_open_under 72 5 7 0 (mainland_fields mainland_sent)],
    -- matrix.md 4.1: with no coordinates the matrix is the parent's times the transform.
    step 1 "RMTObject:rmtobject_open" (terrestrial 7 city_request) (opened_as "twRMTObjectIx" 8)
      [terrestrial_open_under 72 7 8 0 (city_fields city_sent)],
    -- matrix.md 4.2: Cartesian coordinates are a place in the top object's frame, whatever the parent.
    step 1 "RMTObject:rmtobject_open" (terrestrial 7 outpost_request) (opened_as "twRMTObjectIx" 9)
      [terrestrial_open_under 72 7 9 1 (outpost_fields outpost_sent)],
    -- matrix.md 4.3: cylindrical coordinates. The cosine of 90 degrees is that of the double nearest a quarter
    -- turn, which is not zero.
    step 1 "RMTObject:rmtobject_open" (terrestrial 5 tower_request) (opened_as "twRMTObjectIx" 10)
      [terrestrial_open_under 72 5 10 1 (tower_fields at_rest)],
    -- terrestrial.md 6.2: under a terrestrial parent a type may not rank above the parent's, and an equal type
    -- needs a greater subtype.
    step 1 "RMTObject:rmtobject_open" (terrestrial 7 (replaced shore_request [("Type_bType", integer 2)])) below_parent,
    step 1 "RMTObject:rmtobject_open" (terrestrial 7 (replaced shore_request [("Type_bSubtype", integer 0)]))
      subtype_not_above,
    step 1 "RMTObject:rmtobject_open" (terrestrial 7 shore_request) (opened_as "twRMTObjectIx" 11)
      [terrestrial_open_under 72 7 11 2 shore_fields],
    step 1 "RMTObject:rmtobject_open" (terrestrial 5 (port_request "Port Zero" 8 3 (integers [0, 0, 6371000])))
      (opened_as "twRMTObjectIx" 12) [terrestrial_open_under 72 5 12 2 (port_fields 8 "Port Zero" at_rest)],
    step 1 "RMTObject:rmtobject_open" (terrestrial 5 (port_request "Port East" 8 3 (integers [0, 90, 6371000])))
      (opened_as "twRMTObjectIx" 13) [terrestrial_open_under 72 5 13 3 (port_fields 8 "Port East" at_rest)],
    step 1 "RMTObject:rmtobject_open" (terrestrial 5 (port_request "Port Far" 8 3 (integers [0, 180, 6371000])))
      (opened_as "twRMTObjectIx" 14) [terrestrial_open_under 72 5 14 4 (port_fields 8 "Port Far" at_rest)],
    step 1 "RMTObject:rmtobject_open" (terrestrial 5 (port_request "port origin" 8 0 no_coordinates))
      (opened_as "twRMTObjectIx" 15) [terrestrial_open_under 72 5 15 5 (port_fields 8 "port origin" at_rest)],
    -- A parcel may hold a terrestrial object's place as any type may: only a physical object asks for one.
    step 1 "RMTObject:rmtobject_open" (terrestrial 12 (port_request "Port Parcel" 11 0 no_coordinates))
      (opened_as "twRMTObjectIx" 16) [terrestrial_open_under 72 12 16 0 (port_fields 11 "Port Parcel" at_rest)],
    step 1 "RMTObject:rmtobject_open" (terrestrial 5 (port_request "Port Sector" 10 1 (integers [6371000, 0, 0])))
      (opened_as "twRMTObjectIx" 17) [terrestrial_open_under 72 5 17 6 (port_fields 10 "Port Sector" at_rest)],
    step 1 "RMTObject:rmtobject_open" (terrestrial 8 plot_request) (opened_as "twRMTObjectIx" 18)
      [terrestrial_open_under 72 8 18 0 (plot_fields 11 plot_sent)],
    step 1 "RMTObject:rmtobject_open" (terrestrial 8 gate_request) (opened_as "twRMTObjectIx" 19)
      [terrestrial_open_under 72 8 19 1 (gate_fields at_rest "/fabric/gate.msf.json")],
    -- A type that is NULL is held to no parent.
    step 1 "RMTObject:rmtobject_open"
      (terrestrial 7 (replaced mainland_request
        [("Name_wsRMTObjectId", .null), ("Type_bType", .null), ("Type_bFiction", .null), ("Owner_twRPersonaIx", .null),
         ("Resource_qwResource", .null), ("Bound_dZ", .null), ("Properties_bAvatar", .null), ("bCoord", integer 1),
         ("dB", integer 0)]))
      (failures [("21", "Name_wsRMTObjectId is NULL"), ("21", "Type_bType is NULL"), ("21", "Type_bFiction is NULL"),
                 ("21", "Owner_twRPersonaIx is NULL"), ("21", "Resource_qwResource is NULL"),
                 ("21", "Bound_dZ is NULL or NaN"), ("21", "Properties_bAvatar is NULL"), ("21", "dX is NULL or NaN"),
                 ("21", "dZ is NULL or NaN")]),
    step 1 "RMTObject:rmtobject_open" (terrestrial 7 (replaced city_request [("bCoord", .null)]))
      (refusal "99" "bCoord is invalid"),
    step 1 "RMTObject:rmtobject_open" (terrestrial 7 (replaced outpost_request [("Transform_Rotation_dW", .null)])) noCall,
    -- terrestrial.md 10.2: the object, then its terrestrial children in rising index order, each with the
    -- transform read back from its matrix. Object 5 advanced its counter once for each of its seven children.
    step 0 "RMTObject:update" (terrestrial 5 [])
      (sets [[objectRow (terrestrial_object_under 70 1 5 7 32 mantle_fields 7)],
             [objectRow (terrestrial_object_under 72 5 7 3 16 (mainland_fields mainland_kept) 3),
              objectRow (terrestrial_object_under 72 5 10 0 16 (tower_fields tower_kept) 0),
              objectRow (terrestrial_object_under 72 5 12 1 16 (port_fields 8 "Port Zero" port_zero_kept) 1),
              objectRow (terrestrial_object_under 72 5 13 0 16 (port_fields 8 "Port East" port_east_kept) 0),
              objectRow (terrestrial_object_under 72 5 14 0 16 (port_fields 8 "Port Far" port_far_kept) 0),
              objectRow (terrestrial_object_under 72 5 15 0 16 (port_fields 8 "port origin" at_rest) 0),
              objectRow (terrestrial_object_under 72 5 17 0 16 (port_fields 10 "Port Sector" port_sector_kept) 0)]]),
    -- matrix.md 5: under a terrestrial parent the transform kept is read from the parent's inverse times the
    -- object's matrix.
    step 0 "RMTObject:update" (terrestrial 7 [])
      (sets [[objectRow (terrestrial_object_under 72 5 7 3 32 (mainland_fields mainland_kept) 3)],
             [objectRow (terrestrial_object_under 72 7 8 2 16 (city_fields city_sent) 2),
              objectRow (terrestrial_object_under 72 7 9 0 16 (outpost_fields outpost_kept) 0),
              objectRow (terrestrial_object_under 72 7 11 0 16 shore_fields 0)]]),
    -- A parcel lists its physical children, and has none yet.
    step 0 "RMTObject:update" (terrestrial 18 [])
      (sets [[objectRow (terrestrial_object_under 72 8 18 0 32 (plot_fields 11 plot_kept) 0)], []]),
    -- service.md 3.2: a subscription to a terrestrial object is answered with its read.
    step 0 "subscribe" (subscription (integer 72) 8) ok
      [sets [[objectRow (terrestrial_object_under 72 7 8 2 32 (city_fields city_sent) 2)],
             [objectRow (terrestrial_object_under 72 8 18 0 16 (plot_fields 11 plot_kept) 0),
              objectRow (terrestrial_object_under 72 8 19 0 16 (gate_fields gate_kept "/fabric/gate.msf.json") 0)]]],
    step 0 "subscribe" (subscription (text "72") 6) r#"{"nResult":-1}"#,
    step 0 "subscribe" (subscription (integer 72) 99) (refusal "3" "TObject does not exist"),
    step 0 "RMTObject:update" (terrestrial 0 []) (refusal "2" "TObject is invalid"),
    step 0 "RMTObject:update" (terrestrial 99 []) (refusal "3" "TObject does not exist"),
    step 0 "RMTObject:update" [] noCall,
    -- terrestrial.md 4.2: no settings file names the folder.
    step 0 "RMTObject:info" [("sType", text "info"), ("twRMTObjectIx", integer 5)] r#"{"nResult":-2}"#,
    -- search.md 7: under object 5, a name that starts with the text in either case, a type above the object's
    -- and at most 9, or 11. With nowhere to measure from, each is given the radius for a distance, so the order
    -- is by type and then by name. `Port Sector` is type 10. Then the terrestrial objects above what was found.
    step 0 "RMTObject:search" (searching_terrestrial (integer 5) nowhere (text "port"))
      (sets [[port_east_row (placed 0 "4" radius), port_far_row (placed 1 "4" radius),
              port_origin_row (placed 2 "4" radius), port_zero_row (placed 3 "4" radius),
              port_parcel_row (placed 4 "256" radius)],
             [mantle_row (over 0 1), mantle_row (over 1 1), mantle_row (over 2 1), mantle_row (over 3 1),
              port_zero_row (over 4 1), mantle_row (over 4 2)]]),
    -- terrestrial.md 2.9, search.md 3.2, measured: from a place, the distance is along the sphere to each
    -- object's origin put on it. `port origin` has no origin to put there: the measure divides by zero, and
    -- under the stock mode the database refuses the whole call. (The search from a place that finds objects a
    -- quarter and a half of the way round is among the last steps of the script.)
    step 0 "RMTObject:search" (searching_terrestrial (integer 5) (integers [2, 0, 0]) (text "port")) noCall,
    -- The first ten: the two parcels are left out.
    step 0 "RMTObject:search" (searching_terrestrial (integer 5) nowhere (text "%"))
      (sets [[mainland_row (placed 0 "0.00390625" radius), shore_row (placed 1 "0.00390625" radius),
              city_row (placed 2 "4" radius), port_east_row (placed 3 "4" radius), port_far_row (placed 4 "4" radius),
              port_origin_row (placed 5 "4" radius), port_zero_row (placed 6 "4" radius),
              tower_row (placed 7 "4" radius), gate_row (placed 8 "16" radius), outpost_row (placed 9 "16" radius)],
             [mantle_row (over 0 1), mainland_row (over 1 1), mantle_row (over 1 2), mainland_row (over 2 1),
              mantle_row (over 2 2), mantle_row (over 3 1), mantle_row (over 4 1), mantle_row (over 5 1),
              mantle_row (over 6 1), mantle_row (over 7 1), city_row (over 8 1), mainland_row (over 8 2),
              mantle_row (over 8 3), mainland_row (over 9 1), mantle_row (over 9 2)]]),
    -- A parcel is found whatever the type of the object searched; the spaces at the two ends go. The objects
    -- above it are listed past the object searched.
    step 0 "RMTObject:search" (searching_terrestrial (integer 7) nowhere (text "  p "))
      (sets [[plot_row (placed 0 "256" radius)], [city_row (over 0 1), mainland_row (over 0 2), mantle_row (over 0 3)]]),
    -- Only what is under the object: not the object itself, and not an object beside it.
    step 0 "RMTObject:search" (searching_terrestrial (integer 18) nowhere (text "%")) (sets [[], []]),
    step 0 "RMTObject:search" (searching_terrestrial (integer 6) nowhere (text "port")) (sets [[], []]),
    step 0 "RMTObject:search" (searching_terrestrial (integer 5) nowhere (text "port s")) (sets [[], []]),
    step 0 "RMTObject:search" (searching_terrestrial (integer 5) nowhere (text "   ")) (sets [[], []]),
    step 0 "RMTObject:search" (searching_terrestrial (integer 5) nowhere .null) (sets [[], []]),
    step 0 "RMTObject:search" (searching_terrestrial (integer 99) nowhere (text "port"))
      (refusal "1" "twRMTObjectIx is invalid"),
    step 0 "RMTObject:search" (searching_terrestrial .null nowhere (text "port")) (refusal "1" "twRMTObjectIx is invalid"),
    step 0 "RMTObject:search" [("twRMTObjectIx", integer 5), ("sText", text "port")] noCall,
    -- A coordinate that is NULL leaves nowhere to measure from.
    step 0 "RMTObject:search" (searching_terrestrial (integer 5) [.null, integer 0, integer 5] (text "port z"))
      (sets [[port_zero_row (placed 0 "4" radius)], [mantle_row (over 0 1)]]),
    -- A coordinate whose square is not finite is refused by the database, before it looks at anything.
    step 0 "RMTObject:search" (searching_terrestrial (integer 99) [number "1e200", integer 0, integer 0] (text "port"))
      noCall,
    -- terrestrial.md 10.5: object 11's counter was 0. A string is stored as sent.
    step 1 "RMTObject:name" (terrestrial 11 (terrestrial_named (text "O'Hare \"Field\""))) ok
      [changeEvent "NAME" 72 11 0 r#""wsName":"O'Hare \"Field\"""#],
    step 1 "RMTObject:name" (terrestrial 11 (terrestrial_named .null)) (refusal "21" "Name_wsRMTObjectId is NULL"),
    step 2 "RMTObject:name" (terrestrial 11 (terrestrial_named (text "x"))) rights,
    step 0 "RMTObject:name" (terrestrial 11 (terrestrial_named (text "x"))) nobody,
    step 1 "RMTObject:name" (terrestrial 99 (terrestrial_named (text "x"))) unknown_terrestrial,
    step 1 "RMTObject:name" (terrestrial 0 (terrestrial_named (text "x"))) (refusal "2" "twRMTObjectIx is invalid"),
    step 1 "RMTObject:name" (terrestrial 11 (terrestrial_named (text (String.ofList (List.replicate 49 'n'))))) noCall,
    -- terrestrial.md 6.2, 10.5: a new type is held to the object's own parent, here object 7 of type 3.
    step 1 "RMTObject:type" (terrestrial 11 (retyped 4 2 1)) ok
      [changeEvent "TYPE" 72 11 1 r#""bType":4,"bSubtype":2,"bFiction":1"#],
    step 1 "RMTObject:type" (terrestrial 11 (retyped 2 0 0)) below_parent,
    step 1 "RMTObject:type" (terrestrial 11 (retyped 3 0 0)) subtype_not_above,
    step 1 "RMTObject:type" (terrestrial 11 (retyped 4 255 0)) attachment_fixed,
    step 1 "RMTObject:type" (terrestrial 19 (retyped 9 0 0)) attachment_fixed,
    step 1 "RMTObject:type"
      (terrestrial 11 [("Type_bType", .null), ("Type_bSubtype", .null), ("Type_bFiction", integer 2)])
      (failures [("21", "Type_bType is NULL"), ("21", "Type_bSubtype is NULL"), ("21", "Type_bFiction is invalid")]),
    step 1 "RMTObject:type" (terrestrial 11 (retyped 256 0 0)) noCall,
    step 2 "RMTObject:type" (terrestrial 11 (retyped 4 2 1)) rights,
    -- Under a root any type does.
    step 1 "RMTObject:type" (terrestrial 6 (retyped 0 7 1)) ok
      [changeEvent "TYPE" 72 6 0 r#""bType":0,"bSubtype":7,"bFiction":1"#],
    -- terrestrial.md 10.5, 14 item 5, intended: no event, and the counter stays.
    step 1 "RMTObject:owner" (terrestrial 11 (owned (integer 7))) ok,
    step 1 "RMTObject:owner" (terrestrial 11 (owned .null)) (refusal "21" "Owner_twRPersonaIx is NULL"),
    step 1 "RMTObject:owner" (terrestrial 11 (owned (integer 0))) (refusal "21" "Owner_twRPersonaIx is invalid"),
    step 2 "RMTObject:owner" (terrestrial 11 (owned (integer 7))) rights,
    -- The counter was 2, so the owner change did not move it.
    step 1 "RMTObject:resource"
      (terrestrial 11 (resourced (integer 7) (text "~abc:0123456789") (text "/objects/shore.glb"))) ok
      [changeEvent "RESOURCE" 72 11 2
        r#""Resource":{"qwResource":7,"sName":"https://abc-cdn.rp1.com/sector/0/123/456/0123456789.json","sReference":"/objects/shore.glb"}"#],
    step 1 "RMTObject:resource" (terrestrial 19 (resourced (integer 0) (text "") (text "/fabric/new.msf.json"))) ok
      [changeEvent "RESOURCE" 72 19 0 r#""sAttachment":"/fabric/new.msf.json""#],
    step 1 "RMTObject:resource" (terrestrial 11 (resourced .null .null .null))
      (failures [("21", "Resource_qwResource is NULL"), ("21", "Resource_sName is NULL"),
                 ("21", "Resource_sReference is NULL")]),
    step 2 "RMTObject:resource" (terrestrial 11 (resourced (integer 0) (text "") (text ""))) rights,
    step 1 "RMTObject:bound" (terrestrial 11 (boundNames.zip [number "2.5", integer 0, number "1e21"])) ok
      [changeEvent "BOUND" 72 11 3 r#""dd3Bound":[2.5,0,1e+21]"#],
    step 1 "RMTObject:bound" (terrestrial 11 (boundNames.zip [integer (-1), .null, integer 0]))
      (failures [("21", "Bound_dX is invalid"), ("21", "Bound_dY is NULL or NaN")]),
    step 2 "RMTObject:bound" (terrestrial 11 (boundNames.zip (integers [1, 1, 1]))) rights,
    -- terrestrial.md 6.6, 7.7.
    step 1 "RMTObject:properties" (terrestrial 11 (with_flags (integers [1, 1, 0, 1]))) ok
      [changeEvent "PROPERTIES" 72 11 4 r#""bLockToGround":1,"bYouth":1,"bAdult":0,"bAvatar":1"#],
    step 1 "RMTObject:properties" (terrestrial 11 (with_flags [.null, integer 2, .null, integer 2]))
      (failures [("21", "Properties_bLockToGround is NULL"), ("21", "Properties_bYouth is invalid"),
                 ("21", "Properties_bAdult is NULL"), ("21", "Properties_bAvatar is invalid")]),
    step 2 "RMTObject:properties" (terrestrial 11 (with_flags (integers [0, 0, 0, 0]))) rights,
    step 1 "RMTObject:properties" (terrestrial 11 (with_flags (integers [256, 0, 0, 0]))) noCall,
    step 0 "RMTObject:update" (terrestrial 11 [])
      (sets [[objectRow (terrestrial_object_under 72 7 11 5 32 shore_edited 0)], []]),
    -- terrestrial.md 10.9: a physical object under a parcel. Object 18's counter was 0.
    step 1 "RMTObject:rmpobject_open" (terrestrial 18 (plainObject "Bench")) (opened 9) [openEvent 72 18 9 0 bench_fields],
    step 1 "RMPObject:rmpobject_open" (physical 9 (plainObject "Cushion")) (opened 10) [openEvent 73 9 10 0 cushion_fields],
    step 1 "RMTObject:rmpobject_open" (terrestrial 8 (plainObject "x")) parcel_only,
    -- terrestrial.md 6.12: the six validators all run; the parcel rule is the last of the type's.
    step 1 "RMTObject:rmpobject_open"
      (terrestrial 8 (replaced (plainObject "x")
        [("Name_wsRMPObjectId", .null), ("Type_bMovable", .null), ("Owner_twRPersonaIx", integer 0),
         ("Bound_dY", integer (-1))]))
      (failures [("21", "Name_wsRMPObjectId is NULL"), ("21", "Type_bMovable is NULL"),
                 ("21", "Parent's Type_bType must be equal to PARCEL when its parent's class is RMTOBJECT"),
                 ("21", "Owner_twRPersonaIx is invalid"), ("21", "Bound_dY is invalid")]),
    step 0 "RMTObject:rmpobject_open" (terrestrial 18 (plainObject "x")) nobody,
    step 2 "RMTObject:rmpobject_open" (terrestrial 18 (plainObject "x")) rights,
    step 1 "RMTObject:rmpobject_open" (terrestrial 99 (plainObject "x")) unknown_terrestrial,
    -- terrestrial.md 10.2: a parcel lists its physical children.
    step 0 "RMTObject:update" (terrestrial 18 [])
      (sets [[objectRow (terrestrial_object_under 72 8 18 1 32 (plot_fields 11 plot_kept) 1)],
             [objectRow (physicalObject 72 18 9 1 16 bench_fields 1)]]),
    -- terrestrial.md 10.10, 14 items 6 and 10, intended: a physical object that holds another is not empty, and
    -- one that is not there is one that could not be deleted.
    step 1 "RMTObject:rmpobject_close" (terrestrial 18 (close 9 0)) (refusal "6" "twRMPObjectIx_Close is not empty"),
    step 1 "RMTObject:rmpobject_close" (terrestrial 18 (close 0 1)) (refusal "5" "twRMPObjectIx_Close is invalid"),
    step 1 "RMTObject:rmpobject_close" (terrestrial 18 (close 99 1)) (refusal "-1" "Failed to delete RMPObject"),
    step 2 "RMTObject:rmpobject_close" (terrestrial 18 (close 9 1)) rights,
    step 0 "RMTObject:rmpobject_close" (terrestrial 18 (close 9 1)) nobody,
    step 1 "RMTObject:rmpobject_close" (terrestrial 18 (close 9 1)) ok [closeEvent 72 18 9 1],
    step 0 "RMPObject:update" (physical 10 []) (refusal "3" "PObject does not exist"),
    step 1 "RMTObject:rmpobject_open" (terrestrial 18 (plainObject "Lamp")) (opened 11) [openEvent 72 18 11 2 lamp_fields],
    -- A type has no upper end, and what is under the object is not looked at when its type changes.
    step 1 "RMTObject:type" (terrestrial 18 (retyped 12 0 0)) ok
      [changeEvent "TYPE" 72 18 3 r#""bType":12,"bSubtype":0,"bFiction":0"#],
    -- physical.md 5.5: a physical object's own type is held to its parent, which is a parcel no longer.
    step 1 "RMPObject:type" (physical 11 (typed (integer 1) (integer 0) (integer 1) (integer 0))) parcel_only,
    -- What is no parcel lists its terrestrial children, though the one child it counts is physical.
    step 0 "RMTObject:update" (terrestrial 18 [])
      (sets [[objectRow (terrestrial_object_under 72 8 18 4 32 (plot_fields 12 plot_kept) 1)], []]),
    -- A close through an object that is not the parent: the event is on the object named, whose counter was 7.
    step 1 "RMTObject:rmpobject_close" (terrestrial 5 (close 11 0)) ok [closeEvent 72 5 11 7],
    -- terrestrial.md 10.6: the event carries the transform sent, and the row keeps the one read back. Object
    -- 8's counter was 2.
    step 1 "RMTObject:transform"
      (terrestrial 8 (transformed
        [integer 5, integer 6, integer 7, integer 0, integer 0, quarter_turn, quarter_turn, integer 2, integer 2, integer 2]
        (integer 0) no_coordinates)) ok
      [changeEvent "TRANSFORM" 72 8 2 city_turned_sent],
    -- A cylinder's angle of 0: the sine of 0 is 0 and the cosine 1. The transform sent is read by nothing else.
    step 1 "RMTObject:transform"
      (terrestrial 10 (transformed (integers [9, 9, 9, 0, 0, 0, 1, 1, 1, 1]) (integer 2) (integers [0, 7, 3]))) ok
      [changeEvent "TRANSFORM" 72 10 0 tower_sent_again],
    -- Latitude 30 and longitude 60, under a parent that is turned and scaled.
    step 1 "RMTObject:transform" (terrestrial 9 (transformed resting (integer 3) (integers [30, 60, 6371000]))) ok
      [changeEvent "TRANSFORM" 72 9 0 at_rest],
    -- A cylinder's angle of 180 degrees under a root: the sine is that of the double nearest a half turn, which
    -- is not zero. Object 6's counter was 1.
    step 1 "RMTObject:transform" (terrestrial 6 (transformed resting (integer 2) (integers [180, 2, 4]))) ok
      [changeEvent "TRANSFORM" 72 6 1 at_rest],
    step 0 "RMTObject:update" (terrestrial 7 [])
      (sets [[objectRow (terrestrial_object_under 72 5 7 3 32 (mainland_fields mainland_kept) 3)],
             [objectRow (terrestrial_object_under 72 7 8 3 16 (city_fields city_turned_kept) 2),
              objectRow (terrestrial_object_under 72 7 9 1 16 (outpost_fields outpost_moved) 0),
              objectRow (terrestrial_object_under 72 7 11 5 16 shore_edited 0)]]),
    step 0 "RMTObject:update" (terrestrial 10 [])
      (sets [[objectRow (terrestrial_object_under 72 5 10 1 32 (tower_fields tower_moved) 0)], []]),
    step 0 "RMTObject:update" (terrestrial 6 [])
      (sets [[objectRow (terrestrial_object_under 70 1 6 2 32
               (terrestrial_text_fields 0 7 1 "Null Island" island_moved "100,100,10" plain_resource no_flags) 0)], []]),
    -- matrix.md 6.3: what is under an object does not move with it. Object 7's counter was 3.
    step 1 "RMTObject:transform" (terrestrial 7 (transformed resting (integer 0) no_coordinates)) ok
      [changeEvent "TRANSFORM" 72 7 3 at_rest],
    step 0 "RMTObject:update" (terrestrial 7 [])
      (sets [[objectRow (terrestrial_object_under 72 5 7 4 32 (mainland_fields at_rest) 3)],
             [objectRow (terrestrial_object_under 72 7 8 3 16 (city_fields city_turned_kept) 2),
              objectRow (terrestrial_object_under 72 7 9 1 16 (outpost_fields outpost_moved) 0),
              objectRow (terrestrial_object_under 72 7 11 5 16 shore_edited 0)]]),
    step 0 "RMTObject:transform" (terrestrial 8 (transformed resting (integer 0) no_coordinates)) nobody,
    step 2 "RMTObject:transform" (terrestrial 8 (transformed resting (integer 0) no_coordinates)) rights,
    step 1 "RMTObject:transform" (terrestrial 99 (transformed resting (integer 0) no_coordinates)) unknown_terrestrial,
    -- terrestrial.md 10.6: the one validator the coordinate kind picks.
    step 1 "RMTObject:transform"
      (terrestrial 8 (transformed
        [integer 0, .null, integer 0, integer 0, integer 0, integer 0, integer 1, integer 1, integer 1, .null] (integer 0)
        no_coordinates))
      (failures [("21", "Transform_Position_dY is NULL or NaN"), ("21", "Transform_Scale_dZ is NULL or NaN")]),
    step 1 "RMTObject:transform" (terrestrial 8 (transformed resting (integer 1) [.null, integer 0, .null]))
      (failures [("21", "dX is NULL or NaN"), ("21", "dZ is NULL or NaN")]),
    step 1 "RMTObject:transform" (terrestrial 8 (transformed resting (integer 2) [integer 181, .null, integer 0]))
      (failures [("21", "dTheta is invalid"), ("21", "dY is NULL or NaN"), ("21", "dRadius is invalid")]),
    step 1 "RMTObject:transform" (terrestrial 8 (transformed resting (integer 3) [integer (-181), number "180.5", .null]))
      (failures [("21", "dLatitude is invalid"), ("21", "dLongitude is invalid"), ("21", "dRadius is NULL or NaN")]),
    step 1 "RMTObject:transform" (terrestrial 8 (transformed resting (integer 9) no_coordinates))
      (refusal "99" "bCoord is invalid"),
    -- With coordinates nothing checks the transform, and the row cannot hold one that is NULL.
    step 1 "RMTObject:transform"
      (terrestrial 8 (replaced (transformed resting (integer 1) (integers [1, 2, 3])) [("Transform_Scale_dX", .null)]))
      noCall,
    step 1 "RMTObject:transform" (terrestrial 8 ((transformed resting (integer 0) no_coordinates).filter (·.1 != "dC")))
      noCall,
    -- matrix.md 7: a scale whose square is not finite is refused by the database.
    step 1 "RMTObject:transform"
      (terrestrial 8 (transformed
        [integer 0, integer 0, integer 0, integer 0, integer 0, integer 0, integer 1, number "1e200", integer 1, integer 1]
        (integer 0) no_coordinates))
      noCall,
    -- celestial.md 4.16: a surface, and under it the two coordinate kinds the celestial script left out. Object
    -- 11's counter was 1.
    step 1 "RMCObject:rmcobject_open" (celestial 11 plain_request) (opened_as "twRMCObjectIx" 15)
      [celestial_open_event 71 11 15 1 plain_fields],
    step 1 "RMCObject:rmtobject_open" (celestial 15 drum_request) (opened_as "twRMTObjectIx" 20)
      [terrestrial_open_event 15 20 0 (drum_fields 3 at_rest)],
    -- A negative radius faces the centre.
    step 1 "RMCObject:rmtobject_open" (celestial 15 hollow_request) (opened_as "twRMTObjectIx" 21)
      [terrestrial_open_event 15 21 1 (hollow_fields at_rest)],
    step 0 "RMCObject:update" (celestial 15 [])
      (sets [[objectRow (celestial_object 71 11 15 2 32 plain_fields 2)],
             [objectRow (terrestrial_object 15 20 0 16 (drum_fields 3 drum_kept) 0),
              objectRow (terrestrial_object 15 21 0 16 (hollow_fields hollow_kept) 0)]]),
    -- Cartesian coordinates under a celestial parent: a place and nothing else.
    step 1 "RMTObject:transform"
      (terrestrial 20 (transformed (integers [9, 9, 9, 0, 0, 1, 0, 5, 5, 5]) (integer 1) (integers [1, 2, 3]))) ok
      [changeEvent "TRANSFORM" 72 20 0 r#""dp3Position":[9,9,9],"dq4Rotation":[0,0,1,0],"dd3Scale":[5,5,5]"#],
    -- Under a surface any type does.
    step 1 "RMTObject:type" (terrestrial 20 (retyped 0 0 0)) ok
      [changeEvent "TYPE" 72 20 1 r#""bType":0,"bSubtype":0,"bFiction":0"#],
    step 0 "RMTObject:update" (terrestrial 20 [])
      (sets [[objectRow (terrestrial_object 15 20 2 32 (drum_fields 0 drum_moved) 0)], []]),
    -- terrestrial.md 10.8: an object that holds a terrestrial or a physical object is not empty.
    step 1 "RMTObject:rmtobject_close" (terrestrial 5 (close_terrestrial 7 0)) (refusal "6" "twRMTObjectIx_Close is not empty"),
    step 1 "RMTObject:rmtobject_close" (terrestrial 5 (close_terrestrial 0 1)) (refusal "5" "twRMTObjectIx_Close is invalid"),
    step 1 "RMTObject:rmtobject_close" (terrestrial 5 (close_terrestrial 99 1)) (refusal "-1" "Failed to delete RMTObject"),
    step 2 "RMTObject:rmtobject_close" (terrestrial 5 (close_terrestrial 7 1)) rights,
    step 0 "RMTObject:rmtobject_close" (terrestrial 5 (close_terrestrial 7 1)) nobody,
    step 1 "RMTObject:rmtobject_close" (terrestrial 99 (close_terrestrial 7 1)) unknown_terrestrial,
    -- Object 18 is a parcel again and holds a physical object.
    step 1 "RMTObject:type" (terrestrial 18 (retyped 11 0 0)) ok
      [changeEvent "TYPE" 72 18 4 r#""bType":11,"bSubtype":0,"bFiction":0"#],
    step 1 "RMTObject:rmpobject_open" (terrestrial 18 (plainObject "Lamp")) (opened 12) [openEvent 72 18 12 5 lamp_fields],
    step 1 "RMTObject:rmtobject_close" (terrestrial 8 (close_terrestrial 18 0)) (refusal "6" "twRMTObjectIx_Close is not empty"),
    -- One event for all that goes: object 8, the two objects under it, and the physical object under one of
    -- them. Object 7's counter was 4.
    step 1 "RMTObject:rmtobject_close" (terrestrial 7 (close_terrestrial 8 1)) ok [terrestrial_close_under 72 7 8 4],
    step 0 "RMPObject:update" (physical 12 []) (refusal "3" "PObject does not exist"),
    step 0 "RMTObject:update" (terrestrial 18 []) (refusal "3" "TObject does not exist"),
    -- terrestrial.md 14, second list, item 4: an object can close itself.
    step 1 "RMTObject:rmtobject_close" (terrestrial 15 (close_terrestrial 15 0)) ok [terrestrial_close_under 72 15 15 0],
    -- A close through an object that is not the parent: the event is on the object named, whose counter was 1.
    step 1 "RMTObject:rmtobject_close" (terrestrial 10 (close_terrestrial 16 0)) ok [terrestrial_close_under 72 10 16 1],
    -- root.md 6.7.
    step 1 "RMRoot:rmtobject_close" (root (close_terrestrial 5 0)) (refusal "6" "twRMTObjectIx_Close is not empty"),
    step 1 "RMRoot:rmtobject_close" (root (close_terrestrial 0 1)) (refusal "5" "twRMTObjectIx_Close is invalid"),
    step 1 "RMRoot:rmtobject_close" (root (close_terrestrial 99 1)) (refusal "-1" "Failed to delete RMTObject"),
    step 2 "RMRoot:rmtobject_close" (root (close_terrestrial 6 0)) rights,
    step 0 "RMRoot:rmtobject_close" (root (close_terrestrial 6 0)) nobody,
    -- root.md 9 B3: the event's type is in upper case. The root's counter was 17.
    step 1 "RMRoot:rmtobject_close" (root (close_terrestrial 6 0)) ok [terrestrial_close_under 70 1 6 17],
    -- A close through the root of an object that is not its child.
    step 1 "RMRoot:rmtobject_close" (root (close_terrestrial 13 0)) ok [terrestrial_close_under 70 1 13 18],
    step 1 "RMCObject:rmtobject_close" (celestial 15 (close_terrestrial 21 0)) ok [terrestrial_close_event 15 21 2],
    step 1 "RMRoot:rmtobject_close" (root (close_terrestrial 5 1)) ok [terrestrial_close_under 70 1 5 19],
    step 0 "subscribe" (subscription (integer 72) 7) (refusal "3" "TObject does not exist"),
    step 0 "RMCObject:update" (celestial 15 [])
      (sets [[objectRow (celestial_object 71 11 15 3 32 plain_fields 1)],
             [objectRow (terrestrial_object 15 20 2 16 (drum_fields 0 drum_moved) 0)]]),
    step 0 "RMRoot:update" (root [])
      (sets [[objectRow (rootObject 20 "World")],
             [objectRow (celestial_object 70 1 11 2 16 sirius_system_fields 1),
              objectRow (celestial_object 70 1 14 0 16 vega_fields 0)],
             [], []]) ]

/-! ## The steps a real database settled

The steps go on from the map the third script leaves: root 1 with its counter at 20; celestial objects 11, 14 and
15; terrestrial object 20, `Drum`, under 15, at (1, 2, 3); and physical objects 5 and 6, each above the other.
These were added after the script was replayed on the stock procedures in a MySQL 8.0 server under its default
mode, and each of them was held against what that server answered.

Terrestrial objects under 20 once it has its new transform, each placed so that its origin in the top frame is
on an axis: 22 `Skin` at (2, 0, 0), 23 `Side` at (0, 2, 0), 24 `Shell` at (-2, 0, 0) and 25 `Navel` at the
centre. Celestial object 16, `Last`, is under the root, and physical object 13 is opened and closed. -/

def most_negative : Json := text "-9223372036854775808"

def drum_turned : String := r#""dp3Position":[4,5,6],"dq4Rotation":[0,0,1,0],"dd3Scale":[2,4,8]"#
/-- The transform read back from the matrix of a half turn about Z and a scale of (2, 4, 8). The matrix has -2,
-4 and 8 down its diagonal, and the rotation is read from it with the scale still in it (`matrix.md` 5): the
diagonal adds to more than nothing, so the first branch is taken, and it gives no turn at all. -/
def drum_turned_kept : String := r#""dp3Position":[4,5,6],"dq4Rotation":[0,0,0,1],"dd3Scale":[2,4,8]"#

/-- A request for an object under `Drum` whose own Z is -0.75. -/
def under_drum (name : String) (x y : String) : List (String × Json) :=
  new_terrestrial (text name) 3
    [number x, number y, number "-0.75", integer 0, integer 0, integer 0, integer 1, integer 1, integer 1, integer 1]
    (integers [1, 1, 1]) [0, 0, 0, 0] (integer 0) no_coordinates

def under_drum_fields (name x y : String) : String :=
  terrestrial_fields 3 name
    (r#""dp3Position":["# ++ x ++ "," ++ y ++ r#",-0.75],"dq4Rotation":[0,0,0,1],"dd3Scale":[1,1,1]"#) "1,1,1" no_flags

def skin_fields : String := under_drum_fields "Skin" "1" "1.25"
def side_fields : String := under_drum_fields "Side" "2" "0.75"
def shell_fields : String := under_drum_fields "Shell" "3" "1.25"
def navel_fields : String := under_drum_fields "Navel" "2" "1.25"

def drum_row (counter : Nat) (rest : String) : String := terrestrial_search_row 71 15 20 counter "Drum" 0 0 rest
def skin_row (rest : String) : String := terrestrial_search_row 72 20 22 0 "Skin" 3 0 rest
def side_row (rest : String) : String := terrestrial_search_row 72 20 23 0 "Side" 3 0 rest
def shell_row (rest : String) : String := terrestrial_search_row 72 20 24 0 "Shell" 3 0 rest
def navel_row (rest : String) : String := terrestrial_search_row 72 20 25 0 "Navel" 3 0 rest

def last_fields : String := celestial_fields 9 0 "Last" at_origin unturned system_bound plain_resource no_properties
def last_request : List (String × Json) := replaced system_request [("Name_wsRMCObjectId", text "Last")]
def spare_fields : String := plainFields "Spare" "150,150,150" ""

def settled_script : List Step :=
  [ -- matrix.md 6.3: a transform writes the object's matrix and the inverse of it. Object 20's counter was 2.
    step 1 "RMTObject:transform"
      (terrestrial 20 (transformed (integers [4, 5, 6, 0, 0, 1, 0, 2, 4, 8]) (integer 0) no_coordinates)) ok
      [changeEvent "TRANSFORM" 72 20 2 drum_turned],
    -- An object opened under it is kept as its matrix in the top frame times the parent's inverse: with the
    -- inverse the transform just wrote, that is the transform sent. An inverse left as it was would give
    -- another.
    step 1 "RMTObject:rmtobject_open" (terrestrial 20 (under_drum "Skin" "1" "1.25")) (opened_as "twRMTObjectIx" 22)
      [terrestrial_open_under 72 20 22 3 skin_fields],
    step 0 "RMTObject:update" (terrestrial 22 [])
      (sets [[objectRow (terrestrial_object_under 72 20 22 0 32 skin_fields 0)], []]),
    step 1 "RMTObject:rmtobject_open" (terrestrial 20 (under_drum "Side" "2" "0.75")) (opened_as "twRMTObjectIx" 23)
      [terrestrial_open_under 72 20 23 4 side_fields],
    step 1 "RMTObject:rmtobject_open" (terrestrial 20 (under_drum "Shell" "3" "1.25")) (opened_as "twRMTObjectIx" 24)
      [terrestrial_open_under 72 20 24 5 shell_fields],
    step 0 "RMTObject:update" (terrestrial 20 [])
      (sets [[objectRow (terrestrial_object 15 20 6 32 (drum_fields 0 drum_turned_kept) 3)],
             [objectRow (terrestrial_object_under 72 20 22 0 16 skin_fields 0),
              objectRow (terrestrial_object_under 72 20 23 0 16 side_fields 0),
              objectRow (terrestrial_object_under 72 20 24 0 16 shell_fields 0)]]),
    -- search.md 3.2: from the place (2, 0, 0), put on the sphere at (6371000, 0, 0), the three are at the place,
    -- a quarter of the way round and half of the way round.
    step 0 "RMTObject:search" (searching_terrestrial (integer 20) (integers [2, 0, 0]) (text "s"))
      (sets [[skin_row (placed 0 "0.00390625" "0"), side_row (placed 1 "0.00390625" "10007543.398010284"),
              shell_row (placed 2 "0.00390625" "20015086.79602057")],
             [drum_row 6 (over 0 1), drum_row 6 (over 1 1), drum_row 6 (over 2 1)]]),
    -- An object whose origin is the centre has nowhere to be put on the sphere. Measured: the search from a
    -- place that would measure to it is refused, and the search from nowhere is not.
    step 1 "RMTObject:rmtobject_open" (terrestrial 20 (under_drum "Navel" "2" "1.25")) (opened_as "twRMTObjectIx" 25)
      [terrestrial_open_under 72 20 25 6 navel_fields],
    step 0 "RMTObject:search" (searching_terrestrial (integer 20) (integers [2, 0, 0]) (text "%")) noCall,
    step 0 "RMTObject:search" (searching_terrestrial (integer 20) (integers [2, 0, 0]) (text "s"))
      (sets [[skin_row (placed 0 "0.00390625" "0"), side_row (placed 1 "0.00390625" "10007543.398010284"),
              shell_row (placed 2 "0.00390625" "20015086.79602057")],
             [drum_row 7 (over 0 1), drum_row 7 (over 1 1), drum_row 7 (over 2 1)]]),
    step 0 "RMTObject:search" (searching_terrestrial (integer 20) nowhere (text "%"))
      (sets [[navel_row (placed 0 "0.00390625" radius), shell_row (placed 1 "0.00390625" radius),
              side_row (placed 2 "0.00390625" radius), skin_row (placed 3 "0.00390625" radius)],
             [drum_row 7 (over 0 1), drum_row 7 (over 1 1), drum_row 7 (over 2 1), drum_row 7 (over 3 1)]]),
    -- celestial.md 3.2, measured: the most negative period has no size, and the stock database holds it only when
    -- it is sent as a string. Under rule 8 a string is no number, so it reaches no procedure: as a string it is
    -- refused for its type, and as a number before anything is looked at.
    step 1 "RMCObject:spin" (celestial 11 (spinning most_negative (integer 0) nowhere)) noCall,
    step 1 "RMCObject:spin" (celestial 11 (spinning most_negative .null nowhere)) noCall,
    step 1 "RMCObject:spin" (celestial 11 (spinning (integer (-9223372036854775808)) .null nowhere)) noCall,
    step 1 "RMCObject:orbit"
      (celestial 11 (orbiting most_negative (integer 0) (integer 1) (integer 1) nowhere (integers [0, 0]))) noCall,
    -- An open that makes no call uses no index: the next is 16. The root's counter was 20.
    step 1 "RMRoot:rmcobject_open" (root (replaced last_request [("Orbit_Spin_dttxPeriod", most_negative)])) noCall,
    step 1 "RMRoot:rmcobject_open" (root last_request) (opened_as "twRMCObjectIx" 16)
      [celestial_open_event 70 1 16 20 last_fields],
    -- celestial.md 2.2, measured: a colour that is exactly a half goes to the even whole number.
    step 1 "RMCObject:properties"
      (celestial 16 (with_properties [integer 0, integer 0, number "2.5", integer (-1), integer (-1)])) ok
      [changeEvent "PROPERTIES" 71 16 0 r#""fMass":0,"fGravity":0,"rgbColor":"000002","dp3Position":[0,0,0]"#],
    step 1 "RMCObject:properties"
      (celestial 16 (with_properties [integer 0, integer 0, number "3.5", integer (-1), integer (-1)])) ok
      [changeEvent "PROPERTIES" 71 16 1 r#""fMass":0,"fGravity":0,"rgbColor":"000004","dp3Position":[0,0,0]"#],
    -- physical.md 8 U1: a close through an object that is not the parent; the event is on the object named,
    -- whose counter was 1. The root's was 21.
    step 1 "RMRoot:rmpobject_open" (root (plainObject "Spare")) (opened 13) [openEvent 70 1 13 21 spare_fields],
    step 1 "RMPObject:rmpobject_close" (physical 5 (close 13 0)) ok [closeEvent 73 5 13 1],
    step 0 "RMPObject:update" (physical 13 []) (refusal "3" "PObject does not exist"),
    -- The two objects that are each above the other: not empty, and not to be closed with all under them.
    step 1 "RMRoot:rmpobject_close" (root (close 5 0)) (refusal "6" "twRMPObjectIx_Close is not empty"),
    step 1 "RMRoot:rmpobject_close" (root (close 6 1)) noCall,
    step 0 "RMRoot:update" (root [])
      (sets [[objectRow (rootObject 22 "World")],
             [objectRow (celestial_object 70 1 11 2 16 sirius_system_fields 1),
              objectRow (celestial_object 70 1 14 0 16 vega_fields 0),
              objectRow (celestial_object 70 1 16 2 16
                (celestial_fields 9 0 "Last" at_origin unturned system_bound plain_resource
                  r#""fMass":0,"fGravity":0,"rgbColor":"000004""#) 0)],
             [], []]) ]

/-! ## The script after rule 8 of `design/stock/README.md`

A member's type is the one JavaScript's `typeof` gives it. Most steps here send one member of the wrong type in a
request that is otherwise good, and each is answered as a call that is never made. The others send a null or
leave a member out, which is answered as it was before the rule. Nothing changes: the reads at the end show each
object as the steps before left it.

The objects are root 1, celestial object 16 `Last`, terrestrial object 20 `Drum` and physical object 5 `Outer`.
The session of the `login` steps is nobody when they begin. -/

/-- What is not a number, sent where a double is wanted: a text that writes a number, one with a space before
it, the empty text, a boolean, an array and an object. -/
def not_numbers : List Json :=
  [text "2.5", text " 2", text "", .boolean true, .array [integer 2], .object [("value", integer 2)]]

/-- What is not a string, sent where a text is wanted: a number, a boolean and an array. -/
def not_strings : List Json := [integer 5, .boolean false, .array [text "Five"]]

def unmade (persona : Int) (action : String) (requests : List (List (String × Json))) : List Step :=
  requests.map fun data => step persona action data noCall

def one_bound (value : Json) : List (String × Json) := boundNames.zip [value, integer 1, integer 1]

def typed_script : List Step :=
  -- The root: a whole number, a double, a text.
  [step 1 "RMRoot:owner" (root (owned (text "2"))) noCall] ++
  unmade 1 "RMRoot:rmpobject_open"
    (not_numbers.map fun value => root (replaced (plainObject "Typed") [("Bound_dX", value)])) ++
  unmade 1 "RMRoot:name" (not_strings.map fun value => root [("Name_wsRMRootId", value)]) ++
  -- A null is still the procedure's to name, and a missing member still makes no call.
  [step 1 "RMRoot:owner" (root (owned .null)) (refusal "21" "Owner_twRPersonaIx is NULL"),
   step 1 "RMRoot:owner" (root []) noCall,
   step 1 "RMRoot:name" (root [("Name_wsRMRootId", .null)]) (refusal "21" "Name_wsRMRootId is NULL"),
   step 1 "RMRoot:name" (root []) noCall] ++
  -- A celestial object.
  [step 1 "RMCObject:owner" (celestial 16 (owned (text "2"))) noCall] ++
  unmade 1 "RMCObject:bound" (not_numbers.map fun value => celestial 16 (one_bound value)) ++
  unmade 1 "RMCObject:name" (not_strings.map fun value => celestial 16 (celestial_named value)) ++
  [step 0 "RMCObject:search" (searching (integer 16) (integer 5)) noCall,
   step 0 "RMCObject:update" [("twRMCObjectIx", text "16")] noCall] ++
  -- A terrestrial object.
  [step 1 "RMTObject:owner" (terrestrial 20 (owned (text "2"))) noCall] ++
  unmade 1 "RMTObject:bound" (not_numbers.map fun value => terrestrial 20 (one_bound value)) ++
  unmade 1 "RMTObject:name" (not_strings.map fun value => terrestrial 20 (terrestrial_named value)) ++
  [step 0 "RMTObject:search" (searching_terrestrial (integer 20) nowhere (integer 5)) noCall,
   step 0 "RMTObject:search" (searching_terrestrial (integer 20) [text "2", integer 0, integer 0] (text "s")) noCall,
   step 0 "RMTObject:update" [("twRMTObjectIx", text "20")] noCall] ++
  -- A physical object.
  [step 1 "RMPObject:owner" (physical 5 (owned (text "2"))) noCall] ++
  unmade 1 "RMPObject:bound" (not_numbers.map fun value => physical 5 (one_bound value)) ++
  unmade 1 "RMPObject:name" (not_strings.map fun value => physical 5 (named value)) ++
  [step 1 "RMPObject:resource" (physical 5 (resourced (text "7") (text "") (text ""))) noCall,
   step 1 "RMPObject:resource" (physical 5 (resourced (integer 7) (integer 5) (text ""))) noCall,
   step 1 "RMPObject:resource" (physical 5 (resourced (integer 7) (text "") (number "1e21"))) noCall] ++
  -- The session's own actions. `subscribe` answers a class that is none of the four without a result set, and
  -- an index that is no number as the read it runs does. `login` takes the key as a string alone.
  ([text "73", text " 73", text "", .boolean true, .array [integer 73], .object [("value", integer 73)]].map
    fun value => step 0 "subscribe" (subscription value 5) r#"{"nResult":-1}"#) ++
  [step 0 "subscribe" [("wClass_Object", integer 73), ("twObjectIx", text "5")] noCall,
   step 0 "subscribe" [("wClass_Object", integer 73), ("twObjectIx", .boolean true)] noCall,
   step 0 "subscribe" [("wClass_Object", .null), ("twObjectIx", integer 5)] r#"{"nResult":-1}"#,
   step 0 "subscribe" [("twObjectIx", integer 5)] r#"{"nResult":-1}"#,
   step 0 "subscribe" [("wClass_Object", integer 73), ("twObjectIx", .null)] (refusal "2" "PObject is invalid")] ++
  ([integer 5, .boolean true, .array [text "gate-key"]].map
    fun value => session_step 0 "login" (token value) r#"{"nResult":-1}"# none) ++
  -- Nothing was changed: each object as it was left. Object 5's counter was 2, object 20's 7, the root's 22.
  [step 0 "RMPObject:update" (physical 5 [])
     (sets [[objectRow (physicalObject 73 6 5 2 32 outerFields 1)], [objectRow (physicalObject 73 5 6 1 16 innerFields 1)]]),
   step 0 "RMCObject:update" (celestial 16 [])
     (sets [[objectRow (celestial_object 70 1 16 2 32
               (celestial_fields 9 0 "Last" at_origin unturned system_bound plain_resource
                 r#""fMass":0,"fGravity":0,"rgbColor":"000004""#) 0)], []]),
   step 0 "RMTObject:update" (terrestrial 20 [])
     (sets [[objectRow (terrestrial_object 15 20 7 32 (drum_fields 0 drum_turned_kept) 4)],
            [objectRow (terrestrial_object_under 72 20 22 0 16 skin_fields 0),
             objectRow (terrestrial_object_under 72 20 23 0 16 side_fields 0),
             objectRow (terrestrial_object_under 72 20 24 0 16 shell_fields 0),
             objectRow (terrestrial_object_under 72 20 25 0 16 navel_fields 0)]]),
   step 0 "RMRoot:update" (root [])
     (sets [[objectRow (rootObject 22 "World")],
            [objectRow (celestial_object 70 1 11 2 16 sirius_system_fields 1),
             objectRow (celestial_object 70 1 14 0 16 vega_fields 0),
             objectRow (celestial_object 70 1 16 2 16
               (celestial_fields 9 0 "Last" at_origin unturned system_bound plain_resource
                 r#""fMass":0,"fGravity":0,"rgbColor":"000004""#) 0)],
            [], []])]

def script : List Step :=
  physical_script ++ celestial_script ++ terrestrial_script ++ settled_script ++ typed_script

/-- The log's operation numbers after the script, worked by hand: `root.md` 2.3, `physical.md` 1.1,
`celestial.md` 1.4, `terrestrial.md` 0.1. -/
def rootOperations : List Nat := [16, 16, 1, 3, 17, 16, 16, 16, 12, 12, 14, 12, 14, 13, 13, 14, 14, 14, 12, 16]
def physicalOperations : List Nat :=
  [16, 1, 1, 2, 4, 5, 8, 3, 16, 17, 4, 18, 16, 18, 17, 8, 8, 8, 5, 8, 8, 18, 16, 17]
def celestial_operations : List Nat :=
  [11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 1, 1, 3, 4, 4, 7, 8, 8, 8, 8, 21, 21, 22, 17, 19, 18, 19, 18, 18, 17, 23,
   20, 13, 13, 13, 13, 14, 14, 12, 12, 12, 11, 13, 13, 14, 8, 8]
def terrestrial_operations : List Nat :=
  [14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 1, 2, 2, 3, 4, 4, 8, 9, 16, 17, 16, 2, 17, 5, 5, 5, 5, 5, 5, 2, 2,
   16, 15, 15, 15, 5, 14, 14, 14, 14]

/-! ## Planted controls: the model with one defect each. The script must catch every one. -/

/-- The host with one row of a table changed. -/
def with_sine (argument result : String) : Trigonometry :=
  { host_trigonometry with sine := known_result ((argument, result) :: known_sines) }
def with_cosine (argument result : String) : Trigonometry :=
  { host_trigonometry with cosine := known_result ((argument, result) :: known_cosines) }
def with_arcsine (argument result : String) : Trigonometry :=
  { host_trigonometry with arcsine := known_result ((argument, result) :: known_arcsines) }

def planted : List (String × Variant) :=
  [("the rights check removed", { checksRights := false }),
   ("a close of an object with children not refused", { refusesCloseOfNonEmpty := false }),
   ("the event counter not advanced", { advancesCounter := false }),
   ("an event carrying the counter after the increment", { eventCarriesAdvancedCounter := true }),
   ("an open event flagged as a close", { openFlags := eventFlagsClose }),
   ("a child flagged as the object asked for", { childFlags := flagsFull }),
   ("a wrong message for an unknown object", { unknownSuffix := " does not exist" }),
   ("an owner change that queues an event", { ownerChangeQueuesEvent := true }),
   ("an owner change that fails at the push, as the stock text does", { ownerChangeFailsAtPush := true }),
   ("the close event dropped", { queuesCloseEvent := false }),
   ("apostrophes doubled in a stored string, as the stock service does", { doublesApostrophes := true }),
   ("a re-parent that opens before it closes", { reparentOpensBeforeClosing := true }),
   ("a close that leaves the descendants", { deletesDescendants := false }),
   ("validators that stop at the first error", { accumulatesErrors := false }),
   ("a ring's radii sent as they are stored", { celestial_text := { ring_radii_as_stored := true } }),
   ("a star that sends a colour", { celestial_text := { star_sends_color := true } }),
   ("a negative brightness sent", { celestial_text := { negative_brightness_sent := true } }),
   ("a body that sends a position", { celestial_text := { body_sends_position := true } }),
   ("a surface that lists celestial children", { surface_lists_terrestrial_children := false }),
   ("a search of the whole map, as the stock text does", { search_descendants_only := false }),
   ("a search that takes a transport", { search_type_ceiling := 19 }),
   ("a celestial info that answers -1", { celestial_info_result := -1 }),
   ("a negative celestial bound accepted", { refuses_negative_bound := false }),
   ("an empty celestial name refused", { refuses_empty_name := true }),
   ("an attachment point's resource event sent as a Resource", { resource_event_follows_subtype := false }),
   ("properties kept as doubles", { properties_rounded_to_single := false }),
   ("properties that overwrite an orbit's axis", { properties_keep_orbit_axis := false }),
   ("an orbit's axis left as the brightness when the orbit goes", { leaving_orbit_resets_axis := false }),
   ("an orbit's axis kept as doubles", { orbit_axis_stored_single := false }),
   ("a precession accepted on what is no body", { precession_requires_body := false }),
   ("a rotation that must have a length of one", { rotation_requires_unit_length := true }),
   ("a negative scale refused", { refuses_negative_scale := true }),
   ("a celestial type change carried out", { celestial_type_refused := false }),
   ("a new celestial object's placement not checked", { checks_placement_on_open := false }),
   ("a new celestial object's type not held to its parent's", { checks_parent_type_on_open := false }),
   ("a close that does not count terrestrial children", { close_counts_terrestrial_children := false }),
   ("a terrestrial object under what is no surface", { terrestrial_requires_surface := false }),
   ("a terrestrial transform kept as sent", { terrestrial_transform_rewritten := false }),
   ("two cells of a matrix exchanged, as the stock text does", { terrestrial_matrix_exchanges_cells := true }),
   ("a terrestrial close event in mixed case, as the root's stock text has it",
     { terrestrial_close_event_type := "RMTOBJECT_Close" }),
   ("the cosine of a quarter turn taken as zero", { trigonometry := with_cosine "1.5707963267948966" "0" }),
   ("the sine of a half turn taken as zero", { trigonometry := with_sine "3.141592653589793" "0" }),
   ("the arcsine of one taken a digit off", { trigonometry := with_arcsine "1" "1.5707963267948968" }),
   ("a terrestrial object under a root held to a surface", { terrestrial_under_root_needs_surface := true }),
   ("a terrestrial object's type not held to its terrestrial parent's", { terrestrial_type_held_to_parent := false }),
   ("a transform that is not composed with the parent's matrix", { terrestrial_composes_with_parent := false }),
   ("coordinates taken in the parent's frame, as one of the vendor's pages has it",
     { coordinates_in_parent_frame := true }),
   ("a transform kept in the top object's frame under a terrestrial parent", { transform_relative_to_parent := false }),
   ("a transform event that carries the transform kept", { transform_event_carries_kept := true }),
   ("a parcel that lists terrestrial children", { parcel_lists_physical_children := false }),
   ("a terrestrial flag above one accepted", { terrestrial_properties_checked := false }),
   ("a terrestrial subtype changed to or from 255", { subtype_attachment_fixed := false }),
   ("a physical object under what is no parcel", { physical_requires_parcel := false }),
   ("a physical close under a terrestrial object that counts no children, as the stock text does",
     { physical_close_counts_physical_children := false }),
   ("a physical close under a terrestrial object that fails as an update, as the stock text does",
     { physical_close_failure_message := "Failed to update RMTObject" }),
   ("a terrestrial info that answers -1", { terrestrial_info_result := -1 }),
   ("a terrestrial search that takes a sector, as the other dialect's text does",
     { terrestrial_search_takes_sectors := true }),
   ("a terrestrial search that takes no parcel, as the stock text does", { terrestrial_search_takes_parcels := false }),
   ("a terrestrial search numbered from one, as the stock text does", { search_order_base := 1 }),
   ("a terrestrial search that measures nothing from a place, as the stock text does",
     { search_distance_exchanged := true }),
   ("a login that sends no token back", { login_sends_token := false }),
   ("a failed login that ends the session", { failed_login_ends_session := true }),
   ("a logout that leaves the session as it was", { logout_ends_session := false }),
   ("a physical object that is above itself closed with all under it", { close_of_cycle_refused := false }),
   ("an open refused for its colour that uses no index", { failed_open_consumes_index := false }),
   ("a search that puts first an object with no origin, as a mode that is not the stock one does",
     { search_refuses_no_origin := false }),
   ("a string that writes a number taken for the number, as the stock database takes it",
     { numeric_string_taken_as_number := true }),
   ("a number taken for the text JavaScript writes it as, as the model once took it", { number_taken_as_text := true }),
   ("a transform that leaves the inverse matrix as it was", { transform_writes_inverse := false })]

/-! ## Numbers

What the number handling gives against what JavaScript gives, worked by hand: `String(Number(literal))` for the
printing, IEEE-754 for the rest. -/

def shown (defect : NumberDefect) (value : Option Double) : String :=
  match value with
  | some number => number.toJavaScriptWith defect
  | none => "refused"

def truth (holds : Bool) : String := if holds then "true" else "false"

/-- A literal and the text JavaScript prints for it; `refused` where it is not a finite number. -/
def printedLiterals : List (String × String) :=
  [("0", "0"), ("-1.5", "-1.5"), ("150", "150"), ("0.5", "0.5"), ("1e21", "1e+21"), ("1e20", "100000000000000000000"),
   ("123456789012345680000", "123456789012345680000"), ("0.000001", "0.000001"), ("1e-7", "1e-7"),
   ("1.5e-7", "1.5e-7"), ("1.5e300", "1.5e+300"), ("5e-324", "5e-324"), ("6371000", "6371000"),
   ("149598023000", "149598023000"), ("0.7071067811865476", "0.7071067811865476"),
   ("9007199254740991", "9007199254740991"), ("134.65382385253906", "134.65382385253906"),
   ("13.596150933846705", "13.596150933846705"), ("129.60743890149325", "129.60743890149325"),
   ("1.7976931348623157e308", "1.7976931348623157e+308"), ("1.7976931348623158e308", "1.7976931348623157e+308"),
   ("1.7976931348623159e308", "refused"), ("1e400", "refused"), ("123456789.123456789", "123456789.12345679"),
   ("9007199254740993", "9007199254740992"), ("4.9e-324", "5e-324"), ("5.0", "5"), ("5e0", "5"),
   ("2.2250738585072014e-308", "2.2250738585072014e-308"), ("751427.20723", "751427.20723"),
   ("145087.67886", "145087.67886"), ("580.734338694521", "580.734338694521"),
   ("4188.890450536353", "4188.890450536353"), ("50795864152661500", "50795864152661500"),
   ("914438.33223", "914438.33223")]

/-- Each check as its name, what the number handling gives, and what was worked by hand. -/
def numberChecks (defect : NumberDefect) : List (String × String × String) :=
  let read (literal : String) : Option Double := Double.ofDecimalWith defect literal
  let both (left right : String) (operation : Double → Double → Option Double) : Option Double :=
    match read left, read right with
    | some first, some second => operation first second
    | _, _ => none
  let equal (left right : Option Double) : Bool := left.isSome && left == right
  printedLiterals.map (fun (literal, expected) => (literal, shown defect (read literal), expected)) ++
  [("0.1 + 0.2", shown defect (both "0.1" "0.2" Double.add), "0.30000000000000004"),
   ("0.3 - 0.1", shown defect (both "0.3" "0.1" Double.subtract), "0.19999999999999998"),
   ("0.1 * 3", shown defect (both "0.1" "3" Double.multiply), "0.30000000000000004"),
   ("1 / 3", shown defect (both "1" "3" Double.divide), "0.3333333333333333"),
   ("1 / 3 * 3", shown defect ((both "1" "3" Double.divide).bind fun third => (read "3").bind (Double.multiply third)), "1"),
   ("1 / 0", shown defect (both "1" "0" Double.divide), "refused"),
   ("the largest double doubled", shown defect (both "1.7976931348623157e308" "2" Double.multiply), "refused"),
   ("the square root of 2", shown defect ((read "2").bind Double.squareRoot), "1.4142135623730951"),
   ("the square root of 0.25", shown defect ((read "0.25").bind Double.squareRoot), "0.5"),
   ("the square root of -1", shown defect ((read "-1").bind Double.squareRoot), "refused"),
   ("1.5 negated", shown defect ((read "1.5").map Double.negate), "-1.5"),
   ("2 to the -1074", shown defect (Double.round (twoToThe (-1074))), "5e-324"),
   ("the largest double", shown defect (Double.round (((2 ^ 53 - 1 : Nat) : Rat) * twoToThe 971)), "1.7976931348623157e+308"),
   ("0.1 is 3602879701896397 / 2^55", truth ((read "0.1").map (·.value) == some (mkRat 3602879701896397 (2 ^ 55))), "true"),
   ("9007199254740993 is 9007199254740992", truth (equal (read "9007199254740993") (some (Double.ofInt 9007199254740992))), "true"),
   ("4.9e-324 is 5e-324", truth (equal (read "4.9e-324") (read "5e-324")), "true"),
   ("0.1 + 0.2 is 0.3", truth (equal (both "0.1" "0.2" Double.add) (read "0.3")), "false"),
   ("0.1 is below 0.2", truth ((both "0.1" "0.2" fun left right => some (Double.ofInt (if left.compare right == .lt then 1 else 0))) == some (Double.ofInt 1)), "true"),
   ("5, 5.0 and 5e0 are one safe integer",
     truth (equal (read "5.0") (read "5") && equal (read "5e0") (read "5") && ((read "5.0").map Double.isSafeInteger == some true)), "true"),
   ("2^53 is a safe integer", truth ((read "9007199254740992").map Double.isSafeInteger == some true), "false"),
   ("0.5 is a safe integer", truth ((read "0.5").map Double.isSafeInteger == some true), "false")] ++
  -- root.md 3.3: a single as the stock database writes it, read as JavaScript reads that text.
  [("0.1", "0.1"), ("9.81", "9.81"), ("0.3333333333333333", "0.33333334"), ("16777215", "16777215"),
   ("5.972e24", "5.972e+24"), ("-2.5", "-2.5"), ("0.3", "0.3"), ("16777217", "16777216"),
   ("0.123456789", "0.12345679"), ("1e39", "refused"), ("0", "0")].map (fun (literal, expected) =>
    (s!"the single nearest {literal}, as sent",
      shown defect (((read literal).bind Double.to_single).map Double.single_sent), expected)) ++
  [("the single nearest 0.1, widened", shown defect ((read "0.1").bind Double.to_single), "0.10000000149011612"),
   ("the single nearest 5772.4, widened", shown defect ((read "5772.4").bind Double.to_single), "5772.39990234375"),
   ("the largest single", shown defect ((read "3.4028235e38").bind Double.to_single), "3.4028234663852886e+38"),
   ("the smallest single", shown defect ((read "1e-45").bind Double.to_single), "1.401298464324817e-45"),
   ("2.5, 3.5 and -2.5 to the even whole number",
     toString ((["2.5", "3.5", "-2.5"].filterMap read).map Double.rounded_half_even), "[2, 4, -2]")]

/-- The number handling with one defect each. Some check above must catch every one. -/
def plantedNumbers : List (String × NumberDefect) :=
  [("a printer that truncates where it should round", { truncatingPrinter := true }),
   ("a literal's tie rounded away from even", { tiesAwayFromEven := true }),
   ("a printer that always writes 17 digits", { seventeenDigits := true })]

/-! ## The rows of sine, cosine and arcsine

`rows_unproved` proves every row of the three tables from a series. These are rows a digit off, which the same
proof must refuse: a proof that passes them proves nothing. -/

def unproved_controls : List (String × Bool) :=
  let read (literal : String) : Double := (Double.ofDecimal literal).getD Double.zero
  [("the sine of a sixth of a turn a digit up", sine_row_holds (read "0.5235987755982988") (read "0.5")),
   ("the cosine of a quarter turn taken as zero", cosine_row_holds (read "1.5707963267948966") (read "0")),
   ("the cosine of a quarter turn a digit off",
     cosine_row_holds (read "1.5707963267948966") (read "6.123233995736767e-17")),
   ("the sine of a half turn taken as zero", sine_row_holds (read "3.141592653589793") (read "0")),
   ("the arcsine of a quarter turn's chord a digit up",
     arcsine_row_holds (read "0.7071067811865475") (read "0.7853981633974483")),
   ("the arcsine of one a digit up", arcsine_row_holds (read "1") (read "1.5707963267948968"))]

/-! ## Every stock action, from the handler tables of `service.md` section 1 -/

def baseActions : List String := ["subscribe", "unsubscribe"]

def rootActions : List String :=
  ["update", "name", "owner", "rmcobject_close", "rmcobject_open", "rmpobject_close", "rmpobject_open",
   "rmtobject_close", "rmtobject_open"]

def celestialActions : List String :=
  ["update", "search", "info", "bound", "name", "orbit", "owner", "properties", "resource", "rmcobject_close",
   "rmcobject_open", "rmtobject_close", "rmtobject_open", "position", "precession", "ring", "rotation", "scale",
   "spin", "type"]

def terrestrialActions : List String :=
  ["update", "search", "info", "bound", "name", "owner", "properties", "resource", "rmpobject_close",
   "rmpobject_open", "rmtobject_close", "rmtobject_open", "transform", "type"]

def physicalActions : List String :=
  ["update", "info", "bound", "name", "owner", "resource", "rmpobject_close", "rmpobject_open", "parent",
   "transform", "type"]

def sessionActions : List String := ["login", "logout"]

def handlerActions : List String :=
  baseActions ++ rootActions.map ("RMRoot:" ++ ·) ++ celestialActions.map ("RMCObject:" ++ ·) ++
  terrestrialActions.map ("RMTObject:" ++ ·) ++ physicalActions.map ("RMPObject:" ++ ·)

/-- The actions of the celestial slice: every celestial action, and the root's that open and close a celestial
object. -/
def celestial_slice : List String :=
  ["rmcobject_close", "rmcobject_open"].map ("RMRoot:" ++ ·) ++ celestialActions.map ("RMCObject:" ++ ·)

/-- The actions of the terrestrial slice: every terrestrial action, the root's that open and close a terrestrial
object, and the two of the session. -/
def terrestrial_slice : List String :=
  ["rmtobject_close", "rmtobject_open"].map ("RMRoot:" ++ ·) ++ terrestrialActions.map ("RMTObject:" ++ ·) ++
  sessionActions

/-- The actions modelled: every physical action and the root's that touch the same objects, then the celestial
slice and the terrestrial slice. -/
def slice : List String :=
  baseActions ++ ["update", "name", "owner", "rmpobject_close", "rmpobject_open"].map ("RMRoot:" ++ ·) ++
  physicalActions.map ("RMPObject:" ++ ·) ++ celestial_slice ++ terrestrial_slice

def exhaustivenessFaults : List String :=
  let listed := actions.map (·.1)
  (if [baseActions.length, rootActions.length, celestialActions.length, terrestrialActions.length,
       physicalActions.length] != [2, 9, 20, 14, 11] then ["the handler lists are not 2, 9, 20, 14 and 11 actions"]
   else []) ++
  ((handlerActions ++ sessionActions).filter (!listed.contains ·)).map (fun name => s!"{name} is missing from the model's list") ++
  (listed.filter (!(handlerActions ++ sessionActions).contains ·)).map (fun name => s!"{name} is no stock action") ++
  (if listed.length != 58 || listed.eraseDups.length != 58 then ["the model's list is not 58 different actions"] else []) ++
  actions.filterMap (fun (name, modelled) =>
    if (run stock seed 1 name []).isSome != modelled then some s!"{name} is marked wrongly" else none) ++
  actions.filterMap (fun (name, modelled) =>
    if modelled != slice.contains name then some s!"{name} is not marked as the slice has it" else none) ++
  (slice.filter fun name => !script.any (·.action == name)).map (fun name => s!"{name} is in no step of the script")

/-! ## Replay -/

/-- One character that canonical JSON never holds unescaped, between the texts a step pushes. -/
def pushedSeparator : String := "\x1e"

def pushedBy (outcome : Outcome) : List String := outcome.recover.toList ++ outcome.events

/-- Runs the script on the seed. Gives what did not hold, the final map, and the gold lines. -/
def replay (variant : Variant) : List String × Map × List String := Id.run do
  let mut map := seed
  let mut faults : List String := []
  let mut lines : List String := []
  let mut number := 0
  for entry in script do
    number := number + 1
    match run variant map entry.persona entry.action entry.data with
    | none => faults := faults ++ [s!"step {number} {entry.action}: the model does not run it"]
    | some outcome =>
      if outcome.acknowledgement != entry.acknowledgement then
        faults := faults ++ [s!"step {number} {entry.action}: acknowledged {outcome.acknowledgement}, expected {entry.acknowledgement}"]
      if pushedBy outcome != entry.pushed then
        faults := faults ++ [s!"step {number} {entry.action}: pushed {pushedBy outcome}, expected {entry.pushed}"]
      if outcome.persona != entry.persona_after then
        faults := faults ++ [s!"step {number} {entry.action}: the session is left {outcome.persona}, expected {entry.persona_after}"]
      -- A refusal keeps nothing but an index the database has used on the way to it.
      if outcome.result != 0 &&
          (!({ outcome.map with next_celestial_index := map.next_celestial_index } == map) || !outcome.events.isEmpty) then
        faults := faults ++ [s!"step {number} {entry.action}: a refusal left a trace"]
      let columns := [toString entry.persona, entry.action, (Json.object entry.data).render, outcome.acknowledgement,
                      pushedSeparator.intercalate (pushedBy outcome)]
      if columns.any fun column => column.contains '\t' || column.contains '\n' then
        faults := faults ++ [s!"step {number} {entry.action}: a column holds a tab or a line end"]
      if (outcome.acknowledgement :: pushedBy outcome).any fun pushed => pushed.contains '\x1e' then
        faults := faults ++ [s!"step {number} {entry.action}: a text holds the separator"]
      lines := lines ++ ["\t".intercalate columns ++ "\n"]
      map := outcome.map
  return (faults, map, lines)

/-- The actions at whose own steps a variant gives another answer than the one worked by hand, each step run on
the map the model itself leaves before it: a defect is laid to an action only where it shows at that action,
and not where a map already wrong makes a later step differ. -/
def caught_at (variant : Variant) : List String := Id.run do
  let mut map := seed
  let mut actions : List String := []
  for entry in script do
    let differs :=
      match run variant map entry.persona entry.action entry.data with
      | none => true
      | some outcome =>
        outcome.acknowledgement != entry.acknowledgement || pushedBy outcome != entry.pushed ||
          outcome.persona != entry.persona_after
    if differs && !actions.contains entry.action then actions := actions ++ [entry.action]
    match run stock map entry.persona entry.action entry.data with
    | some outcome => map := outcome.map
    | none => pure ()
  return actions

/-- Each action of a slice with the planted controls caught at its own steps. -/
def controls_of (actions : List String) : List (String × List String) :=
  let caught := planted.map fun (name, variant) => (name, caught_at variant)
  actions.map fun action => (action, (caught.filter fun (_, caught_actions) => caught_actions.contains action).map (·.1))

def celestial_controls : List (String × List String) := controls_of celestial_slice
def terrestrial_controls : List (String × List String) := controls_of terrestrial_slice

def goldHeader : String :=
  "# Generated by spatial_fabric_procedures from fdbserver/spatial_fabric/lean. Do not edit: change the model and\n" ++
  "# print again. One step a line, run in order on a map that starts as the stock seed (root 1 named Root, owner 1,\n" ++
  "# persona 1 the only administrator). Five columns with a tab between: persona, action, data, acknowledgement,\n" ++
  "# pushed. Persona 0 has not logged in; persona 2 is no administrator. Every text is canonical JSON. `pushed` is\n" ++
  "# what the step sends besides its acknowledgement, in order: its refresh events, or for a subscribe that succeeds\n" ++
  "# its one recover payload. The texts in it are joined by the one character U+001E (record separator), which\n" ++
  "# canonical JSON never holds unescaped. It is empty when nothing is pushed.\n" ++
  "# The steps of login and logout are one session's, in order, and the persona of each is the one that session has\n" ++
  "# by then: a login answered with nResult 0 leaves it persona 1, a logout leaves it persona 0, and nothing else\n" ++
  "# changes it. The key the script logs in with is gate-key.\n" ++
  "# A sine, a cosine and an arcsine are the host's, each the double nearest the true value. The script asks for a\n" ++
  "# sine and a cosine at the radians of 0, 30, 60, 90 and 180 degrees, and for an arcsine at 0, 0.7071067811865475\n" ++
  "# and 1.\n"

def main (arguments : List String) : IO UInt32 := do
  let directory := arguments.headD "out"
  let mut failed := false
  let (faults, finalMap, lines) := replay stock
  for fault in faults do
    IO.eprintln s!"FAIL    {fault}"
    failed := true
  if finalMap.rootLog.map (·.operation) != rootOperations || finalMap.physicalLog.map (·.operation) != physicalOperations ||
      finalMap.celestial_log.map (·.operation) != celestial_operations ||
      finalMap.terrestrial_log.map (·.operation) != terrestrial_operations then
    IO.eprintln "FAIL    the log's operations are not the ones worked by hand"
    IO.eprintln s!"        root {finalMap.rootLog.map (·.operation)}"
    IO.eprintln s!"        physical {finalMap.physicalLog.map (·.operation)}"
    IO.eprintln s!"        celestial {finalMap.celestial_log.map (·.operation)}"
    IO.eprintln s!"        terrestrial {finalMap.terrestrial_log.map (·.operation)}"
    failed := true
  for (name, variant) in planted do
    if (replay variant).1.isEmpty then
      IO.eprintln s!"CONTROL PASSED (it must not): {name}"
      failed := true
  for (name, got, expected) in numberChecks {} do
    if got != expected then
      IO.eprintln s!"FAIL    number: {name} gives {got}, expected {expected}"
      failed := true
  for (name, defect) in plantedNumbers do
    if (numberChecks defect).all fun (_, got, expected) => got == expected then
      IO.eprintln s!"CONTROL PASSED (it must not): {name}"
      failed := true
  for fault in exhaustivenessFaults do
    IO.eprintln s!"FAIL    {fault}"
    failed := true
  for (action, controls) in celestial_controls ++ terrestrial_controls do
    if controls.isEmpty then
      IO.eprintln s!"FAIL    {action}: no planted control is caught at a step of its own"
      failed := true
  for row in rows_unproved do
    IO.eprintln s!"FAIL    {row} is not proved to be the double nearest the true value"
    failed := true
  for (name, holds) in unproved_controls do
    if holds then
      IO.eprintln s!"CONTROL PASSED (it must not): {name}"
      failed := true
  if failed then
    IO.eprintln "SPATIAL_FABRIC_PROCEDURES_FAIL"
    return 1
  IO.FS.createDirAll directory
  IO.FS.writeFile s!"{directory}/procedures_gold.txt" (goldHeader ++ String.join lines)
  let modelled := (actions.filter (·.2)).length
  IO.println s!"spatial_fabric_procedures: {(numberChecks {}).length} number checks hold, {plantedNumbers.length} planted number controls caught"
  IO.println s!"spatial_fabric_procedures: {script.length} hand-worked steps hold, {planted.length} planted controls caught, {lines.length} gold steps printed, {modelled} of {actions.length} stock actions modelled"
  IO.println s!"spatial_fabric_procedures: {celestial_controls.length} celestial actions each have a planted control caught at a step of their own"
  IO.println s!"spatial_fabric_procedures: {terrestrial_controls.length} terrestrial and session actions each have a planted control caught at a step of their own"
  IO.println s!"spatial_fabric_procedures: {known_sines.length + known_cosines.length + known_arcsines.length} rows of sine, cosine and arcsine proved, {unproved_controls.length} planted rows refused"
  if arguments.contains "controls" then
    for (action, controls) in celestial_controls ++ terrestrial_controls do
      IO.println s!"  {action}: {controls.length}: {"; ".intercalate controls}"
    for (name, count) in slice.map fun action => (action, (script.filter (·.action == action)).length) do
      IO.println s!"  steps of {name}: {count}"
  IO.println "SPATIAL_FABRIC_PROCEDURES_PASS"
  return 0
