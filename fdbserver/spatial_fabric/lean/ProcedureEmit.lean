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
answers, for the C++ implementation to replay.

It exits non-zero, printing nothing usable, when a hand-worked answer does not hold, a planted control is not
caught, or a stock action is missing from the model's list: a model that is wrong must not print.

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

def step (persona : Int) (action : String) (data : List (String × Json)) (acknowledgement : String)
    (pushed : List String := []) : Step :=
  { persona, action, data, acknowledgement, pushed }

def script : List Step :=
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
    step 0 "subscribe" (subscription (text "70") 1) ok [rootRead 5 "World" []],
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
    -- physical.md 8 U1: a close through an object that is not the parent; the event is on the object named.
    step 1 "RMPObject:rmpobject_close" (physical 7 (close 5 1)) ok [closeEvent 73 7 5 0],
    step 0 "RMPObject:update" (physical 6 []) (refusal "3" "PObject does not exist"),
    step 0 "RMPObject:update" (physical 7 []) (sets [[objectRow (physicalObject 70 1 7 1 32 otherFields 0)], []]),
    -- root.md 0.3: numeric text is a number, a fraction rounds, other text is refused.
    step 0 "RMPObject:update" [("twRMPObjectIx", text "7")] (sets [[objectRow (physicalObject 70 1 7 1 32 otherFields 0)], []]),
    step 0 "RMPObject:update" [("twRMPObjectIx", number "6.5")] (sets [[objectRow (physicalObject 70 1 7 1 32 otherFields 0)], []]),
    step 0 "RMPObject:update" [("twRMPObjectIx", text "seven")] noCall,
    step 0 "subscribe" (subscription (integer 73) 7) ok [sets [[objectRow (physicalObject 70 1 7 1 32 otherFields 0)], []]],
    -- physical.md 8 U1: an object can close itself.
    step 1 "RMPObject:rmpobject_close" (physical 7 (close 7 0)) ok [closeEvent 73 7 7 1],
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

/-- The log's operation numbers after the script, worked by hand: `root.md` 2.3, `physical.md` 1.1. -/
def rootOperations : List Nat := [16, 16, 1, 3, 17, 16, 16, 16]
def physicalOperations : List Nat := [16, 1, 1, 2, 4, 5, 8, 3, 16, 17, 4, 18, 16, 18, 17, 17, 8, 8, 8, 5, 8, 8]

/-! ## Planted controls: the model with one defect each. The script must catch every one. -/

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
   ("validators that stop at the first error", { accumulatesErrors := false })]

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
   ("0.5 is a safe integer", truth ((read "0.5").map Double.isSafeInteger == some true), "false")]

/-- The number handling with one defect each. Some check above must catch every one. -/
def plantedNumbers : List (String × NumberDefect) :=
  [("a printer that truncates where it should round", { truncatingPrinter := true }),
   ("a literal's tie rounded away from even", { tiesAwayFromEven := true }),
   ("a printer that always writes 17 digits", { seventeenDigits := true })]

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

/-- The actions of this slice: every physical action, and the root's that touch the same objects. -/
def slice : List String :=
  baseActions ++ ["update", "name", "owner", "rmpobject_close", "rmpobject_open"].map ("RMRoot:" ++ ·) ++
  physicalActions.map ("RMPObject:" ++ ·)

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
      if outcome.result != 0 && (!(outcome.map == map) || !outcome.events.isEmpty) then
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

def goldHeader : String :=
  "# Generated by spatial_fabric_procedures from fdbserver/spatial_fabric/lean. Do not edit: change the model and\n" ++
  "# print again. One step a line, run in order on a map that starts as the stock seed (root 1 named Root, owner 1,\n" ++
  "# persona 1 the only administrator). Five columns with a tab between: persona, action, data, acknowledgement,\n" ++
  "# pushed. Persona 0 has not logged in; persona 2 is no administrator. Every text is canonical JSON. `pushed` is\n" ++
  "# what the step sends besides its acknowledgement, in order: its refresh events, or for a subscribe that succeeds\n" ++
  "# its one recover payload. The texts in it are joined by the one character U+001E (record separator), which\n" ++
  "# canonical JSON never holds unescaped. It is empty when nothing is pushed.\n"

def main (arguments : List String) : IO UInt32 := do
  let directory := arguments.headD "out"
  let mut failed := false
  let (faults, finalMap, lines) := replay stock
  for fault in faults do
    IO.eprintln s!"FAIL    {fault}"
    failed := true
  if finalMap.rootLog.map (·.operation) != rootOperations || finalMap.physicalLog.map (·.operation) != physicalOperations then
    IO.eprintln "FAIL    the log's operations are not the ones worked by hand"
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
  if failed then
    IO.eprintln "SPATIAL_FABRIC_PROCEDURES_FAIL"
    return 1
  IO.FS.createDirAll directory
  IO.FS.writeFile s!"{directory}/procedures_gold.txt" (goldHeader ++ String.join lines)
  let modelled := (actions.filter (·.2)).length
  IO.println s!"spatial_fabric_procedures: {(numberChecks {}).length} number checks hold, {plantedNumbers.length} planted number controls caught"
  IO.println s!"spatial_fabric_procedures: {script.length} hand-worked steps hold, {planted.length} planted controls caught, {lines.length} gold steps printed, {modelled} of {actions.length} stock actions modelled"
  IO.println "SPATIAL_FABRIC_PROCEDURES_PASS"
  return 0
