/-
 * StockFunctions.lean
 *
 * This source file is part of the V-Sekai fork of FoundationDB.
 *
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 *
 * Transcribed from MetaversalCorp/MSF_Map_Db at commit 8fd13614cf66a068da11f2593d7a855050b74df7,
 * Copyright 2025 Metaversal Corporation, licensed under the Apache License, Version 2.0. The SQL files
 * transcribed:
 * MySQL/Functions/ArcLength.sql, MySQL/Functions/Descendant_C.sql, MySQL/Functions/Descendant_T.sql,
 * MySQL/Functions/Format_Bound.sql, MySQL/Functions/Format_Change.sql, MySQL/Functions/Format_Control.sql,
 * MySQL/Functions/Format_Digits.sql, MySQL/Functions/Format_Double.sql, MySQL/Functions/Format_Double3.sql,
 * MySQL/Functions/Format_Double4.sql, MySQL/Functions/Format_Float.sql, MySQL/Functions/Format_Json_String.sql,
 * MySQL/Functions/Format_Name.sql, MySQL/Functions/Format_ObjectHead.sql, MySQL/Functions/Format_Orbit_Spin.sql,
 * MySQL/Functions/Format_Properties_C.sql, MySQL/Functions/Format_Properties_T.sql,
 * MySQL/Functions/Format_Resource.sql, MySQL/Functions/Format_Transform.sql, MySQL/Functions/Format_Type_C.sql,
 * MySQL/Functions/Format_Type_P.sql, MySQL/Functions/Format_Type_T.sql, MySQL/Functions/IPstob.sql,
 * MySQL/Functions/IsBody_C.sql, MySQL/Functions/IsRing_C.sql, MySQL/Functions/Json_RMCObject.sql,
 * MySQL/Functions/Json_RMPObject.sql, MySQL/Functions/Json_RMRoot.sql, MySQL/Functions/Json_RMTObject.sql,
 * MySQL/Procedures/ETL/call_Event_Push.sql, MySQL/Procedures/ETL/etl_Events.sql, MySQL/Procedures/call_Error.sql.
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

/-!
# The stock functions, `call_Error` and the two procedures of the event queue.

Each stock routine the service's actions reach, as a value of the syntax of `StockSql`: the same name,
the same parameters, and the same statements in the same order. Nothing is repaired: a call with too few
arguments, two cells read in exchanged order, a variable left NULL and then tested, are all here as the
stock text has them. Comments and layout are not carried over.

The text below was written by a reader of the SQL, kept outside this tree, that stops at any construct it
does not know. It is not to be edited by hand: a change here is a change to what stock is said to do.
-/
namespace SpatialFabric.Stock

set_option maxRecDepth 4096

def ArcLength : Routine :=
  { name := "ArcLength", kind := .function,
    parameters :=
      [ input "dRadius" .double
      , input "dX0" .double
      , input "dY0" .double
      , input "dZ0" .double
      , input "dX" .double
      , input "dY" .double
      , input "dZ" .double ],
    returns := some .double,
    body :=
      [ .declare
          ["dNormal"]
          .double
          (some
            (div
              (v "dRadius")
              (fn "SQRT" [add (add (mul (v "dX") (v "dX")) (mul (v "dY") (v "dY"))) (mul (v "dZ") (v "dZ"))])))
      , .set "dX" (mul (v "dX") (v "dNormal"))
      , .set "dY" (mul (v "dY") (v "dNormal"))
      , .set "dZ" (mul (v "dZ") (v "dNormal"))
      , .set "dX" (sub (v "dX") (v "dX0"))
      , .set "dY" (sub (v "dY") (v "dY0"))
      , .set "dZ" (sub (v "dZ") (v "dZ0"))
      , .return_
          (mul
            (mul (dec "2.0") (v "dRadius"))
            (fn
              "ASIN"
              [ div
                  (fn "SQRT" [add (add (mul (v "dX") (v "dX")) (mul (v "dY") (v "dY"))) (mul (v "dZ") (v "dZ"))])
                  (mul (dec "2.0") (v "dRadius")) ])) ] }

def Descendant_C : Routine :=
  { name := "Descendant_C", kind := .function,
    parameters :=
      [ input "Ancestor_wClass" .smallint
      , input "Ancestor_twObjectIx" .bigint
      , input "Descendant_wClass" .smallint
      , input "Descendant_twObjectIx" .bigint ],
    returns := some .int,
    body :=
      [ .declare ["nCount"] .int none
      , .select_into
          (recursive
            "Tree"
            (select
              [ (col "oa" "ObjectHead_Parent_wClass", none)
              , (col "oa" "ObjectHead_Parent_twObjectIx", none)
              , (col "oa" "ObjectHead_Self_wClass", none)
              , (col "oa" "ObjectHead_Self_twObjectIx", none) ]
              (source := some (table "RMCObject" (some "oa")))
              (condition :=
                  some
                    (and_
                      (eq (col "oa" "ObjectHead_Self_wClass") (v "Descendant_wClass"))
                      (eq (col "oa" "ObjectHead_Self_twObjectIx") (v "Descendant_twObjectIx")))))
            (select
              [ (col "ob" "ObjectHead_Parent_wClass", none)
              , (col "ob" "ObjectHead_Parent_twObjectIx", none)
              , (col "ob" "ObjectHead_Self_wClass", none)
              , (col "ob" "ObjectHead_Self_twObjectIx", none) ]
              (source := some (table "RMCObject" (some "ob")))
              (joins :=
                  [ ( table "Tree" (some "t")
                    , and_
                        (eq (col "t" "ObjectHead_Parent_wClass") (col "ob" "ObjectHead_Self_wClass"))
                        (eq (col "t" "ObjectHead_Parent_twObjectIx") (col "ob" "ObjectHead_Self_twObjectIx"))) ]))
            (select
              [(count_all, none)]
              (source := some (table "Tree" none))
              (condition :=
                  some
                    (and_
                      (eq (v "ObjectHead_Self_wClass") (v "Ancestor_wClass"))
                      (eq (v "ObjectHead_Self_twObjectIx") (v "Ancestor_twObjectIx"))))))
          ["nCount"]
      , .return_ (v "nCount") ] }

def Descendant_T : Routine :=
  { name := "Descendant_T", kind := .function,
    parameters :=
      [ input "Ancestor_wClass" .smallint
      , input "Ancestor_twObjectIx" .bigint
      , input "Descendant_wClass" .smallint
      , input "Descendant_twObjectIx" .bigint ],
    returns := some .int,
    body :=
      [ .declare ["nCount"] .int none
      , .select_into
          (recursive
            "Tree"
            (select
              [ (col "oa" "ObjectHead_Parent_wClass", none)
              , (col "oa" "ObjectHead_Parent_twObjectIx", none)
              , (col "oa" "ObjectHead_Self_wClass", none)
              , (col "oa" "ObjectHead_Self_twObjectIx", none) ]
              (source := some (table "RMTObject" (some "oa")))
              (condition :=
                  some
                    (and_
                      (eq (col "oa" "ObjectHead_Self_wClass") (v "Descendant_wClass"))
                      (eq (col "oa" "ObjectHead_Self_twObjectIx") (v "Descendant_twObjectIx")))))
            (select
              [ (col "ob" "ObjectHead_Parent_wClass", none)
              , (col "ob" "ObjectHead_Parent_twObjectIx", none)
              , (col "ob" "ObjectHead_Self_wClass", none)
              , (col "ob" "ObjectHead_Self_twObjectIx", none) ]
              (source := some (table "RMTObject" (some "ob")))
              (joins :=
                  [ ( table "Tree" (some "t")
                    , and_
                        (eq (col "t" "ObjectHead_Parent_wClass") (col "ob" "ObjectHead_Self_wClass"))
                        (eq (col "t" "ObjectHead_Parent_twObjectIx") (col "ob" "ObjectHead_Self_twObjectIx"))) ]))
            (select
              [(count_all, none)]
              (source := some (table "Tree" none))
              (condition :=
                  some
                    (and_
                      (eq (v "ObjectHead_Self_wClass") (v "Ancestor_wClass"))
                      (eq (v "ObjectHead_Self_twObjectIx") (v "Ancestor_twObjectIx"))))))
          ["nCount"]
      , .return_ (v "nCount") ] }

def Format_Bound : Routine :=
  { name := "Format_Bound", kind := .function,
    parameters := [input "dX" .double, input "dY" .double, input "dZ" .double],
    returns := some (.varchar 256),
    body :=
      [ .return_ (fn "CONCAT" [text ", \"dd3Bound\": ", fn "Format_Double3" [v "dX", v "dY", v "dZ"]]) ] }

def Format_Change : Routine :=
  { name := "Format_Change", kind := .function,
    parameters := [input "sFragment" .text],
    returns := some .text,
    body :=
      [ .return_ (fn "CONCAT" [fn "INSERT" [v "sFragment", int 1, int 1, text "{"], text " }"]) ] }

def Format_Control : Routine :=
  { name := "Format_Control", kind := .function,
    parameters :=
      [ input "Self_wClass" .smallint
      , input "Self_twObjectIx" .bigint
      , input "Child_wClass" .smallint
      , input "Child_twObjectIx" .bigint
      , input "wFlags" .smallint
      , input "twEventIz" .bigint ],
    returns := some (.varchar 256),
    body :=
      [ .return_
          (fn
            "CONCAT"
            [ text "{ "
            , text "\"Self\": "
            , text "{ "
            , text "\"wClass\": "
            , cast_ (v "Self_wClass") .char
            , text ", \"twObjectIx\": "
            , cast_ (v "Self_twObjectIx") .char
            , text " }"
            , text ", \"Child\": "
            , text "{ "
            , text "\"wClass\": "
            , cast_ (v "Child_wClass") .char
            , text ", \"twObjectIx\": "
            , cast_ (v "Child_twObjectIx") .char
            , text " }"
            , text ", \"wFlags\": "
            , cast_ (v "wFlags") .char
            , text ", \"twEventIz\": "
            , cast_ (v "twEventIz") .char
            , text " }" ]) ] }

def Format_Digits : Routine :=
  { name := "Format_Digits", kind := .function,
    parameters := [input "d" .double, input "nDigit" .int],
    returns := some (.varchar 32),
    body :=
      [ .declare ["sNumber"] (.varchar 64) (some (fn "LOWER" [cast_ (fn "ABS" [v "d"]) .char]))
      , .declare ["sSign"] (.varchar 1) (some (fn "IF" [lt (v "d") (int 0), text "-", text ""]))
      , .declare ["sDigit"] (.varchar 64) none
      , .declare ["dMantissa"] (.decimal 18 16) none
      , .declare ["sMantissa"] (.varchar 64) none
      , .declare ["nE"] .int none
      , .declare ["nPoint"] .int none
      , .declare ["nLead"] .int none
      , .declare ["nExponent"] .int (some (int 0))
      , .declare ["sResult"] (.varchar 32) (some (text "0"))
      , .set "nE" (fn "LOCATE" [text "e", v "sNumber"])
      , .if_
          [ ( gt (v "nE") (int 0)
            , [ .set "nExponent" (cast_ (fn "SUBSTRING" [v "sNumber", add (v "nE") (int 1)]) .signed)
              , .set "sNumber" (fn "LEFT" [v "sNumber", sub (v "nE") (int 1)]) ]) ]
          []
      , .set "nPoint" (fn "LOCATE" [text ".", v "sNumber"])
      , .if_ [(eq (v "nPoint") (int 0), [.set "nPoint" (add (fn "LENGTH" [v "sNumber"]) (int 1))])] []
      , .set "sDigit" (fn "REPLACE" [v "sNumber", text ".", text ""])
      , .set "nLead" (sub (fn "LENGTH" [v "sDigit"]) (fn "LENGTH" [trim .leading (some (text "0")) (v "sDigit")]))
      , .if_
          [ ( lt (v "nLead") (fn "LENGTH" [v "sDigit"])
            , [ .set
                  "sDigit"
                  (fn
                    "LEFT"
                    [ fn
                        "CONCAT"
                        [fn "SUBSTRING" [v "sDigit", add (v "nLead") (int 1)], fn "REPEAT" [text "0", int 17]]
                    , int 17 ])
              , .set "nExponent" (sub (sub (add (v "nExponent") (v "nPoint")) (int 2)) (v "nLead"))
              , .set
                  "dMantissa"
                  (fn
                    "ROUND"
                    [ cast_
                        (fn
                          "CONCAT"
                          [fn "LEFT" [v "sDigit", int 1], text ".", fn "SUBSTRING" [v "sDigit", int 2, int 16]])
                        (.decimal 18 16)
                    , sub (v "nDigit") (int 1) ])
              , .if_
                  [ ( ge (v "dMantissa") (int 10)
                    , [.set "dMantissa" (int 1), .set "nExponent" (add (v "nExponent") (int 1))]) ]
                  []
              , .set
                  "sMantissa"
                  (trim .trailing (some (text ".")) (trim .trailing (some (text "0")) (cast_ (v "dMantissa") .char)))
              , .set
                  "sResult"
                  (fn
                    "CONCAT"
                    [ v "sSign"
                    , v "sMantissa"
                    , fn
                        "IF"
                        [ eq (v "nExponent") (int 0)
                        , text ""
                        , fn
                            "CONCAT"
                            [text "e", fn "IF" [gt (v "nExponent") (int 0), text "+", text ""], v "nExponent"] ] ]) ]) ]
          []
      , .return_ (v "sResult") ] }

def Format_Double : Routine :=
  { name := "Format_Double", kind := .function,
    parameters := [input "d" .double],
    returns := some (.varchar 32),
    body :=
      [ .declare ["nDigit"] .int (some (int 15))
      , .declare ["sResult"] (.varchar 32) (some (fn "Format_Digits" [v "d", int 15]))
      , .while_
          (and_ (lt (v "nDigit") (int 17)) (ne (add (v "sResult") (int 0)) (v "d")))
          [.set "nDigit" (add (v "nDigit") (int 1)), .set "sResult" (fn "Format_Digits" [v "d", v "nDigit"])]
      , .return_ (v "sResult") ] }

def Format_Double3 : Routine :=
  { name := "Format_Double3", kind := .function,
    parameters := [input "dX" .double, input "dY" .double, input "dZ" .double],
    returns := some (.varchar 256),
    body :=
      [ .return_
          (fn
            "CONCAT"
            [ text "["
            , fn "Format_Double" [v "dX"]
            , text ","
            , fn "Format_Double" [v "dY"]
            , text ","
            , fn "Format_Double" [v "dZ"]
            , text "]" ]) ] }

def Format_Double4 : Routine :=
  { name := "Format_Double4", kind := .function,
    parameters := [input "dX" .double, input "dY" .double, input "dZ" .double, input "dW" .double],
    returns := some (.varchar 256),
    body :=
      [ .return_
          (fn
            "CONCAT"
            [ text "["
            , fn "Format_Double" [v "dX"]
            , text ","
            , fn "Format_Double" [v "dY"]
            , text ","
            , fn "Format_Double" [v "dZ"]
            , text ","
            , fn "Format_Double" [v "dW"]
            , text "]" ]) ] }

def Format_Float : Routine :=
  { name := "Format_Float", kind := .function,
    parameters := [input "d" .float],
    returns := some (.varchar 32),
    body :=
      [ .declare ["nDigit"] .int (some (int 6))
      , .declare ["sResult"] (.varchar 32) (some (fn "Format_Digits" [v "d", int 6]))
      , .declare ["fCheck"] .float none
      , .set "fCheck" (add (v "sResult") (int 0))
      , .while_
          (and_ (lt (v "nDigit") (int 9)) (ne (v "fCheck") (v "d")))
          [ .set "nDigit" (add (v "nDigit") (int 1))
          , .set "sResult" (fn "Format_Digits" [v "d", v "nDigit"])
          , .set "fCheck" (add (v "sResult") (int 0)) ]
      , .return_ (v "sResult") ] }

def Format_Json_String : Routine :=
  { name := "Format_Json_String", kind := .function,
    parameters := [input "s" (.varchar 512)],
    returns := some (.varchar 1024),
    body :=
      [ .return_ (fn "JSON_QUOTE" [v "s"]) ] }

def Format_Name : Routine :=
  { name := "Format_Name", kind := .function,
    parameters := [input "wsName" (.varchar 48)],
    returns := some (.varchar 512),
    body :=
      [ .return_ (fn "CONCAT" [text ", \"wsName\": ", fn "Format_Json_String" [v "wsName"]]) ] }

def Format_ObjectHead : Routine :=
  { name := "Format_ObjectHead", kind := .function,
    parameters :=
      [ input "Parent_wClass" .smallint
      , input "Parent_twObjectIx" .bigint
      , input "Self_wClass" .smallint
      , input "Self_twObjectIx" .bigint
      , input "wFlags" .smallint
      , input "twEventIz" .bigint ],
    returns := some (.varchar 256),
    body :=
      [ .return_
          (fn
            "CONCAT"
            [ text "\"ObjectHead\": "
            , text "{ "
            , text "\"Parent\": "
            , text "{ "
            , text "\"wClass\": "
            , cast_ (v "Parent_wClass") .char
            , text ", \"twObjectIx\": "
            , cast_ (v "Parent_twObjectIx") .char
            , text " }"
            , text ", \"Self\": "
            , text "{ "
            , text "\"wClass\": "
            , cast_ (v "Self_wClass") .char
            , text ", \"twObjectIx\": "
            , cast_ (v "Self_twObjectIx") .char
            , text " }"
            , text ", \"twEventIz\": "
            , cast_ (v "twEventIz") .char
            , text ", \"wFlags\": "
            , cast_ (v "wFlags") .char
            , text " }" ]) ] }

def Format_Orbit : Routine :=
  { name := "Format_Orbit", kind := .function,
    parameters :=
      [ input "dttxPeriod" .bigint
      , input "dttxOrigin" .bigint
      , input "dA" .double
      , input "dB" .double
      , input "Precession_dX" .double
      , input "Precession_dY" .double
      , input "Precession_dZ" .double
      , input "Axis_dX" .double
      , input "Axis_dY" .double ],
    returns := some (.varchar 512),
    body :=
      [ .declare
          ["Axis_dZ"]
          .double
          (some
            (fn
              "SQRT"
              [ fn
                  "GREATEST"
                  [sub (sub (int 1) (mul (v "Axis_dX") (v "Axis_dX"))) (mul (v "Axis_dY") (v "Axis_dY")), int 0] ]))
      , .return_
          (fn
            "CONCAT"
            [ text ", \"Orbit\": "
            , text "{ "
            , text "\"dttxPeriod\": "
            , cast_ (v "dttxPeriod") .char
            , text ", \"dttxOrigin\": "
            , cast_ (v "dttxOrigin") .char
            , text ", \"dA\": "
            , fn "Format_Double" [v "dA"]
            , text ", \"dB\": "
            , fn "Format_Double" [v "dB"]
            , text ", \"d3Precession\": "
            , fn "Format_Double3" [v "Precession_dX", v "Precession_dY", v "Precession_dZ"]
            , text ", \"dv3Axis\": "
            , fn "Format_Double3" [v "Axis_dX", v "Axis_dY", v "Axis_dZ"]
            , text " }" ]) ] }

def Format_Spin : Routine :=
  { name := "Format_Spin", kind := .function,
    parameters := [input "dttxPeriod" .bigint, input "dttxOrigin" .bigint],
    returns := some (.varchar 256),
    body :=
      [ .return_
          (fn
            "CONCAT"
            [ text ", \"Spin\": { \"dttxPeriod\": "
            , cast_ (v "dttxPeriod") .char
            , text ", \"dttxOrigin\": "
            , cast_ (v "dttxOrigin") .char
            , text " }" ]) ] }

def Format_Ring : Routine :=
  { name := "Format_Ring", kind := .function,
    parameters := [input "dA" .double, input "dB" .double],
    returns := some (.varchar 256),
    body :=
      [ .return_
          (fn
            "CONCAT"
            [ text ", \"Ring\": { \"dInner\": "
            , fn "Format_Double" [v "dB"]
            , text ", \"dOuter\": "
            , fn "Format_Double" [v "dA"]
            , text " }" ]) ] }

def Format_Color_C : Routine :=
  { name := "Format_Color_C", kind := .function,
    parameters := [input "bType" .tinyint_unsigned, input "fColor" .float],
    returns := some (.varchar 256),
    body :=
      [ .declare ["MVO_RMCOBJECT_TYPE_STAR"] .int (some (int 10))
      , .declare ["nColor"] .int (some (cast_ (fn "ROUND" [v "fColor"]) .signed))
      , .return_
          (fn
            "IF"
            [ eq (v "bType") (v "MVO_RMCOBJECT_TYPE_STAR")
            , fn "CONCAT" [text ", \"fTemperature\": ", v "nColor"]
            , fn
                "CONCAT"
                [ text ", \"rgbColor\": \""
                , fn "LPAD" [fn "HEX" [bit_and (v "nColor") (int 16777215)], int 6, text "0"]
                , text "\"" ] ]) ] }

def Format_Properties_C : Routine :=
  { name := "Format_Properties_C", kind := .function,
    parameters :=
      [input "bType" .tinyint_unsigned, input "fMass" .float, input "fGravity" .float, input "fColor" .float],
    returns := some (.varchar 256),
    body :=
      [ .return_
          (fn
            "CONCAT"
            [ text ", \"fMass\": "
            , fn "Format_Float" [v "fMass"]
            , text ", \"fGravity\": "
            , fn "Format_Float" [v "fGravity"]
            , fn "Format_Color_C" [v "bType", v "fColor"] ]) ] }

def Format_Properties_T : Routine :=
  { name := "Format_Properties_T", kind := .function,
    parameters :=
      [ input "bLockToGround" .tinyint_unsigned
      , input "bYouth" .tinyint_unsigned
      , input "bAdult" .tinyint_unsigned
      , input "bAvatar" .tinyint_unsigned ],
    returns := some (.varchar 256),
    body :=
      [ .return_
          (fn
            "CONCAT"
            [ text ", \"bLockToGround\": "
            , cast_ (v "bLockToGround") .char
            , text ", \"bYouth\": "
            , cast_ (v "bYouth") .char
            , text ", \"bAdult\": "
            , cast_ (v "bAdult") .char
            , text ", \"bAvatar\": "
            , cast_ (v "bAvatar") .char ]) ] }

def Format_Resource : Routine :=
  { name := "Format_Resource", kind := .function,
    parameters :=
      [ input "bSubtype" .tinyint_unsigned
      , input "qwResource" .bigint
      , input "sName" (.varchar 48)
      , input "sReference" (.varchar 128) ],
    returns := some (.varchar 2048),
    body :=
      [ .declare ["n"] .int none
      , .declare ["sName_"] (.varchar 128) none
      , .set "sName_" (v "sName")
      , .if_
          [ ( eq (fn "SUBSTRING" [v "sName", int 1, int 1]) (text "~")
            , [ .set "n" (fn "LOCATE" [text ":", v "sName"])
              , .if_
                  [ ( and_ (gt (v "n") (int 0)) (eq (fn "LENGTH" [v "sName"]) (add (v "n") (int 10)))
                    , [ .set
                          "sName_"
                          (fn
                            "CONCAT"
                            [ text "https://"
                            , fn "SUBSTRING" [v "sName", int 2, sub (v "n") (int 2)]
                            , text "-cdn.rp1.com/sector/"
                            , fn "SUBSTRING" [v "sName", add (v "n") (int 1), int 1]
                            , text "/"
                            , fn "SUBSTRING" [v "sName", add (v "n") (int 2), int 3]
                            , text "/"
                            , fn "SUBSTRING" [v "sName", add (v "n") (int 5), int 3]
                            , text "/"
                            , fn "SUBSTRING" [v "sName", add (v "n") (int 1), int 10]
                            , text ".json" ]) ]) ]
                  [] ]) ]
          []
      , .return_
          (fn
            "IF"
            [ eq (v "bSubtype") (int 255)
            , fn "CONCAT" [text ", \"sAttachment\": ", fn "Format_Json_String" [v "sReference"]]
            , fn
                "CONCAT"
                [ text ", \"Resource\": "
                , text "{ "
                , text "\"qwResource\": "
                , cast_ (v "qwResource") .char
                , text ", \"sName\": "
                , fn "Format_Json_String" [v "sName_"]
                , text ", \"sReference\": "
                , fn "Format_Json_String" [v "sReference"]
                , text " }" ] ]) ] }

def Format_Precession : Routine :=
  { name := "Format_Precession", kind := .function,
    parameters := [input "dX" .double, input "dY" .double, input "dZ" .double],
    returns := some (.varchar 256),
    body :=
      [ .return_ (fn "CONCAT" [text ", \"dv3Precession\": ", fn "Format_Double3" [v "dX", v "dY", v "dZ"]]) ] }

def Format_Position : Routine :=
  { name := "Format_Position", kind := .function,
    parameters := [input "dX" .double, input "dY" .double, input "dZ" .double],
    returns := some (.varchar 256),
    body :=
      [ .return_ (fn "CONCAT" [text ", \"dp3Position\": ", fn "Format_Double3" [v "dX", v "dY", v "dZ"]]) ] }

def Format_Rotation : Routine :=
  { name := "Format_Rotation", kind := .function,
    parameters := [input "dX" .double, input "dY" .double, input "dZ" .double, input "dW" .double],
    returns := some (.varchar 256),
    body :=
      [ .return_ (fn "CONCAT" [text ", \"dq4Rotation\": ", fn "Format_Double4" [v "dX", v "dY", v "dZ", v "dW"]]) ] }

def Format_Scale : Routine :=
  { name := "Format_Scale", kind := .function,
    parameters := [input "dX" .double, input "dY" .double, input "dZ" .double],
    returns := some (.varchar 256),
    body :=
      [ .return_ (fn "CONCAT" [text ", \"dd3Scale\": ", fn "Format_Double3" [v "dX", v "dY", v "dZ"]]) ] }

def Format_Placement_C : Routine :=
  { name := "Format_Placement_C", kind := .function,
    parameters :=
      [ input "bType" .tinyint_unsigned
      , input "dttxPeriod" .bigint
      , input "dttxOrigin" .bigint
      , input "dA" .double
      , input "dB" .double
      , input "Position_dX" .double
      , input "Position_dY" .double
      , input "Position_dZ" .double
      , input "fBrightness" .float
      , input "fReflectivity" .float ],
    returns := some (.varchar 1024),
    body :=
      [ .declare ["MVO_RMCOBJECT_TYPE_STAR"] .int (some (int 10))
      , .declare ["MVO_RMCOBJECT_TYPE_PLANET"] .int (some (int 12))
      , .declare ["MVO_RMCOBJECT_TYPE_MOON"] .int (some (int 14))
      , .declare ["MVO_RMCOBJECT_TYPE_DEBRIS"] .int (some (int 16))
      , .declare ["MVO_RMCOBJECT_TYPE_SATELLITE"] .int (some (int 18))
      , .return_
          (case_
            [ ( and_ (and_ (ne (v "dttxPeriod") (int 0)) (gt (v "dA") (int 0))) (gt (v "dB") (int 0))
              , fn
                  "Format_Orbit"
                  [ v "dttxPeriod"
                  , v "dttxOrigin"
                  , v "dA"
                  , v "dB"
                  , v "Position_dX"
                  , v "Position_dY"
                  , v "Position_dZ"
                  , v "fBrightness"
                  , v "fReflectivity" ]) ]
            (some
              (fn
                "CONCAT"
                [ case_
                    [ ( and_ (and_ (ne (v "dttxPeriod") (int 0)) (eq (v "dA") (int 0))) (eq (v "dB") (int 0))
                      , fn
                          "CONCAT"
                          [ fn "Format_Spin" [v "dttxPeriod", v "dttxOrigin"]
                          , fn "Format_Position" [v "Position_dX", v "Position_dY", v "Position_dZ"] ])
                    , ( and_ (and_ (eq (v "dttxPeriod") (int 0)) (gt (v "dA") (int 0))) (gt (v "dB") (int 0))
                      , fn "Format_Ring" [v "dA", v "dB"])
                    , ( in_list
                          (v "bType")
                          [ v "MVO_RMCOBJECT_TYPE_STAR"
                          , v "MVO_RMCOBJECT_TYPE_PLANET"
                          , v "MVO_RMCOBJECT_TYPE_MOON"
                          , v "MVO_RMCOBJECT_TYPE_DEBRIS"
                          , v "MVO_RMCOBJECT_TYPE_SATELLITE" ]
                      , fn "Format_Precession" [v "Position_dX", v "Position_dY", v "Position_dZ"]) ]
                    (some (fn "Format_Position" [v "Position_dX", v "Position_dY", v "Position_dZ"]))
                , fn
                    "IF"
                    [ ge (v "fBrightness") (int 0)
                    , fn "CONCAT" [text ", \"fBrightness\": ", fn "Format_Float" [v "fBrightness"]]
                    , text "" ]
                , fn
                    "IF"
                    [ ge (v "fReflectivity") (int 0)
                    , fn "CONCAT" [text ", \"fReflectivity\": ", fn "Format_Float" [v "fReflectivity"]]
                    , text "" ] ]))) ] }

def Format_Type_C : Routine :=
  { name := "Format_Type_C", kind := .function,
    parameters :=
      [input "bType" .tinyint_unsigned, input "bSubtype" .tinyint_unsigned, input "bFiction" .tinyint_unsigned],
    returns := some (.varchar 256),
    body :=
      [ .return_
          (fn
            "CONCAT"
            [ text ", \"bType\": "
            , cast_ (v "bType") .char
            , text ", \"bSubtype\": "
            , cast_ (v "bSubtype") .char
            , text ", \"bFiction\": "
            , cast_ (v "bFiction") .char ]) ] }

def Format_Type_P : Routine :=
  { name := "Format_Type_P", kind := .function,
    parameters :=
      [ input "bType" .tinyint_unsigned
      , input "bSubtype" .tinyint_unsigned
      , input "bFiction" .tinyint_unsigned
      , input "bMovable" .tinyint_unsigned ],
    returns := some (.varchar 256),
    body :=
      [ .return_
          (fn
            "CONCAT"
            [ text ", \"bType\": "
            , cast_ (v "bType") .char
            , text ", \"bSubtype\": "
            , cast_ (v "bSubtype") .char
            , text ", \"bFiction\": "
            , cast_ (v "bFiction") .char
            , text ", \"bMovable\": "
            , cast_ (v "bMovable") .char ]) ] }

def Format_Type_T : Routine :=
  { name := "Format_Type_T", kind := .function,
    parameters :=
      [input "bType" .tinyint_unsigned, input "bSubtype" .tinyint_unsigned, input "bFiction" .tinyint_unsigned],
    returns := some (.varchar 256),
    body :=
      [ .return_
          (fn
            "CONCAT"
            [ text ", \"bType\": "
            , cast_ (v "bType") .char
            , text ", \"bSubtype\": "
            , cast_ (v "bSubtype") .char
            , text ", \"bFiction\": "
            , cast_ (v "bFiction") .char ]) ] }

def IPstob : Routine :=
  { name := "IPstob", kind := .function,
    parameters := [input "sIPAddress" (.varchar 16)],
    returns := some (.binary 4),
    body :=
      [ .return_ (fn "UNHEX" [fn "HEX" [fn "INET_ATON" [v "sIPAddress"]]]) ] }

def IsBody_C : Routine :=
  { name := "IsBody_C", kind := .function,
    parameters := [input "twRMCObjectIx" .bigint],
    returns := some .int,
    body :=
      [ .declare ["MVO_RMCOBJECT_TYPE_STAR"] .int (some (int 10))
      , .declare ["MVO_RMCOBJECT_TYPE_PLANET"] .int (some (int 12))
      , .declare ["MVO_RMCOBJECT_TYPE_MOON"] .int (some (int 14))
      , .declare ["MVO_RMCOBJECT_TYPE_DEBRIS"] .int (some (int 16))
      , .declare ["MVO_RMCOBJECT_TYPE_SATELLITE"] .int (some (int 18))
      , .declare ["nCount"] .int none
      , .select_into
          (plain
            (select
              [(count_all, none)]
              (source := some (table "RMCObject" none))
              (condition :=
                  some
                    (and_
                      (eq (v "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx"))
                      (in_list
                        (v "Type_bType")
                        [ v "MVO_RMCOBJECT_TYPE_STAR"
                        , v "MVO_RMCOBJECT_TYPE_PLANET"
                        , v "MVO_RMCOBJECT_TYPE_MOON"
                        , v "MVO_RMCOBJECT_TYPE_DEBRIS"
                        , v "MVO_RMCOBJECT_TYPE_SATELLITE" ])))))
          ["nCount"]
      , .return_ (fn "IF" [gt (v "nCount") (int 0), int 1, int 0]) ] }

def IsRing_C : Routine :=
  { name := "IsRing_C", kind := .function,
    parameters := [input "twRMCObjectIx" .bigint],
    returns := some .int,
    body :=
      [ .declare ["MVO_RMCOBJECT_TYPE_DEBRIS"] .int (some (int 16))
      , .declare ["MVO_RMCOBJECT_SUBTYPE_DEBRIS_RING"] .int (some (int 1))
      , .declare ["nCount"] .int none
      , .select_into
          (plain
            (select
              [(count_all, none)]
              (source := some (table "RMCObject" none))
              (condition :=
                  some
                    (and_
                      (and_
                        (eq (v "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx"))
                        (eq (v "Type_bType") (v "MVO_RMCOBJECT_TYPE_DEBRIS")))
                      (eq (v "Type_bSubtype") (v "MVO_RMCOBJECT_SUBTYPE_DEBRIS_RING"))))))
          ["nCount"]
      , .return_ (fn "IF" [gt (v "nCount") (int 0), int 1, int 0]) ] }

def Format_RMCObject : Routine :=
  { name := "Format_RMCObject", kind := .function,
    parameters := [input "twRMCObjectIx" .bigint],
    returns := some .text,
    body :=
      [ .declare ["sObject"] .text none
      , .select_into
          (plain
            (select
              [ ( fn
                    "CONCAT"
                    [ fn "Format_Type_C" [col "c" "Type_bType", col "c" "Type_bSubtype", col "c" "Type_bFiction"]
                    , fn "Format_Name" [col "c" "Name_wsRMCObjectId"]
                    , fn
                        "Format_Placement_C"
                        [ col "c" "Type_bType"
                        , col "c" "Orbit_Spin_dttxPeriod"
                        , col "c" "Orbit_Spin_dttxOrigin"
                        , col "c" "Orbit_Spin_dA"
                        , col "c" "Orbit_Spin_dB"
                        , col "c" "Transform_Position_dX"
                        , col "c" "Transform_Position_dY"
                        , col "c" "Transform_Position_dZ"
                        , col "c" "Properties_fBrightness"
                        , col "c" "Properties_fReflectivity" ]
                    , fn
                        "Format_Rotation"
                        [ col "c" "Transform_Rotation_dX"
                        , col "c" "Transform_Rotation_dY"
                        , col "c" "Transform_Rotation_dZ"
                        , col "c" "Transform_Rotation_dW" ]
                    , fn
                        "Format_Scale"
                        [col "c" "Transform_Scale_dX", col "c" "Transform_Scale_dY", col "c" "Transform_Scale_dZ"]
                    , fn "Format_Bound" [col "c" "Bound_dX", col "c" "Bound_dY", col "c" "Bound_dZ"]
                    , fn
                        "Format_Resource"
                        [ col "c" "Type_bSubtype"
                        , col "c" "Resource_qwResource"
                        , col "c" "Resource_sName"
                        , col "c" "Resource_sReference" ]
                    , fn
                        "Format_Properties_C"
                        [ col "c" "Type_bType"
                        , col "c" "Properties_fMass"
                        , col "c" "Properties_fGravity"
                        , col "c" "Properties_fColor" ] ]
                , none) ]
              (source := some (table "RMCObject" (some "c")))
              (condition := some (eq (col "c" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx")))))
          ["sObject"]
      , .return_ (v "sObject") ] }

def Json_RMCObject : Routine :=
  { name := "Json_RMCObject", kind := .function,
    parameters := [input "twRMCObjectIx" .bigint, input "wFlags" .smallint],
    returns := some .text,
    body :=
      [ .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["nChildren"] .int none
      , .declare ["sObject"] .text none
      , .set
          "nChildren"
          (add
            (scalar
              (plain
                (select
                  [(count_all, none)]
                  (source := some (table "RMCObject" none))
                  (condition :=
                      some
                        (and_
                          (eq (v "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMCOBJECT"))
                          (eq (v "ObjectHead_Parent_twObjectIx") (v "twRMCObjectIx")))))))
            (scalar
              (plain
                (select
                  [(count_all, none)]
                  (source := some (table "RMTObject" none))
                  (condition :=
                      some
                        (and_
                          (eq (v "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMCOBJECT"))
                          (eq (v "ObjectHead_Parent_twObjectIx") (v "twRMCObjectIx"))))))))
      , .select_into
          (plain
            (select
              [ ( fn
                    "CONCAT"
                    [ text "{ "
                    , fn
                        "Format_ObjectHead"
                        [ col "c" "ObjectHead_Parent_wClass"
                        , col "c" "ObjectHead_Parent_twObjectIx"
                        , col "c" "ObjectHead_Self_wClass"
                        , col "c" "ObjectHead_Self_twObjectIx"
                        , v "wFlags"
                        , col "c" "ObjectHead_twEventIz" ]
                    , fn "Format_RMCObject" [v "twRMCObjectIx"]
                    , text ", \"nChildren\": "
                    , v "nChildren"
                    , text " }" ]
                , none) ]
              (source := some (table "RMCObject" (some "c")))
              (condition := some (eq (col "c" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx")))))
          ["sObject"]
      , .return_ (v "sObject") ] }

def Format_RMPObject : Routine :=
  { name := "Format_RMPObject", kind := .function,
    parameters := [input "twRMPObjectIx" .bigint],
    returns := some .text,
    body :=
      [ .declare ["sObject"] .text none
      , .select_into
          (plain
            (select
              [ ( fn
                    "CONCAT"
                    [ fn
                        "Format_Type_P"
                        [ col "p" "Type_bType"
                        , col "p" "Type_bSubtype"
                        , col "p" "Type_bFiction"
                        , col "p" "Type_bMovable" ]
                    , fn "Format_Name" [col "p" "Name_wsRMPObjectId"]
                    , fn
                        "Format_Position"
                        [ col "p" "Transform_Position_dX"
                        , col "p" "Transform_Position_dY"
                        , col "p" "Transform_Position_dZ" ]
                    , fn
                        "Format_Rotation"
                        [ col "p" "Transform_Rotation_dX"
                        , col "p" "Transform_Rotation_dY"
                        , col "p" "Transform_Rotation_dZ"
                        , col "p" "Transform_Rotation_dW" ]
                    , fn
                        "Format_Scale"
                        [col "p" "Transform_Scale_dX", col "p" "Transform_Scale_dY", col "p" "Transform_Scale_dZ"]
                    , fn "Format_Bound" [col "p" "Bound_dX", col "p" "Bound_dY", col "p" "Bound_dZ"]
                    , fn
                        "Format_Resource"
                        [ col "p" "Type_bSubtype"
                        , col "p" "Resource_qwResource"
                        , col "p" "Resource_sName"
                        , col "p" "Resource_sReference" ] ]
                , none) ]
              (source := some (table "RMPObject" (some "p")))
              (condition := some (eq (col "p" "ObjectHead_Self_twObjectIx") (v "twRMPObjectIx")))))
          ["sObject"]
      , .return_ (v "sObject") ] }

def Json_RMPObject : Routine :=
  { name := "Json_RMPObject", kind := .function,
    parameters := [input "twRMPObjectIx" .bigint, input "wFlags" .smallint],
    returns := some .text,
    body :=
      [ .declare ["SBO_CLASS_RMPOBJECT"] .int (some (int 73))
      , .declare ["nChildren"] .int none
      , .declare ["sObject"] .text none
      , .set
          "nChildren"
          (scalar
            (plain
              (select
                [(count_all, none)]
                (source := some (table "RMPObject" none))
                (condition :=
                    some
                      (and_
                        (eq (v "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMPOBJECT"))
                        (eq (v "ObjectHead_Parent_twObjectIx") (v "twRMPObjectIx")))))))
      , .select_into
          (plain
            (select
              [ ( fn
                    "CONCAT"
                    [ text "{ "
                    , fn
                        "Format_ObjectHead"
                        [ col "p" "ObjectHead_Parent_wClass"
                        , col "p" "ObjectHead_Parent_twObjectIx"
                        , col "p" "ObjectHead_Self_wClass"
                        , col "p" "ObjectHead_Self_twObjectIx"
                        , v "wFlags"
                        , col "p" "ObjectHead_twEventIz" ]
                    , fn "Format_RMPObject" [v "twRMPObjectIx"]
                    , text ", \"nChildren\": "
                    , v "nChildren"
                    , text " }" ]
                , none) ]
              (source := some (table "RMPObject" (some "p")))
              (condition := some (eq (col "p" "ObjectHead_Self_twObjectIx") (v "twRMPObjectIx")))))
          ["sObject"]
      , .return_ (v "sObject") ] }

def Json_RMRoot : Routine :=
  { name := "Json_RMRoot", kind := .function,
    parameters := [input "twRMRootIx" .bigint, input "wFlags" .smallint],
    returns := some .text,
    body :=
      [ .declare ["sObject"] .text none
      , .select_into
          (plain
            (select
              [ ( fn
                    "CONCAT"
                    [ text "{ "
                    , fn
                        "Format_ObjectHead"
                        [ col "r" "ObjectHead_Parent_wClass"
                        , col "r" "ObjectHead_Parent_twObjectIx"
                        , col "r" "ObjectHead_Self_wClass"
                        , col "r" "ObjectHead_Self_twObjectIx"
                        , v "wFlags"
                        , col "r" "ObjectHead_twEventIz" ]
                    , fn "Format_Name" [col "r" "Name_wsRMRootId"]
                    , text " }" ]
                , none) ]
              (source := some (table "RMRoot" (some "r")))
              (condition := some (eq (col "r" "ObjectHead_Self_twObjectIx") (v "twRMRootIx")))))
          ["sObject"]
      , .return_ (v "sObject") ] }

def Format_RMTObject : Routine :=
  { name := "Format_RMTObject", kind := .function,
    parameters := [input "twRMTObjectIx" .bigint],
    returns := some .text,
    body :=
      [ .declare ["sObject"] .text none
      , .select_into
          (plain
            (select
              [ ( fn
                    "CONCAT"
                    [ fn "Format_Type_T" [col "t" "Type_bType", col "t" "Type_bSubtype", col "t" "Type_bFiction"]
                    , fn "Format_Name" [col "t" "Name_wsRMTObjectId"]
                    , fn
                        "Format_Position"
                        [ col "t" "Transform_Position_dX"
                        , col "t" "Transform_Position_dY"
                        , col "t" "Transform_Position_dZ" ]
                    , fn
                        "Format_Rotation"
                        [ col "t" "Transform_Rotation_dX"
                        , col "t" "Transform_Rotation_dY"
                        , col "t" "Transform_Rotation_dZ"
                        , col "t" "Transform_Rotation_dW" ]
                    , fn
                        "Format_Scale"
                        [col "t" "Transform_Scale_dX", col "t" "Transform_Scale_dY", col "t" "Transform_Scale_dZ"]
                    , fn "Format_Bound" [col "t" "Bound_dX", col "t" "Bound_dY", col "t" "Bound_dZ"]
                    , fn
                        "Format_Resource"
                        [ col "t" "Type_bSubtype"
                        , col "t" "Resource_qwResource"
                        , col "t" "Resource_sName"
                        , col "t" "Resource_sReference" ]
                    , fn
                        "Format_Properties_T"
                        [ col "t" "Properties_bLockToGround"
                        , col "t" "Properties_bYouth"
                        , col "t" "Properties_bAdult"
                        , col "t" "Properties_bAvatar" ] ]
                , none) ]
              (source := some (table "RMTObject" (some "t")))
              (condition := some (eq (col "t" "ObjectHead_Self_twObjectIx") (v "twRMTObjectIx")))))
          ["sObject"]
      , .return_ (v "sObject") ] }

def Json_RMTObject : Routine :=
  { name := "Json_RMTObject", kind := .function,
    parameters := [input "twRMTObjectIx" .bigint, input "wFlags" .smallint],
    returns := some .text,
    body :=
      [ .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["nChildren"] .int none
      , .declare ["sObject"] .text none
      , .set
          "nChildren"
          (add
            (scalar
              (plain
                (select
                  [(count_all, none)]
                  (source := some (table "RMTObject" none))
                  (condition :=
                      some
                        (and_
                          (eq (v "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMTOBJECT"))
                          (eq (v "ObjectHead_Parent_twObjectIx") (v "twRMTObjectIx")))))))
            (scalar
              (plain
                (select
                  [(count_all, none)]
                  (source := some (table "RMPObject" none))
                  (condition :=
                      some
                        (and_
                          (eq (v "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMTOBJECT"))
                          (eq (v "ObjectHead_Parent_twObjectIx") (v "twRMTObjectIx"))))))))
      , .select_into
          (plain
            (select
              [ ( fn
                    "CONCAT"
                    [ text "{ "
                    , fn
                        "Format_ObjectHead"
                        [ col "t" "ObjectHead_Parent_wClass"
                        , col "t" "ObjectHead_Parent_twObjectIx"
                        , col "t" "ObjectHead_Self_wClass"
                        , col "t" "ObjectHead_Self_twObjectIx"
                        , v "wFlags"
                        , col "t" "ObjectHead_twEventIz" ]
                    , fn "Format_RMTObject" [v "twRMTObjectIx"]
                    , text ", \"nChildren\": "
                    , v "nChildren"
                    , text " }" ]
                , none) ]
              (source := some (table "RMTObject" (some "t")))
              (condition := some (eq (col "t" "ObjectHead_Self_twObjectIx") (v "twRMTObjectIx")))))
          ["sObject"]
      , .return_ (v "sObject") ] }

def call_Event_Push : Routine :=
  { name := "call_Event_Push", kind := .procedure,
    parameters := [output "bError" .int],
    returns := none,
    body :=
      [ .insert
          "RMEvent"
          [ "sType"
          , "Self_wClass"
          , "Self_twObjectIx"
          , "Child_wClass"
          , "Child_twObjectIx"
          , "wFlags"
          , "twEventIz"
          , "sJSON_Object"
          , "sJSON_Child"
          , "sJSON_Change" ]
          (.query
            (plain
              (select
                [ (v "sType", none)
                , (v "Self_wClass", none)
                , (v "Self_twObjectIx", none)
                , (v "Child_wClass", none)
                , (v "Child_twObjectIx", none)
                , (v "wFlags", none)
                , (v "twEventIz", none)
                , (v "sJSON_Object", none)
                , (v "sJSON_Child", none)
                , (v "sJSON_Change", none) ]
                (source := some (table "Event" none))
                (order := [(v "nOrder", false)]))))
      , .set "bError" (fn "IF" [gt (fn "ROW_COUNT" []) (int 0), int 0, int 1]) ] }

def etl_Events : Routine :=
  { name := "etl_Events", kind := .procedure,
    parameters := [output "bError" .int],
    returns := none,
    body :=
      [ .create_temporary "Events" [column "twEventIx" .bigint]
      , .start_transaction
      , .insert
          "Events"
          ["twEventIx"]
          (.query
            (plain
              (select
                [(v "twEventIx", none)]
                (source := some (table "RMEvent" none))
                (order := [(v "twEventIx", false)])
                (limit := some 100))))
      , .select
          (plain
            (select
              [ ( fn
                    "CONCAT"
                    [ text "{ "
                    , text "\"sType\": "
                    , text "\""
                    , col "e" "sType"
                    , text "\""
                    , text ", \"pControl\": "
                    , fn
                        "Format_Control"
                        [ col "e" "Self_wClass"
                        , col "e" "Self_twObjectIx"
                        , col "e" "Child_wClass"
                        , col "e" "Child_twObjectIx"
                        , col "e" "wFlags"
                        , col "e" "twEventIz" ]
                    , text ", \"pObject\": "
                    , col "e" "sJSON_Object"
                    , text ", \"pChild\": "
                    , col "e" "sJSON_Child"
                    , text ", \"pChange\": "
                    , col "e" "sJSON_Change"
                    , text " }" ]
                , some "Object") ]
              (source := some (table "RMEvent" (some "e")))
              (joins := [(table "Events" (some "t"), eq (col "t" "twEventIx") (col "e" "twEventIx"))])
              (order := [(col "e" "twEventIx", false)])))
      , .delete
          (some "e")
          (table "RMEvent" (some "e"))
          [(table "Events" (some "t"), eq (col "t" "twEventIx") (col "e" "twEventIx"))]
          none
      , .select (plain (select [(count_all, some "nCount")] (source := some (table "RMEvent" none))))
      , .commit
      , .drop_temporary "Events"
      , .set "bError" (int 0) ] }

def call_Error : Routine :=
  { name := "call_Error", kind := .procedure,
    parameters := [input "dwError" .int, input "sError" (.varchar 255), both "nError" .int],
    returns := none,
    body :=
      [ .set "nError" (fn "IFNULL" [v "nError", int 0])
      , .insert "Error" ["dwError", "sError"] (.query (plain (select [(v "dwError", none), (v "sError", none)])))
      , .set "nError" (add (v "nError") (int 1)) ] }

def functions_routines : List Routine :=
  [ ArcLength
  , Descendant_C
  , Descendant_T
  , Format_Bound
  , Format_Change
  , Format_Control
  , Format_Digits
  , Format_Double
  , Format_Double3
  , Format_Double4
  , Format_Float
  , Format_Json_String
  , Format_Name
  , Format_ObjectHead
  , Format_Orbit
  , Format_Spin
  , Format_Ring
  , Format_Color_C
  , Format_Properties_C
  , Format_Properties_T
  , Format_Resource
  , Format_Precession
  , Format_Position
  , Format_Rotation
  , Format_Scale
  , Format_Placement_C
  , Format_Type_C
  , Format_Type_P
  , Format_Type_T
  , IPstob
  , IsBody_C
  , IsRing_C
  , Format_RMCObject
  , Json_RMCObject
  , Format_RMPObject
  , Json_RMPObject
  , Json_RMRoot
  , Format_RMTObject
  , Json_RMTObject
  , call_Event_Push
  , etl_Events
  , call_Error ]

end SpatialFabric.Stock
