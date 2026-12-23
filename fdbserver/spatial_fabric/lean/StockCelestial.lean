/-
 * StockCelestial.lean
 *
 * This source file is part of the V-Sekai fork of FoundationDB.
 *
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 *
 * Transcribed from MetaversalCorp/MSF_Map_Db at commit 8fd13614cf66a068da11f2593d7a855050b74df7,
 * Copyright 2025 Metaversal Corporation, licensed under the Apache License, Version 2.0. The SQL files
 * transcribed:
 * MySQL/Procedures/RMCObject/call_RMCObject_Delete_Descendants.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Event.sql, MySQL/Procedures/RMCObject/call_RMCObject_Event_Bound.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Event_Name.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Event_Orbit.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Event_Owner.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Event_Position.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Event_Precession.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Event_Properties.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Event_RMCObject_Close.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Event_RMCObject_Open.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Event_RMTObject_Close.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Event_RMTObject_Open.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Event_Resource.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Event_Ring.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Event_Rotation.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Event_Scale.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Event_Spin.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Event_Type.sql, MySQL/Procedures/RMCObject/call_RMCObject_Log.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Select.sql, MySQL/Procedures/RMCObject/call_RMCObject_Validate.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Validate_Bound.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Validate_Name.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Validate_Orbit.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Validate_Orbit_Spin.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Validate_Owner.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Validate_Placement.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Validate_Position.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Validate_Precession.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Validate_Properties.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Validate_Resource.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Validate_Ring.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Validate_Rotation.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Validate_Scale.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Validate_Spin.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Validate_Transform.sql,
 * MySQL/Procedures/RMCObject/call_RMCObject_Validate_Type.sql,
 * MySQL/Procedures/RMCObject/get_RMCObject_Update.sql, MySQL/Procedures/RMCObject/search_RMCObject.sql,
 * MySQL/Procedures/RMCObject/set_RMCObject_Bound.sql, MySQL/Procedures/RMCObject/set_RMCObject_Name.sql,
 * MySQL/Procedures/RMCObject/set_RMCObject_Orbit.sql, MySQL/Procedures/RMCObject/set_RMCObject_Owner.sql,
 * MySQL/Procedures/RMCObject/set_RMCObject_Position.sql, MySQL/Procedures/RMCObject/set_RMCObject_Precession.sql,
 * MySQL/Procedures/RMCObject/set_RMCObject_Properties.sql,
 * MySQL/Procedures/RMCObject/set_RMCObject_RMCObject_Close.sql,
 * MySQL/Procedures/RMCObject/set_RMCObject_RMCObject_Open.sql,
 * MySQL/Procedures/RMCObject/set_RMCObject_RMTObject_Close.sql,
 * MySQL/Procedures/RMCObject/set_RMCObject_RMTObject_Open.sql,
 * MySQL/Procedures/RMCObject/set_RMCObject_Resource.sql, MySQL/Procedures/RMCObject/set_RMCObject_Ring.sql,
 * MySQL/Procedures/RMCObject/set_RMCObject_Rotation.sql, MySQL/Procedures/RMCObject/set_RMCObject_Scale.sql,
 * MySQL/Procedures/RMCObject/set_RMCObject_Spin.sql, MySQL/Procedures/RMCObject/set_RMCObject_Type.sql.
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
# The stock procedures of `RMCObject`.

Each stock routine the service's actions reach, as a value of the syntax of `StockSql`: the same name,
the same parameters, and the same statements in the same order. Nothing is repaired: a call with too few
arguments, two cells read in exchanged order, a variable left NULL and then tested, are all here as the
stock text has them. Comments and layout are not carried over.

The text below was written by a reader of the SQL, kept outside this tree, that stops at any construct it
does not know. It is not to be edited by hand: a change here is a change to what stock is said to do.
-/
namespace SpatialFabric.Stock

set_option maxRecDepth 4096

def call_RMCObject_Delete_Descendants : Routine :=
  { name := "call_RMCObject_Delete_Descendants", kind := .procedure,
    parameters := [input "twRMCObjectIx" .bigint, output "bError" .int],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMROOT"] .int (some (int 70))
      , .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["nCount"] .int none
      , .if_
          [ ( is_null (v "twRMCObjectIx")
            , [ .insert
                  "CObject"
                  ["ObjectHead_Self_twObjectIx"]
                  (.query
                    (recursive
                      "Tree"
                      (select
                        [(col "oa" "ObjectHead_Self_twObjectIx", none)]
                        (source := some (table "Root" (some "p")))
                        (joins :=
                            [ ( table "RMCObject" (some "oa")
                              , and_
                                  (eq (col "oa" "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMROOT"))
                                  (eq
                                    (col "oa" "ObjectHead_Parent_twObjectIx")
                                    (col "p" "ObjectHead_Self_twObjectIx"))) ]))
                      (select
                        [(col "ob" "ObjectHead_Self_twObjectIx", none)]
                        (source := some (table "Tree" (some "t")))
                        (joins :=
                            [ ( table "RMCObject" (some "ob")
                              , and_
                                  (eq (col "ob" "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMCOBJECT"))
                                  (eq
                                    (col "ob" "ObjectHead_Parent_twObjectIx")
                                    (col "t" "ObjectHead_Self_twObjectIx"))) ]))
                      (select [(v "ObjectHead_Self_twObjectIx", none)] (source := some (table "Tree" none)))))
              , .set "bError" (int 0)
              , .set "nCount" (int 0) ]) ]
          [ .insert
              "CObject"
              ["ObjectHead_Self_twObjectIx"]
              (.query
                (recursive
                  "Tree"
                  (select
                    [(col "oa" "ObjectHead_Self_twObjectIx", none)]
                    (source := some (table "RMCObject" (some "oa")))
                    (condition :=
                        some
                          (and_
                            (eq (col "oa" "ObjectHead_Self_wClass") (v "SBO_CLASS_RMCOBJECT"))
                            (eq (col "oa" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx")))))
                  (select
                    [(col "ob" "ObjectHead_Self_twObjectIx", none)]
                    (source := some (table "Tree" (some "t")))
                    (joins :=
                        [ ( table "RMCObject" (some "ob")
                          , and_
                              (eq (col "ob" "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMCOBJECT"))
                              (eq (col "ob" "ObjectHead_Parent_twObjectIx") (col "t" "ObjectHead_Self_twObjectIx"))) ]))
                  (select [(v "ObjectHead_Self_twObjectIx", none)] (source := some (table "Tree" none)))))
          , .set "bError" (int 0)
          , .set "nCount" (int 1) ]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .delete
                  (some "o")
                  (table "CObject" (some "p"))
                  [ ( table "RMCObject" (some "o")
                    , eq (col "o" "ObjectHead_Self_twObjectIx") (col "p" "ObjectHead_Self_twObjectIx")) ]
                  none
              , .set "bError" (fn "IF" [ge (fn "ROW_COUNT" []) (v "nCount"), int 0, int 1]) ]) ]
          [] ] }

def call_RMCObject_Event : Routine :=
  { name := "call_RMCObject_Event", kind := .procedure,
    parameters := [input "twRMCObjectIx" .bigint, output "twEventIz" .bigint, output "bError" .int],
    returns := none,
    body :=
      [ .select_into
          (plain
            (select
              [(v "ObjectHead_twEventIz", none)]
              (source := some (table "RMCObject" none))
              (condition := some (eq (v "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx")))))
          ["twEventIz"]
      , .update
          (table "RMCObject" none)
          []
          [("ObjectHead_twEventIz", add (v "ObjectHead_twEventIz") (int 1))]
          (some (eq (v "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx")))
      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ] }

def call_RMCObject_Event_Bound : Routine :=
  { name := "call_RMCObject_Event_Bound", kind := .procedure,
    parameters :=
      [ input "twRMCObjectIx" .bigint
      , input "Bound_dX" .double
      , input "Bound_dY" .double
      , input "Bound_dZ" .double
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_NULL"] .int (some (int 0))
      , .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL"] .int (some (int 16))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMCObject_Event" [v "twRMCObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .update
                  (table "RMCObject" (some "o"))
                  []
                  [("Bound_dX", v "Bound_dX"), ("Bound_dY", v "Bound_dY"), ("Bound_dZ", v "Bound_dZ")]
                  (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx")))
              , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1])
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .insert
                          "Event"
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
                                [ (text "BOUND", none)
                                , (v "SBO_CLASS_RMCOBJECT", none)
                                , (v "twRMCObjectIx", none)
                                , (v "SBO_CLASS_NULL", none)
                                , (int 0, none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL", none)
                                , (v "twEventIz", none)
                                , ( fn "Format_Change" [fn "Format_Bound" [v "Bound_dX", v "Bound_dY", v "Bound_dZ"]]
                                  , none)
                                , (text "{ }", none)
                                , (text "{ }", none) ])))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMCObject_Event_Name : Routine :=
  { name := "call_RMCObject_Event_Name", kind := .procedure,
    parameters := [input "twRMCObjectIx" .bigint, input "Name_wsRMCObjectId" (.varchar 48), output "bError" .int],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_NULL"] .int (some (int 0))
      , .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL"] .int (some (int 16))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMCObject_Event" [v "twRMCObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .update
                  (table "RMCObject" (some "o"))
                  []
                  [("Name_wsRMCObjectId", v "Name_wsRMCObjectId")]
                  (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx")))
              , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1])
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .insert
                          "Event"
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
                                [ (text "NAME", none)
                                , (v "SBO_CLASS_RMCOBJECT", none)
                                , (v "twRMCObjectIx", none)
                                , (v "SBO_CLASS_NULL", none)
                                , (int 0, none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL", none)
                                , (v "twEventIz", none)
                                , (fn "Format_Change" [fn "Format_Name" [v "Name_wsRMCObjectId"]], none)
                                , (text "{ }", none)
                                , (text "{ }", none) ])))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMCObject_Event_Orbit : Routine :=
  { name := "call_RMCObject_Event_Orbit", kind := .procedure,
    parameters :=
      [ input "twRMCObjectIx" .bigint
      , input "Orbit_dttxPeriod" .bigint
      , input "Orbit_dttxOrigin" .bigint
      , input "Orbit_dA" .double
      , input "Orbit_dB" .double
      , input "Orbit_Precession_dX" .double
      , input "Orbit_Precession_dY" .double
      , input "Orbit_Precession_dZ" .double
      , input "Orbit_Axis_dX" .double
      , input "Orbit_Axis_dY" .double
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_NULL"] .int (some (int 0))
      , .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL"] .int (some (int 16))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMCObject_Event" [v "twRMCObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .update
                  (table "RMCObject" (some "o"))
                  []
                  [ ("Properties_fBrightness", v "Orbit_Axis_dX")
                  , ("Properties_fReflectivity", v "Orbit_Axis_dY")
                  , ("Orbit_Spin_dttxPeriod", v "Orbit_dttxPeriod")
                  , ("Orbit_Spin_dttxOrigin", v "Orbit_dttxOrigin")
                  , ("Orbit_Spin_dA", v "Orbit_dA")
                  , ("Orbit_Spin_dB", v "Orbit_dB")
                  , ("Transform_Position_dX", v "Orbit_Precession_dX")
                  , ("Transform_Position_dY", v "Orbit_Precession_dY")
                  , ("Transform_Position_dZ", v "Orbit_Precession_dZ") ]
                  (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx")))
              , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1])
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .insert
                          "Event"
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
                                [ (text "ORBIT", none)
                                , (v "SBO_CLASS_RMCOBJECT", none)
                                , (v "twRMCObjectIx", none)
                                , (v "SBO_CLASS_NULL", none)
                                , (int 0, none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL", none)
                                , (v "twEventIz", none)
                                , ( fn
                                      "Format_Change"
                                      [ fn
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
                                          , col "c" "Properties_fReflectivity" ] ]
                                  , none)
                                , (text "{ }", none)
                                , (text "{ }", none) ]
                                (source := some (table "RMCObject" (some "c")))
                                (condition := some (eq (col "c" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx"))))))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMCObject_Event_Owner : Routine :=
  { name := "call_RMCObject_Event_Owner", kind := .procedure,
    parameters := [input "twRMCObjectIx" .bigint, input "Owner_twRPersonaIx" .bigint, output "bError" .int],
    returns := none,
    body :=
      [ .update
          (table "RMCObject" (some "o"))
          []
          [("Owner_twRPersonaIx", v "Owner_twRPersonaIx")]
          (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx")))
      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ] }

def call_RMCObject_Event_Position : Routine :=
  { name := "call_RMCObject_Event_Position", kind := .procedure,
    parameters :=
      [ input "twRMCObjectIx" .bigint
      , input "Transform_Position_dX" .double
      , input "Transform_Position_dY" .double
      , input "Transform_Position_dZ" .double
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_NULL"] .int (some (int 0))
      , .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL"] .int (some (int 16))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMCObject_Event" [v "twRMCObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .update
                  (table "RMCObject" (some "o"))
                  []
                  [ ( "Properties_fBrightness"
                    , fn
                        "IF"
                        [ and_
                            (and_
                              (ne (col "o" "Orbit_Spin_dttxPeriod") (int 0))
                              (gt (col "o" "Orbit_Spin_dA") (int 0)))
                            (gt (col "o" "Orbit_Spin_dB") (int 0))
                        , int 0
                        , col "o" "Properties_fBrightness" ])
                  , ( "Properties_fReflectivity"
                    , fn
                        "IF"
                        [ and_
                            (and_
                              (ne (col "o" "Orbit_Spin_dttxPeriod") (int 0))
                              (gt (col "o" "Orbit_Spin_dA") (int 0)))
                            (gt (col "o" "Orbit_Spin_dB") (int 0))
                        , int 0
                        , col "o" "Properties_fReflectivity" ])
                  , ("Orbit_Spin_dttxPeriod", int 0)
                  , ("Orbit_Spin_dttxOrigin", int 0)
                  , ("Orbit_Spin_dA", int 0)
                  , ("Orbit_Spin_dB", int 0)
                  , ("Transform_Position_dX", v "Transform_Position_dX")
                  , ("Transform_Position_dY", v "Transform_Position_dY")
                  , ("Transform_Position_dZ", v "Transform_Position_dZ") ]
                  (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx")))
              , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1])
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .insert
                          "Event"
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
                                [ (text "POSITION", none)
                                , (v "SBO_CLASS_RMCOBJECT", none)
                                , (v "twRMCObjectIx", none)
                                , (v "SBO_CLASS_NULL", none)
                                , (int 0, none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL", none)
                                , (v "twEventIz", none)
                                , ( fn
                                      "Format_Change"
                                      [ fn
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
                                          , col "c" "Properties_fReflectivity" ] ]
                                  , none)
                                , (text "{ }", none)
                                , (text "{ }", none) ]
                                (source := some (table "RMCObject" (some "c")))
                                (condition := some (eq (col "c" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx"))))))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMCObject_Event_Precession : Routine :=
  { name := "call_RMCObject_Event_Precession", kind := .procedure,
    parameters :=
      [ input "twRMCObjectIx" .bigint
      , input "Precession_dX" .double
      , input "Precession_dY" .double
      , input "Precession_dZ" .double
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_NULL"] .int (some (int 0))
      , .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL"] .int (some (int 16))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMCObject_Event" [v "twRMCObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .update
                  (table "RMCObject" (some "o"))
                  []
                  [ ( "Properties_fBrightness"
                    , fn
                        "IF"
                        [ and_
                            (and_
                              (ne (col "o" "Orbit_Spin_dttxPeriod") (int 0))
                              (gt (col "o" "Orbit_Spin_dA") (int 0)))
                            (gt (col "o" "Orbit_Spin_dB") (int 0))
                        , int 0
                        , col "o" "Properties_fBrightness" ])
                  , ( "Properties_fReflectivity"
                    , fn
                        "IF"
                        [ and_
                            (and_
                              (ne (col "o" "Orbit_Spin_dttxPeriod") (int 0))
                              (gt (col "o" "Orbit_Spin_dA") (int 0)))
                            (gt (col "o" "Orbit_Spin_dB") (int 0))
                        , int 0
                        , col "o" "Properties_fReflectivity" ])
                  , ("Orbit_Spin_dttxPeriod", int 0)
                  , ("Orbit_Spin_dttxOrigin", int 0)
                  , ("Orbit_Spin_dA", int 0)
                  , ("Orbit_Spin_dB", int 0)
                  , ("Transform_Position_dX", v "Precession_dX")
                  , ("Transform_Position_dY", v "Precession_dY")
                  , ("Transform_Position_dZ", v "Precession_dZ") ]
                  (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx")))
              , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1])
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .insert
                          "Event"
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
                                [ (text "PRECESSION", none)
                                , (v "SBO_CLASS_RMCOBJECT", none)
                                , (v "twRMCObjectIx", none)
                                , (v "SBO_CLASS_NULL", none)
                                , (int 0, none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL", none)
                                , (v "twEventIz", none)
                                , ( fn
                                      "Format_Change"
                                      [ fn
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
                                          , col "c" "Properties_fReflectivity" ] ]
                                  , none)
                                , (text "{ }", none)
                                , (text "{ }", none) ]
                                (source := some (table "RMCObject" (some "c")))
                                (condition := some (eq (col "c" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx"))))))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMCObject_Event_Properties : Routine :=
  { name := "call_RMCObject_Event_Properties", kind := .procedure,
    parameters :=
      [ input "twRMCObjectIx" .bigint
      , input "Properties_fMass" .float
      , input "Properties_fGravity" .float
      , input "Properties_fColor" .float
      , input "Properties_fBrightness" .float
      , input "Properties_fReflectivity" .float
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_NULL"] .int (some (int 0))
      , .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL"] .int (some (int 16))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMCObject_Event" [v "twRMCObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .update
                  (table "RMCObject" (some "o"))
                  []
                  [ ("Properties_fMass", v "Properties_fMass")
                  , ("Properties_fGravity", v "Properties_fGravity")
                  , ("Properties_fColor", v "Properties_fColor")
                  , ( "Properties_fBrightness"
                    , fn
                        "IF"
                        [ and_
                            (and_
                              (ne (col "o" "Orbit_Spin_dttxPeriod") (int 0))
                              (gt (col "o" "Orbit_Spin_dA") (int 0)))
                            (gt (col "o" "Orbit_Spin_dB") (int 0))
                        , col "o" "Properties_fBrightness"
                        , v "Properties_fBrightness" ])
                  , ( "Properties_fReflectivity"
                    , fn
                        "IF"
                        [ and_
                            (and_
                              (ne (col "o" "Orbit_Spin_dttxPeriod") (int 0))
                              (gt (col "o" "Orbit_Spin_dA") (int 0)))
                            (gt (col "o" "Orbit_Spin_dB") (int 0))
                        , col "o" "Properties_fReflectivity"
                        , v "Properties_fReflectivity" ]) ]
                  (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx")))
              , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1])
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .insert
                          "Event"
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
                                [ (text "PROPERTIES", none)
                                , (v "SBO_CLASS_RMCOBJECT", none)
                                , (v "twRMCObjectIx", none)
                                , (v "SBO_CLASS_NULL", none)
                                , (int 0, none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL", none)
                                , (v "twEventIz", none)
                                , ( fn
                                      "Format_Change"
                                      [ fn
                                          "CONCAT"
                                          [ fn
                                              "Format_Properties_C"
                                              [ col "c" "Type_bType"
                                              , v "Properties_fMass"
                                              , v "Properties_fGravity"
                                              , v "Properties_fColor" ]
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
                                              , col "c" "Properties_fReflectivity" ] ] ]
                                  , none)
                                , (text "{ }", none)
                                , (text "{ }", none) ]
                                (source := some (table "RMCObject" (some "c")))
                                (condition := some (eq (col "c" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx"))))))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMCObject_Event_RMCObject_Close : Routine :=
  { name := "call_RMCObject_Event_RMCObject_Close", kind := .procedure,
    parameters := [input "twRMCObjectIx" .bigint, input "twRMCObjectIx_Close" .bigint, output "bError" .int],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_CLOSE"] .int (some (int 2))
      , .declare ["twEventIz"] .bigint none
      , .create_temporary "CObject" [column "ObjectHead_Self_twObjectIx" .bigint (not_null := true)]
      , .create_temporary "TObject" [column "ObjectHead_Self_twObjectIx" .bigint (not_null := true)]
      , .create_temporary "PObject" [column "ObjectHead_Self_twObjectIx" .bigint (not_null := true)]
      , .call "call_RMCObject_Event" [v "twRMCObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [.call "call_RMCObject_Delete_Descendants" [v "twRMCObjectIx_Close", v "bError"]]) ]
          []
      , .if_ [(eq (v "bError") (int 0), [.call "call_RMTObject_Delete_Descendants" [null, v "bError"]])] []
      , .if_ [(eq (v "bError") (int 0), [.call "call_RMPObject_Delete_Descendants" [null, v "bError"]])] []
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .insert
                  "Event"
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
                        [ (text "RMCOBJECT_CLOSE", none)
                        , (v "SBO_CLASS_RMCOBJECT", none)
                        , (v "twRMCObjectIx", none)
                        , (v "SBO_CLASS_RMCOBJECT", none)
                        , (v "twRMCObjectIx_Close", none)
                        , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_CLOSE", none)
                        , (v "twEventIz", none)
                        , (text "{ }", none)
                        , (text "{ }", none)
                        , (text "{ }", none) ])))
              , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
          []
      , .drop_temporary "CObject"
      , .drop_temporary "TObject"
      , .drop_temporary "PObject" ] }

def call_RMCObject_Event_RMCObject_Open : Routine :=
  { name := "call_RMCObject_Event_RMCObject_Open", kind := .procedure,
    parameters :=
      [ input "twRMCObjectIx" .bigint
      , input "Name_wsRMCObjectId" (.varchar 48)
      , input "Type_bType" .tinyint_unsigned
      , input "Type_bSubtype" .tinyint_unsigned
      , input "Type_bFiction" .tinyint_unsigned
      , input "Owner_twRPersonaIx" .bigint
      , input "Resource_qwResource" .bigint
      , input "Resource_sName" (.varchar 48)
      , input "Resource_sReference" (.varchar 128)
      , input "Transform_Position_dX" .double
      , input "Transform_Position_dY" .double
      , input "Transform_Position_dZ" .double
      , input "Transform_Rotation_dX" .double
      , input "Transform_Rotation_dY" .double
      , input "Transform_Rotation_dZ" .double
      , input "Transform_Rotation_dW" .double
      , input "Transform_Scale_dX" .double
      , input "Transform_Scale_dY" .double
      , input "Transform_Scale_dZ" .double
      , input "Orbit_Spin_dttxPeriod" .bigint
      , input "Orbit_Spin_dttxOrigin" .bigint
      , input "Orbit_Spin_dA" .double
      , input "Orbit_Spin_dB" .double
      , input "Bound_dX" .double
      , input "Bound_dY" .double
      , input "Bound_dZ" .double
      , input "Properties_fMass" .float
      , input "Properties_fGravity" .float
      , input "Properties_fColor" .float
      , input "Properties_fBrightness" .float
      , input "Properties_fReflectivity" .float
      , output "twRMCObjectIx_Open" .bigint
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_OPEN"] .int (some (int 1))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMCObject_Event" [v "twRMCObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .insert
                  "RMCObject"
                  [ "ObjectHead_Parent_wClass"
                  , "ObjectHead_Parent_twObjectIx"
                  , "ObjectHead_Self_wClass"
                  , "ObjectHead_twEventIz"
                  , "ObjectHead_wFlags"
                  , "Name_wsRMCObjectId"
                  , "Type_bType"
                  , "Type_bSubtype"
                  , "Type_bFiction"
                  , "Owner_twRPersonaIx"
                  , "Resource_qwResource"
                  , "Resource_sName"
                  , "Resource_sReference"
                  , "Transform_Position_dX"
                  , "Transform_Position_dY"
                  , "Transform_Position_dZ"
                  , "Transform_Rotation_dX"
                  , "Transform_Rotation_dY"
                  , "Transform_Rotation_dZ"
                  , "Transform_Rotation_dW"
                  , "Transform_Scale_dX"
                  , "Transform_Scale_dY"
                  , "Transform_Scale_dZ"
                  , "Orbit_Spin_dttxPeriod"
                  , "Orbit_Spin_dttxOrigin"
                  , "Orbit_Spin_dA"
                  , "Orbit_Spin_dB"
                  , "Bound_dX"
                  , "Bound_dY"
                  , "Bound_dZ"
                  , "Properties_fMass"
                  , "Properties_fGravity"
                  , "Properties_fColor"
                  , "Properties_fBrightness"
                  , "Properties_fReflectivity" ]
                  (.rows
                    [ [ v "SBO_CLASS_RMCOBJECT"
                      , v "twRMCObjectIx"
                      , v "SBO_CLASS_RMCOBJECT"
                      , int 0
                      , int 32
                      , v "Name_wsRMCObjectId"
                      , v "Type_bType"
                      , v "Type_bSubtype"
                      , v "Type_bFiction"
                      , v "Owner_twRPersonaIx"
                      , v "Resource_qwResource"
                      , v "Resource_sName"
                      , v "Resource_sReference"
                      , v "Transform_Position_dX"
                      , v "Transform_Position_dY"
                      , v "Transform_Position_dZ"
                      , v "Transform_Rotation_dX"
                      , v "Transform_Rotation_dY"
                      , v "Transform_Rotation_dZ"
                      , v "Transform_Rotation_dW"
                      , v "Transform_Scale_dX"
                      , v "Transform_Scale_dY"
                      , v "Transform_Scale_dZ"
                      , v "Orbit_Spin_dttxPeriod"
                      , v "Orbit_Spin_dttxOrigin"
                      , v "Orbit_Spin_dA"
                      , v "Orbit_Spin_dB"
                      , v "Bound_dX"
                      , v "Bound_dY"
                      , v "Bound_dZ"
                      , v "Properties_fMass"
                      , v "Properties_fGravity"
                      , v "Properties_fColor"
                      , v "Properties_fBrightness"
                      , v "Properties_fReflectivity" ] ])
              , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1])
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .set "twRMCObjectIx_Open" (fn "LAST_INSERT_ID" [])
                      , .insert
                          "Event"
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
                                [ (text "RMCOBJECT_OPEN", none)
                                , (v "SBO_CLASS_RMCOBJECT", none)
                                , (v "twRMCObjectIx", none)
                                , (v "SBO_CLASS_RMCOBJECT", none)
                                , (v "twRMCObjectIx_Open", none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_OPEN", none)
                                , (v "twEventIz", none)
                                , (text "{ }", none)
                                , (fn "Format_Change" [fn "Format_RMCObject" [v "twRMCObjectIx_Open"]], none)
                                , (text "{ }", none) ])))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMCObject_Event_RMTObject_Close : Routine :=
  { name := "call_RMCObject_Event_RMTObject_Close", kind := .procedure,
    parameters := [input "twRMCObjectIx" .bigint, input "twRMTObjectIx_Close" .bigint, output "bError" .int],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_CLOSE"] .int (some (int 2))
      , .declare ["twEventIz"] .bigint none
      , .declare ["nCount"] .int (some (int 0))
      , .create_temporary "TObject" [column "ObjectHead_Self_twObjectIx" .bigint (not_null := true)]
      , .create_temporary "PObject" [column "ObjectHead_Self_twObjectIx" .bigint (not_null := true)]
      , .call "call_RMCObject_Event" [v "twRMCObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [.call "call_RMTObject_Delete_Descendants" [v "twRMTObjectIx_Close", v "bError"]]) ]
          []
      , .if_ [(eq (v "bError") (int 0), [.call "call_RMPObject_Delete_Descendants" [null, v "bError"]])] []
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .insert
                  "Event"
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
                        [ (text "RMTOBJECT_CLOSE", none)
                        , (v "SBO_CLASS_RMCOBJECT", none)
                        , (v "twRMCObjectIx", none)
                        , (v "SBO_CLASS_RMTOBJECT", none)
                        , (v "twRMTObjectIx_Close", none)
                        , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_CLOSE", none)
                        , (v "twEventIz", none)
                        , (text "{ }", none)
                        , (text "{ }", none)
                        , (text "{ }", none) ])))
              , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
          []
      , .drop_temporary "TObject"
      , .drop_temporary "PObject" ] }

def call_RMCObject_Event_RMTObject_Open : Routine :=
  { name := "call_RMCObject_Event_RMTObject_Open", kind := .procedure,
    parameters :=
      [ input "twRMCObjectIx" .bigint
      , input "Name_wsRMTObjectId" (.varchar 48)
      , input "Type_bType" .tinyint_unsigned
      , input "Type_bSubtype" .tinyint_unsigned
      , input "Type_bFiction" .tinyint_unsigned
      , input "Owner_twRPersonaIx" .bigint
      , input "Resource_qwResource" .bigint
      , input "Resource_sName" (.varchar 48)
      , input "Resource_sReference" (.varchar 128)
      , input "Transform_Position_dX" .double
      , input "Transform_Position_dY" .double
      , input "Transform_Position_dZ" .double
      , input "Transform_Rotation_dX" .double
      , input "Transform_Rotation_dY" .double
      , input "Transform_Rotation_dZ" .double
      , input "Transform_Rotation_dW" .double
      , input "Transform_Scale_dX" .double
      , input "Transform_Scale_dY" .double
      , input "Transform_Scale_dZ" .double
      , input "Bound_dX" .double
      , input "Bound_dY" .double
      , input "Bound_dZ" .double
      , input "Properties_bLockToGround" .tinyint_unsigned
      , input "Properties_bYouth" .tinyint_unsigned
      , input "Properties_bAdult" .tinyint_unsigned
      , input "Properties_bAvatar" .tinyint_unsigned
      , output "twRMTObjectIx" .bigint
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_OPEN"] .int (some (int 1))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMCObject_Event" [v "twRMCObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .insert
                  "RMTObject"
                  [ "ObjectHead_Parent_wClass"
                  , "ObjectHead_Parent_twObjectIx"
                  , "ObjectHead_Self_wClass"
                  , "ObjectHead_twEventIz"
                  , "ObjectHead_wFlags"
                  , "Name_wsRMTObjectId"
                  , "Type_bType"
                  , "Type_bSubtype"
                  , "Type_bFiction"
                  , "Owner_twRPersonaIx"
                  , "Resource_qwResource"
                  , "Resource_sName"
                  , "Resource_sReference"
                  , "Transform_Position_dX"
                  , "Transform_Position_dY"
                  , "Transform_Position_dZ"
                  , "Transform_Rotation_dX"
                  , "Transform_Rotation_dY"
                  , "Transform_Rotation_dZ"
                  , "Transform_Rotation_dW"
                  , "Transform_Scale_dX"
                  , "Transform_Scale_dY"
                  , "Transform_Scale_dZ"
                  , "Bound_dX"
                  , "Bound_dY"
                  , "Bound_dZ"
                  , "Properties_bLockToGround"
                  , "Properties_bYouth"
                  , "Properties_bAdult"
                  , "Properties_bAvatar" ]
                  (.rows
                    [ [ v "SBO_CLASS_RMCOBJECT"
                      , v "twRMCObjectIx"
                      , v "SBO_CLASS_RMTOBJECT"
                      , int 0
                      , int 32
                      , v "Name_wsRMTObjectId"
                      , v "Type_bType"
                      , v "Type_bSubtype"
                      , v "Type_bFiction"
                      , v "Owner_twRPersonaIx"
                      , v "Resource_qwResource"
                      , v "Resource_sName"
                      , v "Resource_sReference"
                      , v "Transform_Position_dX"
                      , v "Transform_Position_dY"
                      , v "Transform_Position_dZ"
                      , v "Transform_Rotation_dX"
                      , v "Transform_Rotation_dY"
                      , v "Transform_Rotation_dZ"
                      , v "Transform_Rotation_dW"
                      , v "Transform_Scale_dX"
                      , v "Transform_Scale_dY"
                      , v "Transform_Scale_dZ"
                      , v "Bound_dX"
                      , v "Bound_dY"
                      , v "Bound_dZ"
                      , v "Properties_bLockToGround"
                      , v "Properties_bYouth"
                      , v "Properties_bAdult"
                      , v "Properties_bAvatar" ] ])
              , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1])
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .set "twRMTObjectIx" (fn "LAST_INSERT_ID" [])
                      , .insert
                          "Event"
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
                                [ (text "RMTOBJECT_OPEN", none)
                                , (v "SBO_CLASS_RMCOBJECT", none)
                                , (v "twRMCObjectIx", none)
                                , (v "SBO_CLASS_RMTOBJECT", none)
                                , (v "twRMTObjectIx", none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_OPEN", none)
                                , (v "twEventIz", none)
                                , (text "{ }", none)
                                , (fn "Format_Change" [fn "Format_RMTObject" [v "twRMTObjectIx"]], none)
                                , (text "{ }", none) ])))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMCObject_Event_Resource : Routine :=
  { name := "call_RMCObject_Event_Resource", kind := .procedure,
    parameters :=
      [ input "twRMCObjectIx" .bigint
      , input "Resource_qwResource" .bigint
      , input "Resource_sName" (.varchar 48)
      , input "Resource_sReference" (.varchar 128)
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_NULL"] .int (some (int 0))
      , .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL"] .int (some (int 16))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMCObject_Event" [v "twRMCObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .update
                  (table "RMCObject" (some "o"))
                  []
                  [ ("Resource_qwResource", v "Resource_qwResource")
                  , ("Resource_sName", v "Resource_sName")
                  , ("Resource_sReference", v "Resource_sReference") ]
                  (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx")))
              , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1])
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .insert
                          "Event"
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
                                [ (text "RESOURCE", none)
                                , (v "SBO_CLASS_RMCOBJECT", none)
                                , (v "twRMCObjectIx", none)
                                , (v "SBO_CLASS_NULL", none)
                                , (int 0, none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL", none)
                                , (v "twEventIz", none)
                                , ( fn
                                      "Format_Change"
                                      [ fn
                                          "Format_Resource"
                                          [ col "c" "Type_bSubtype"
                                          , v "Resource_qwResource"
                                          , v "Resource_sName"
                                          , v "Resource_sReference" ] ]
                                  , none)
                                , (text "{ }", none)
                                , (text "{ }", none) ]
                                (source := some (table "RMCObject" (some "c")))
                                (condition := some (eq (col "c" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx"))))))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMCObject_Event_Ring : Routine :=
  { name := "call_RMCObject_Event_Ring", kind := .procedure,
    parameters :=
      [input "twRMCObjectIx" .bigint, input "Ring_dInner" .double, input "Ring_dOuter" .double, output "bError" .int],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_NULL"] .int (some (int 0))
      , .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL"] .int (some (int 16))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMCObject_Event" [v "twRMCObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .update
                  (table "RMCObject" (some "o"))
                  []
                  [ ( "Properties_fBrightness"
                    , fn
                        "IF"
                        [ and_
                            (and_
                              (ne (col "o" "Orbit_Spin_dttxPeriod") (int 0))
                              (gt (col "o" "Orbit_Spin_dA") (int 0)))
                            (gt (col "o" "Orbit_Spin_dB") (int 0))
                        , int 0
                        , col "o" "Properties_fBrightness" ])
                  , ( "Properties_fReflectivity"
                    , fn
                        "IF"
                        [ and_
                            (and_
                              (ne (col "o" "Orbit_Spin_dttxPeriod") (int 0))
                              (gt (col "o" "Orbit_Spin_dA") (int 0)))
                            (gt (col "o" "Orbit_Spin_dB") (int 0))
                        , int 0
                        , col "o" "Properties_fReflectivity" ])
                  , ("Orbit_Spin_dttxPeriod", int 0)
                  , ("Orbit_Spin_dttxOrigin", int 0)
                  , ("Orbit_Spin_dA", v "Ring_dOuter")
                  , ("Orbit_Spin_dB", v "Ring_dInner")
                  , ("Transform_Position_dX", int 0)
                  , ("Transform_Position_dY", int 0)
                  , ("Transform_Position_dZ", int 0) ]
                  (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx")))
              , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1])
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .insert
                          "Event"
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
                                [ (text "RING", none)
                                , (v "SBO_CLASS_RMCOBJECT", none)
                                , (v "twRMCObjectIx", none)
                                , (v "SBO_CLASS_NULL", none)
                                , (int 0, none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL", none)
                                , (v "twEventIz", none)
                                , ( fn
                                      "Format_Change"
                                      [ fn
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
                                          , col "c" "Properties_fReflectivity" ] ]
                                  , none)
                                , (text "{ }", none)
                                , (text "{ }", none) ]
                                (source := some (table "RMCObject" (some "c")))
                                (condition := some (eq (col "c" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx"))))))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMCObject_Event_Rotation : Routine :=
  { name := "call_RMCObject_Event_Rotation", kind := .procedure,
    parameters :=
      [ input "twRMCObjectIx" .bigint
      , input "Transform_Rotation_dX" .double
      , input "Transform_Rotation_dY" .double
      , input "Transform_Rotation_dZ" .double
      , input "Transform_Rotation_dW" .double
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_NULL"] .int (some (int 0))
      , .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL"] .int (some (int 16))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMCObject_Event" [v "twRMCObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .update
                  (table "RMCObject" (some "o"))
                  []
                  [ ("Transform_Rotation_dX", v "Transform_Rotation_dX")
                  , ("Transform_Rotation_dY", v "Transform_Rotation_dY")
                  , ("Transform_Rotation_dZ", v "Transform_Rotation_dZ")
                  , ("Transform_Rotation_dW", v "Transform_Rotation_dW") ]
                  (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx")))
              , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1])
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .insert
                          "Event"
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
                                [ (text "ROTATION", none)
                                , (v "SBO_CLASS_RMCOBJECT", none)
                                , (v "twRMCObjectIx", none)
                                , (v "SBO_CLASS_NULL", none)
                                , (int 0, none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL", none)
                                , (v "twEventIz", none)
                                , ( fn
                                      "Format_Change"
                                      [ fn
                                          "Format_Rotation"
                                          [ v "Transform_Rotation_dX"
                                          , v "Transform_Rotation_dY"
                                          , v "Transform_Rotation_dZ"
                                          , v "Transform_Rotation_dW" ] ]
                                  , none)
                                , (text "{ }", none)
                                , (text "{ }", none) ]
                                (source := some (table "RMCObject" (some "c")))
                                (condition := some (eq (col "c" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx"))))))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMCObject_Event_Scale : Routine :=
  { name := "call_RMCObject_Event_Scale", kind := .procedure,
    parameters :=
      [ input "twRMCObjectIx" .bigint
      , input "Transform_Scale_dX" .double
      , input "Transform_Scale_dY" .double
      , input "Transform_Scale_dZ" .double
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_NULL"] .int (some (int 0))
      , .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL"] .int (some (int 16))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMCObject_Event" [v "twRMCObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .update
                  (table "RMCObject" (some "o"))
                  []
                  [ ("Transform_Scale_dX", v "Transform_Scale_dX")
                  , ("Transform_Scale_dY", v "Transform_Scale_dY")
                  , ("Transform_Scale_dZ", v "Transform_Scale_dZ") ]
                  (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx")))
              , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1])
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .insert
                          "Event"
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
                                [ (text "SCALE", none)
                                , (v "SBO_CLASS_RMCOBJECT", none)
                                , (v "twRMCObjectIx", none)
                                , (v "SBO_CLASS_NULL", none)
                                , (int 0, none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL", none)
                                , (v "twEventIz", none)
                                , ( fn
                                      "Format_Change"
                                      [ fn
                                          "Format_Scale"
                                          [v "Transform_Scale_dX", v "Transform_Scale_dY", v "Transform_Scale_dZ"] ]
                                  , none)
                                , (text "{ }", none)
                                , (text "{ }", none) ]
                                (source := some (table "RMCObject" (some "c")))
                                (condition := some (eq (col "c" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx"))))))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMCObject_Event_Spin : Routine :=
  { name := "call_RMCObject_Event_Spin", kind := .procedure,
    parameters :=
      [ input "twRMCObjectIx" .bigint
      , input "Spin_dttxPeriod" .bigint
      , input "Spin_dttxOrigin" .bigint
      , input "Transform_Position_dX" .double
      , input "Transform_Position_dY" .double
      , input "Transform_Position_dZ" .double
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_NULL"] .int (some (int 0))
      , .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL"] .int (some (int 16))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMCObject_Event" [v "twRMCObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .update
                  (table "RMCObject" (some "o"))
                  []
                  [ ( "Properties_fBrightness"
                    , fn
                        "IF"
                        [ and_
                            (and_
                              (ne (col "o" "Orbit_Spin_dttxPeriod") (int 0))
                              (gt (col "o" "Orbit_Spin_dA") (int 0)))
                            (gt (col "o" "Orbit_Spin_dB") (int 0))
                        , int 0
                        , col "o" "Properties_fBrightness" ])
                  , ( "Properties_fReflectivity"
                    , fn
                        "IF"
                        [ and_
                            (and_
                              (ne (col "o" "Orbit_Spin_dttxPeriod") (int 0))
                              (gt (col "o" "Orbit_Spin_dA") (int 0)))
                            (gt (col "o" "Orbit_Spin_dB") (int 0))
                        , int 0
                        , col "o" "Properties_fReflectivity" ])
                  , ("Orbit_Spin_dttxPeriod", v "Spin_dttxPeriod")
                  , ("Orbit_Spin_dttxOrigin", v "Spin_dttxOrigin")
                  , ("Orbit_Spin_dA", int 0)
                  , ("Orbit_Spin_dB", int 0)
                  , ("Transform_Position_dX", v "Transform_Position_dX")
                  , ("Transform_Position_dY", v "Transform_Position_dY")
                  , ("Transform_Position_dZ", v "Transform_Position_dZ") ]
                  (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx")))
              , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1])
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .insert
                          "Event"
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
                                [ (text "SPIN", none)
                                , (v "SBO_CLASS_RMCOBJECT", none)
                                , (v "twRMCObjectIx", none)
                                , (v "SBO_CLASS_NULL", none)
                                , (int 0, none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL", none)
                                , (v "twEventIz", none)
                                , ( fn
                                      "Format_Change"
                                      [ fn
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
                                          , col "c" "Properties_fReflectivity" ] ]
                                  , none)
                                , (text "{ }", none)
                                , (text "{ }", none) ]
                                (source := some (table "RMCObject" (some "c")))
                                (condition := some (eq (col "c" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx"))))))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMCObject_Event_Type : Routine :=
  { name := "call_RMCObject_Event_Type", kind := .procedure,
    parameters :=
      [ input "twRMCObjectIx" .bigint
      , input "Type_bType" .tinyint_unsigned
      , input "Type_bSubtype" .tinyint_unsigned
      , input "Type_bFiction" .tinyint_unsigned
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_NULL"] .int (some (int 0))
      , .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL"] .int (some (int 16))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMCObject_Event" [v "twRMCObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .update
                  (table "RMCObject" (some "o"))
                  []
                  [ ("Type_bType", v "Type_bType")
                  , ("Type_bSubtype", v "Type_bSubtype")
                  , ("Type_bFiction", v "Type_bFiction") ]
                  (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx")))
              , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1])
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .insert
                          "Event"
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
                                [ (text "TYPE", none)
                                , (v "SBO_CLASS_RMCOBJECT", none)
                                , (v "twRMCObjectIx", none)
                                , (v "SBO_CLASS_NULL", none)
                                , (int 0, none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL", none)
                                , (v "twEventIz", none)
                                , ( fn
                                      "Format_Change"
                                      [ fn
                                          "CONCAT"
                                          [ fn "Format_Type_C" [v "Type_bType", v "Type_bSubtype", v "Type_bFiction"]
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
                                          , fn "Format_Color_C" [col "c" "Type_bType", col "c" "Properties_fColor"]
                                          , fn
                                              "Format_Resource"
                                              [ col "c" "Type_bSubtype"
                                              , col "c" "Resource_qwResource"
                                              , col "c" "Resource_sName"
                                              , col "c" "Resource_sReference" ] ] ]
                                  , none)
                                , (text "{ }", none)
                                , (text "{ }", none) ]
                                (source := some (table "RMCObject" (some "c")))
                                (condition := some (eq (col "c" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx"))))))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMCObject_Log : Routine :=
  { name := "call_RMCObject_Log", kind := .procedure,
    parameters :=
      [ input "bOp" .tinyint_unsigned
      , input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMCObjectIx" .bigint
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["dwIPAddress"] (.binary 4) (some (fn "IPstob" [v "sIPAddress"]))
      , .insert
          "RMCObjectLog"
          ["bOp", "dwIPAddress", "twRPersonaIx", "twRMCObjectIx"]
          (.rows [[v "bOp", v "dwIPAddress", v "twRPersonaIx", v "twRMCObjectIx"]])
      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ] }

def call_RMCObject_Select : Routine :=
  { name := "call_RMCObject_Select", kind := .procedure,
    parameters := [input "nResultSet" .int],
    returns := none,
    body :=
      [ .declare ["OBJECTHEAD_FLAG_SUBSCRIBE_PARTIAL"] .int (some (int 16))
      , .declare ["OBJECTHEAD_FLAG_SUBSCRIBE_FULL"] .int (some (int 32))
      , .select
          (plain
            (select
              [ ( fn
                    "Json_RMCObject"
                    [ col "x" "ObjectHead_Self_twObjectIx"
                    , fn
                        "IF"
                        [ eq (v "nResultSet") (int 0)
                        , v "OBJECTHEAD_FLAG_SUBSCRIBE_FULL"
                        , v "OBJECTHEAD_FLAG_SUBSCRIBE_PARTIAL" ] ]
                , some "Object") ]
              (source := some (table "Results" (some "x")))
              (condition := some (eq (col "x" "nResultSet") (v "nResultSet"))))) ] }

def call_RMCObject_Validate : Routine :=
  { name := "call_RMCObject_Validate", kind := .procedure,
    parameters :=
      [ input "twRPersonaIx" .bigint
      , input "twRMCObjectIx" .bigint
      , output "ObjectHead_Parent_wClass" .smallint
      , output "ObjectHead_Parent_twObjectIx" .bigint
      , both "nError" .int ],
    returns := none,
    body :=
      [ .declare ["bAdmin"] .int (some (int 0))
      , .declare ["nCount"] .int none
      , .if_
          [ ( exists_
                (plain
                  (select
                    [(int 1, none)]
                    (source := some (table "Admin" (some "a")))
                    (condition := some (eq (col "a" "twRPersonaIx") (v "twRPersonaIx")))))
            , [.set "bAdmin" (int 1)]) ]
          []
      , .select_into
          (plain
            (select
              [(col "o" "ObjectHead_Parent_wClass", none), (col "o" "ObjectHead_Parent_twObjectIx", none)]
              (source := some (table "RMCObject" (some "o")))
              (condition := some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx")))))
          ["ObjectHead_Parent_wClass", "ObjectHead_Parent_twObjectIx"]
      , .set "nCount" (fn "ROW_COUNT" [])
      , .if_
          [ (le (v "twRPersonaIx") (int 0), [.call "call_Error" [int 1, text "twRPersonaIx is invalid", v "nError"]])
          , ( le (v "twRMCObjectIx") (int 0)
            , [.call "call_Error" [int 2, text "twRMCObjectIx is invalid", v "nError"]])
          , (ne (v "nCount") (int 1), [.call "call_Error" [int 3, text "twRMCObjectIx is unknown", v "nError"]])
          , (eq (v "bAdmin") (int 0), [.call "call_Error" [int 4, text "Invalid rights", v "nError"]]) ]
          [] ] }

def call_RMCObject_Validate_Bound : Routine :=
  { name := "call_RMCObject_Validate_Bound", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Bound_dX" .double
      , input "Bound_dY" .double
      , input "Bound_dZ" .double
      , both "nError" .int ],
    returns := none,
    body :=
      [ .if_
          [ ( or_ (is_null (v "Bound_dX")) (ne (v "Bound_dX") (v "Bound_dX"))
            , [.call "call_Error" [int 21, text "Bound_dX is NULL or NaN", v "nError"]])
          , (lt (v "Bound_dX") (int 0), [.call "call_Error" [int 21, text "Bound_dX is invalid", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Bound_dY")) (ne (v "Bound_dY") (v "Bound_dY"))
            , [.call "call_Error" [int 21, text "Bound_dY is NULL or NaN", v "nError"]])
          , (lt (v "Bound_dY") (int 0), [.call "call_Error" [int 21, text "Bound_dY is invalid", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Bound_dZ")) (ne (v "Bound_dZ") (v "Bound_dZ"))
            , [.call "call_Error" [int 21, text "Bound_dZ is NULL or NaN", v "nError"]])
          , (lt (v "Bound_dZ") (int 0), [.call "call_Error" [int 21, text "Bound_dZ is invalid", v "nError"]]) ]
          []
      , .if_ [(eq (v "nError") (int 0), [.set "nError" (v "nError")])] [] ] }

def call_RMCObject_Validate_Name : Routine :=
  { name := "call_RMCObject_Validate_Name", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Name_wsRMCObjectId" (.varchar 48)
      , both "nError" .int ],
    returns := none,
    body :=
      [ .if_
          [ ( is_null (v "Name_wsRMCObjectId")
            , [.call "call_Error" [int 21, text "Name_wsRMCObjectId is NULL", v "nError"]]) ]
          [] ] }

def call_RMCObject_Validate_Orbit : Routine :=
  { name := "call_RMCObject_Validate_Orbit", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Orbit_dttxPeriod" .bigint
      , input "Orbit_dttxOrigin" .bigint
      , input "Orbit_dA" .double
      , input "Orbit_dB" .double
      , input "Orbit_Precession_dX" .double
      , input "Orbit_Precession_dY" .double
      , input "Orbit_Precession_dZ" .double
      , input "Orbit_Axis_dX" .double
      , input "Orbit_Axis_dY" .double
      , both "nError" .int ],
    returns := none,
    body :=
      [ .if_
          [ ( eq (fn "IsRing_C" [v "twRMCObjectIx"]) (int 1)
            , [.call "call_Error" [int 21, text "A ring's placement is set by set_RMCObject_Ring", v "nError"]])
          , ( eq (fn "IsBody_C" [v "twRMCObjectIx"]) (int 1)
            , [.call "call_Error" [int 21, text "A body's placement is set by set_RMCObject_Precession", v "nError"]]) ]
          []
      , .if_
          [ ( is_null (v "Orbit_dttxPeriod")
            , [.call "call_Error" [int 21, text "Orbit_dttxPeriod is NULL", v "nError"]])
          , ( eq (v "Orbit_dttxPeriod") (int 0)
            , [.call "call_Error" [int 21, text "Orbit_dttxPeriod is invalid", v "nError"]]) ]
          []
      , .if_
          [ ( is_null (v "Orbit_dttxOrigin")
            , [.call "call_Error" [int 21, text "Orbit_dttxOrigin is NULL", v "nError"]])
          , ( not_ (between (v "Orbit_dttxOrigin") (int 0) (fn "ABS" [v "Orbit_dttxPeriod"]))
            , [.call "call_Error" [int 21, text "Orbit_dttxOrigin is invalid", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Orbit_dA")) (ne (v "Orbit_dA") (v "Orbit_dA"))
            , [.call "call_Error" [int 21, text "Orbit_dA is NULL or NaN", v "nError"]])
          , (le (v "Orbit_dA") (int 0), [.call "call_Error" [int 21, text "Orbit_dA is invalid", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Orbit_dB")) (ne (v "Orbit_dB") (v "Orbit_dB"))
            , [.call "call_Error" [int 21, text "Orbit_dB is NULL or NaN", v "nError"]])
          , (le (v "Orbit_dB") (int 0), [.call "call_Error" [int 21, text "Orbit_dB is invalid", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Orbit_Precession_dX")) (ne (v "Orbit_Precession_dX") (v "Orbit_Precession_dX"))
            , [.call "call_Error" [int 21, text "Orbit_Precession_dX is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Orbit_Precession_dY")) (ne (v "Orbit_Precession_dY") (v "Orbit_Precession_dY"))
            , [.call "call_Error" [int 21, text "Orbit_Precession_dY is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Orbit_Precession_dZ")) (ne (v "Orbit_Precession_dZ") (v "Orbit_Precession_dZ"))
            , [.call "call_Error" [int 21, text "Orbit_Precession_dZ is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Orbit_Axis_dX")) (ne (v "Orbit_Axis_dX") (v "Orbit_Axis_dX"))
            , [.call "call_Error" [int 21, text "Orbit_Axis_dX is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Orbit_Axis_dY")) (ne (v "Orbit_Axis_dY") (v "Orbit_Axis_dY"))
            , [.call "call_Error" [int 21, text "Orbit_Axis_dY is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( and_
                (eq (v "nError") (int 0))
                (gt
                  (add (mul (v "Orbit_Axis_dX") (v "Orbit_Axis_dX")) (mul (v "Orbit_Axis_dY") (v "Orbit_Axis_dY")))
                  (int 1))
            , [.call "call_Error" [int 21, text "Orbit_Axis is invalid", v "nError"]]) ]
          [] ] }

def call_RMCObject_Validate_Orbit_Spin : Routine :=
  { name := "call_RMCObject_Validate_Orbit_Spin", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Orbit_Spin_dttxPeriod" .bigint
      , input "Orbit_Spin_dttxOrigin" .bigint
      , input "Orbit_Spin_dA" .double
      , input "Orbit_Spin_dB" .double
      , both "nError" .int ],
    returns := none,
    body :=
      [ .if_
          [ ( is_null (v "Orbit_Spin_dttxPeriod")
            , [.call "call_Error" [int 21, text "Orbit_Spin_dttxPeriod is NULL", v "nError"]]) ]
          []
      , .if_
          [ ( is_null (v "Orbit_Spin_dttxOrigin")
            , [.call "call_Error" [int 21, text "Orbit_Spin_dttxOrigin is NULL", v "nError"]])
          , ( not_ (between (v "Orbit_Spin_dttxOrigin") (int 0) (fn "ABS" [v "Orbit_Spin_dttxPeriod"]))
            , [.call "call_Error" [int 21, text "Orbit_Spin_dttxOrigin is invalid", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Orbit_Spin_dA")) (ne (v "Orbit_Spin_dA") (v "Orbit_Spin_dA"))
            , [.call "call_Error" [int 21, text "Orbit_Spin_dA is NULL or NaN", v "nError"]])
          , ( lt (v "Orbit_Spin_dA") (int 0)
            , [.call "call_Error" [int 21, text "Orbit_Spin_dA is invalid", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Orbit_Spin_dB")) (ne (v "Orbit_Spin_dB") (v "Orbit_Spin_dB"))
            , [.call "call_Error" [int 21, text "Orbit_Spin_dB is NULL or NaN", v "nError"]])
          , ( lt (v "Orbit_Spin_dB") (int 0)
            , [.call "call_Error" [int 21, text "Orbit_Spin_dB is invalid", v "nError"]]) ]
          []
      , .if_ [(eq (v "nError") (int 0), [.set "nError" (v "nError")])] [] ] }

def call_RMCObject_Validate_Owner : Routine :=
  { name := "call_RMCObject_Validate_Owner", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Owner_twRPersonaIx" .bigint
      , both "nError" .int ],
    returns := none,
    body :=
      [ .if_
          [ ( is_null (v "Owner_twRPersonaIx")
            , [.call "call_Error" [int 21, text "Owner_twRPersonaIx is NULL", v "nError"]])
          , ( not_ (between (v "Owner_twRPersonaIx") (int 1) (int 281474976710652))
            , [.call "call_Error" [int 21, text "Owner_twRPersonaIx is invalid", v "nError"]]) ]
          [] ] }

def call_RMCObject_Validate_Placement : Routine :=
  { name := "call_RMCObject_Validate_Placement", kind := .procedure,
    parameters :=
      [ input "Type_bType" .tinyint_unsigned
      , input "Type_bSubtype" .tinyint_unsigned
      , input "Transform_Position_dX" .double
      , input "Transform_Position_dY" .double
      , input "Transform_Position_dZ" .double
      , input "Orbit_Spin_dttxPeriod" .bigint
      , input "Orbit_Spin_dA" .double
      , input "Orbit_Spin_dB" .double
      , input "Properties_fBrightness" .float
      , input "Properties_fReflectivity" .float
      , both "nError" .int ],
    returns := none,
    body :=
      [ .declare ["MVO_RMCOBJECT_TYPE_STAR"] .int (some (int 10))
      , .declare ["MVO_RMCOBJECT_TYPE_PLANET"] .int (some (int 12))
      , .declare ["MVO_RMCOBJECT_TYPE_MOON"] .int (some (int 14))
      , .declare ["MVO_RMCOBJECT_TYPE_DEBRIS"] .int (some (int 16))
      , .declare ["MVO_RMCOBJECT_TYPE_SATELLITE"] .int (some (int 18))
      , .declare ["MVO_RMCOBJECT_SUBTYPE_DEBRIS_RING"] .int (some (int 1))
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .if_
                  [ ( and_
                        (eq (v "Type_bType") (v "MVO_RMCOBJECT_TYPE_DEBRIS"))
                        (eq (v "Type_bSubtype") (v "MVO_RMCOBJECT_SUBTYPE_DEBRIS_RING"))
                    , [ .if_
                          [ ( or_
                                (or_
                                  (or_
                                    (ne (v "Orbit_Spin_dttxPeriod") (int 0))
                                    (ne (v "Transform_Position_dX") (int 0)))
                                  (ne (v "Transform_Position_dY") (int 0)))
                                (ne (v "Transform_Position_dZ") (int 0))
                            , [.call "call_Error" [int 21, text "A ring has no orbit, spin or position", v "nError"]])
                          , ( or_ (le (v "Orbit_Spin_dB") (int 0)) (le (v "Orbit_Spin_dA") (v "Orbit_Spin_dB"))
                            , [ .call
                                  "call_Error"
                                  [int 21, text "A ring needs 0 < Orbit_Spin_dB < Orbit_Spin_dA", v "nError"] ]) ]
                          [] ])
                  , ( in_list
                        (v "Type_bType")
                        [ v "MVO_RMCOBJECT_TYPE_STAR"
                        , v "MVO_RMCOBJECT_TYPE_PLANET"
                        , v "MVO_RMCOBJECT_TYPE_MOON"
                        , v "MVO_RMCOBJECT_TYPE_DEBRIS"
                        , v "MVO_RMCOBJECT_TYPE_SATELLITE" ]
                    , [ .if_
                          [ ( or_
                                (or_ (ne (v "Orbit_Spin_dttxPeriod") (int 0)) (ne (v "Orbit_Spin_dA") (int 0)))
                                (ne (v "Orbit_Spin_dB") (int 0))
                            , [.call "call_Error" [int 21, text "A body has no orbit or spin", v "nError"]]) ]
                          [] ])
                  , ( and_
                        (and_ (ne (v "Orbit_Spin_dttxPeriod") (int 0)) (gt (v "Orbit_Spin_dA") (int 0)))
                        (gt (v "Orbit_Spin_dB") (int 0))
                    , [ .if_
                          [ ( gt
                                (add
                                  (mul (v "Properties_fBrightness") (v "Properties_fBrightness"))
                                  (mul (v "Properties_fReflectivity") (v "Properties_fReflectivity")))
                                (int 1)
                            , [ .call
                                  "call_Error"
                                  [ int 21
                                  , text
                                      "An orbit's axis (Properties_fBrightness, Properties_fReflectivity) is invalid"
                                  , v "nError" ] ]) ]
                          [] ])
                  , ( ne (v "Orbit_Spin_dttxPeriod") (int 0)
                    , [ .if_
                          [ ( or_ (ne (v "Orbit_Spin_dA") (int 0)) (ne (v "Orbit_Spin_dB") (int 0))
                            , [ .call
                                  "call_Error"
                                  [ int 21
                                  , text "An orbit needs Orbit_Spin_dA and Orbit_Spin_dB, a spin neither"
                                  , v "nError" ] ]) ]
                          [] ])
                  , ( or_ (ne (v "Orbit_Spin_dA") (int 0)) (ne (v "Orbit_Spin_dB") (int 0))
                    , [ .call
                          "call_Error"
                          [int 21, text "A position has no Orbit_Spin_dA or Orbit_Spin_dB", v "nError"] ]) ]
                  [] ]) ]
          [] ] }

def call_RMCObject_Validate_Position : Routine :=
  { name := "call_RMCObject_Validate_Position", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Transform_Position_dX" .double
      , input "Transform_Position_dY" .double
      , input "Transform_Position_dZ" .double
      , both "nError" .int ],
    returns := none,
    body :=
      [ .if_
          [ ( eq (fn "IsRing_C" [v "twRMCObjectIx"]) (int 1)
            , [.call "call_Error" [int 21, text "A ring's placement is set by set_RMCObject_Ring", v "nError"]])
          , ( eq (fn "IsBody_C" [v "twRMCObjectIx"]) (int 1)
            , [.call "call_Error" [int 21, text "A body's placement is set by set_RMCObject_Precession", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Transform_Position_dX")) (ne (v "Transform_Position_dX") (v "Transform_Position_dX"))
            , [.call "call_Error" [int 21, text "Transform_Position_dX is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Transform_Position_dY")) (ne (v "Transform_Position_dY") (v "Transform_Position_dY"))
            , [.call "call_Error" [int 21, text "Transform_Position_dY is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Transform_Position_dZ")) (ne (v "Transform_Position_dZ") (v "Transform_Position_dZ"))
            , [.call "call_Error" [int 21, text "Transform_Position_dZ is NULL or NaN", v "nError"]]) ]
          [] ] }

def call_RMCObject_Validate_Precession : Routine :=
  { name := "call_RMCObject_Validate_Precession", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Precession_dX" .double
      , input "Precession_dY" .double
      , input "Precession_dZ" .double
      , both "nError" .int ],
    returns := none,
    body :=
      [ .if_
          [ ( eq (fn "IsRing_C" [v "twRMCObjectIx"]) (int 1)
            , [.call "call_Error" [int 21, text "A ring's placement is set by set_RMCObject_Ring", v "nError"]])
          , ( eq (fn "IsBody_C" [v "twRMCObjectIx"]) (int 0)
            , [.call "call_Error" [int 21, text "The object isn't a body", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Precession_dX")) (ne (v "Precession_dX") (v "Precession_dX"))
            , [.call "call_Error" [int 21, text "Precession_dX is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Precession_dY")) (ne (v "Precession_dY") (v "Precession_dY"))
            , [.call "call_Error" [int 21, text "Precession_dY is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Precession_dZ")) (ne (v "Precession_dZ") (v "Precession_dZ"))
            , [.call "call_Error" [int 21, text "Precession_dZ is NULL or NaN", v "nError"]]) ]
          [] ] }

def call_RMCObject_Validate_Properties : Routine :=
  { name := "call_RMCObject_Validate_Properties", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Properties_fMass" .float
      , input "Properties_fGravity" .float
      , input "Properties_fColor" .float
      , input "Properties_fBrightness" .float
      , input "Properties_fReflectivity" .float
      , both "nError" .int ],
    returns := none,
    body :=
      [ .if_
          [ ( or_ (is_null (v "Properties_fMass")) (ne (v "Properties_fMass") (v "Properties_fMass"))
            , [.call "call_Error" [int 21, text "Properties_fMass is NULL or NaN", v "nError"]])
          , ( lt (v "Properties_fMass") (int 0)
            , [.call "call_Error" [int 21, text "Properties_fMass is invalid", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Properties_fGravity")) (ne (v "Properties_fGravity") (v "Properties_fGravity"))
            , [.call "call_Error" [int 21, text "Properties_fGravity is NULL or NaN", v "nError"]])
          , ( lt (v "Properties_fGravity") (int 0)
            , [.call "call_Error" [int 21, text "Properties_fGravity is invalid", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Properties_fColor")) (ne (v "Properties_fColor") (v "Properties_fColor"))
            , [.call "call_Error" [int 21, text "Properties_fColor is NULL or NaN", v "nError"]])
          , ( lt (v "Properties_fColor") (int 0)
            , [.call "call_Error" [int 21, text "Properties_fColor is invalid", v "nError"]]) ]
          []
      , .if_
          [ ( or_
                (is_null (v "Properties_fBrightness"))
                (ne (v "Properties_fBrightness") (v "Properties_fBrightness"))
            , [.call "call_Error" [int 21, text "Properties_fBrightness is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_
                (is_null (v "Properties_fReflectivity"))
                (ne (v "Properties_fReflectivity") (v "Properties_fReflectivity"))
            , [.call "call_Error" [int 21, text "Properties_fReflectivity is NULL or NaN", v "nError"]]) ]
          [] ] }

def call_RMCObject_Validate_Resource : Routine :=
  { name := "call_RMCObject_Validate_Resource", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Resource_qwResource" .bigint
      , input "Resource_sName" (.varchar 48)
      , input "Resource_sReference" (.varchar 128)
      , both "nError" .int ],
    returns := none,
    body :=
      [ .if_
          [ ( is_null (v "Resource_qwResource")
            , [.call "call_Error" [int 21, text "Resource_qwResource is NULL", v "nError"]]) ]
          []
      , .if_
          [(is_null (v "Resource_sName"), [.call "call_Error" [int 21, text "Resource_sName is NULL", v "nError"]])]
          []
      , .if_
          [ ( is_null (v "Resource_sReference")
            , [.call "call_Error" [int 21, text "Resource_sReference is NULL", v "nError"]]) ]
          [] ] }

def call_RMCObject_Validate_Ring : Routine :=
  { name := "call_RMCObject_Validate_Ring", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Ring_dInner" .double
      , input "Ring_dOuter" .double
      , both "nError" .int ],
    returns := none,
    body :=
      [ .if_
          [ ( eq (fn "IsRing_C" [v "twRMCObjectIx"]) (int 0)
            , [.call "call_Error" [int 21, text "The object isn't a ring", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Ring_dInner")) (ne (v "Ring_dInner") (v "Ring_dInner"))
            , [.call "call_Error" [int 21, text "Ring_dInner is NULL or NaN", v "nError"]])
          , (le (v "Ring_dInner") (int 0), [.call "call_Error" [int 21, text "Ring_dInner is invalid", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Ring_dOuter")) (ne (v "Ring_dOuter") (v "Ring_dOuter"))
            , [.call "call_Error" [int 21, text "Ring_dOuter is NULL or NaN", v "nError"]])
          , ( le (v "Ring_dOuter") (v "Ring_dInner")
            , [.call "call_Error" [int 21, text "Ring_dOuter is invalid", v "nError"]]) ]
          [] ] }

def call_RMCObject_Validate_Rotation : Routine :=
  { name := "call_RMCObject_Validate_Rotation", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Transform_Rotation_dX" .double
      , input "Transform_Rotation_dY" .double
      , input "Transform_Rotation_dZ" .double
      , input "Transform_Rotation_dW" .double
      , both "nError" .int ],
    returns := none,
    body :=
      [ .if_
          [ ( or_ (is_null (v "Transform_Rotation_dX")) (ne (v "Transform_Rotation_dX") (v "Transform_Rotation_dX"))
            , [.call "call_Error" [int 21, text "Transform_Rotation_dX is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Transform_Rotation_dY")) (ne (v "Transform_Rotation_dY") (v "Transform_Rotation_dY"))
            , [.call "call_Error" [int 21, text "Transform_Rotation_dY is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Transform_Rotation_dZ")) (ne (v "Transform_Rotation_dZ") (v "Transform_Rotation_dZ"))
            , [.call "call_Error" [int 21, text "Transform_Rotation_dZ is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Transform_Rotation_dW")) (ne (v "Transform_Rotation_dW") (v "Transform_Rotation_dW"))
            , [.call "call_Error" [int 21, text "Transform_Rotation_dW is NULL or NaN", v "nError"]]) ]
          [] ] }

def call_RMCObject_Validate_Scale : Routine :=
  { name := "call_RMCObject_Validate_Scale", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Transform_Scale_dX" .double
      , input "Transform_Scale_dY" .double
      , input "Transform_Scale_dZ" .double
      , both "nError" .int ],
    returns := none,
    body :=
      [ .if_
          [ ( or_ (is_null (v "Transform_Scale_dX")) (ne (v "Transform_Scale_dX") (v "Transform_Scale_dX"))
            , [.call "call_Error" [int 21, text "Transform_Scale_dX is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Transform_Scale_dY")) (ne (v "Transform_Scale_dY") (v "Transform_Scale_dY"))
            , [.call "call_Error" [int 21, text "Transform_Scale_dY is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Transform_Scale_dZ")) (ne (v "Transform_Scale_dZ") (v "Transform_Scale_dZ"))
            , [.call "call_Error" [int 21, text "Transform_Scale_dZ is NULL or NaN", v "nError"]]) ]
          [] ] }

def call_RMCObject_Validate_Spin : Routine :=
  { name := "call_RMCObject_Validate_Spin", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Spin_dttxPeriod" .bigint
      , input "Spin_dttxOrigin" .bigint
      , input "Transform_Position_dX" .double
      , input "Transform_Position_dY" .double
      , input "Transform_Position_dZ" .double
      , both "nError" .int ],
    returns := none,
    body :=
      [ .if_
          [ ( eq (fn "IsRing_C" [v "twRMCObjectIx"]) (int 1)
            , [.call "call_Error" [int 21, text "A ring's placement is set by set_RMCObject_Ring", v "nError"]])
          , ( eq (fn "IsBody_C" [v "twRMCObjectIx"]) (int 1)
            , [.call "call_Error" [int 21, text "A body's placement is set by set_RMCObject_Precession", v "nError"]]) ]
          []
      , .if_
          [ ( is_null (v "Spin_dttxPeriod")
            , [.call "call_Error" [int 21, text "Spin_dttxPeriod is NULL", v "nError"]])
          , ( eq (v "Spin_dttxPeriod") (int 0)
            , [.call "call_Error" [int 21, text "Spin_dttxPeriod is invalid", v "nError"]]) ]
          []
      , .if_
          [ ( is_null (v "Spin_dttxOrigin")
            , [.call "call_Error" [int 21, text "Spin_dttxOrigin is NULL", v "nError"]])
          , ( not_ (between (v "Spin_dttxOrigin") (int 0) (fn "ABS" [v "Spin_dttxPeriod"]))
            , [.call "call_Error" [int 21, text "Spin_dttxOrigin is invalid", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Transform_Position_dX")) (ne (v "Transform_Position_dX") (v "Transform_Position_dX"))
            , [.call "call_Error" [int 21, text "Transform_Position_dX is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Transform_Position_dY")) (ne (v "Transform_Position_dY") (v "Transform_Position_dY"))
            , [.call "call_Error" [int 21, text "Transform_Position_dY is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Transform_Position_dZ")) (ne (v "Transform_Position_dZ") (v "Transform_Position_dZ"))
            , [.call "call_Error" [int 21, text "Transform_Position_dZ is NULL or NaN", v "nError"]]) ]
          [] ] }

def call_RMCObject_Validate_Transform : Routine :=
  { name := "call_RMCObject_Validate_Transform", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Transform_Position_dX" .double
      , input "Transform_Position_dY" .double
      , input "Transform_Position_dZ" .double
      , input "Transform_Rotation_dX" .double
      , input "Transform_Rotation_dY" .double
      , input "Transform_Rotation_dZ" .double
      , input "Transform_Rotation_dW" .double
      , input "Transform_Scale_dX" .double
      , input "Transform_Scale_dY" .double
      , input "Transform_Scale_dZ" .double
      , both "nError" .int ],
    returns := none,
    body :=
      [ .if_
          [ ( or_ (is_null (v "Transform_Position_dX")) (ne (v "Transform_Position_dX") (v "Transform_Position_dX"))
            , [.call "call_Error" [int 21, text "Transform_Position_dX is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Transform_Position_dY")) (ne (v "Transform_Position_dY") (v "Transform_Position_dY"))
            , [.call "call_Error" [int 21, text "Transform_Position_dY is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Transform_Position_dZ")) (ne (v "Transform_Position_dZ") (v "Transform_Position_dZ"))
            , [.call "call_Error" [int 21, text "Transform_Position_dZ is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Transform_Rotation_dX")) (ne (v "Transform_Rotation_dX") (v "Transform_Rotation_dX"))
            , [.call "call_Error" [int 21, text "Transform_Rotation_dX is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Transform_Rotation_dY")) (ne (v "Transform_Rotation_dY") (v "Transform_Rotation_dY"))
            , [.call "call_Error" [int 21, text "Transform_Rotation_dY is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Transform_Rotation_dZ")) (ne (v "Transform_Rotation_dZ") (v "Transform_Rotation_dZ"))
            , [.call "call_Error" [int 21, text "Transform_Rotation_dZ is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Transform_Rotation_dW")) (ne (v "Transform_Rotation_dW") (v "Transform_Rotation_dW"))
            , [.call "call_Error" [int 21, text "Transform_Rotation_dW is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Transform_Scale_dX")) (ne (v "Transform_Scale_dX") (v "Transform_Scale_dX"))
            , [.call "call_Error" [int 21, text "Transform_Scale_dX is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Transform_Scale_dY")) (ne (v "Transform_Scale_dY") (v "Transform_Scale_dY"))
            , [.call "call_Error" [int 21, text "Transform_Scale_dY is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "Transform_Scale_dZ")) (ne (v "Transform_Scale_dZ") (v "Transform_Scale_dZ"))
            , [.call "call_Error" [int 21, text "Transform_Scale_dZ is NULL or NaN", v "nError"]]) ]
          []
      , .if_ [(eq (v "nError") (int 0), [.set "nError" (v "nError")])] [] ] }

def call_RMCObject_Validate_Type : Routine :=
  { name := "call_RMCObject_Validate_Type", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Type_bType" .tinyint_unsigned
      , input "Type_bSubtype" .tinyint_unsigned
      , input "Type_bFiction" .tinyint_unsigned
      , both "nError" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["MVO_RMCOBJECT_TYPE_SURFACE"] .int (some (int 20))
      , .declare ["Parent_bType"] .tinyint_unsigned none
      , .declare ["Parent_bSubtype"] .tinyint_unsigned none
      , .declare ["Self_bType"] .tinyint_unsigned none
      , .declare ["Self_bSubtype"] .tinyint_unsigned none
      , .if_
          [ ( eq (v "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMCOBJECT")
            , [ .select_into
                  (plain
                    (select
                      [(col "o" "Type_bType", none), (col "o" "Type_bSubtype", none)]
                      (source := some (table "RMCObject" (some "o")))
                      (condition :=
                          some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "ObjectHead_Parent_twObjectIx")))))
                  ["Parent_bType", "Parent_bSubtype"] ]) ]
          []
      , .if_
          [ ( gt (v "twRMCObjectIx") (int 0)
            , [ .select_into
                  (plain
                    (select
                      [(col "o" "Type_bType", none), (col "o" "Type_bSubtype", none)]
                      (source := some (table "RMCObject" (some "o")))
                      (condition := some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx")))))
                  ["Self_bType", "Self_bSubtype"] ]) ]
          []
      , .if_ [(is_null (v "Type_bType"), [.call "call_Error" [int 21, text "Type_bType is NULL", v "nError"]])] []
      , .if_
          [ (is_null (v "Type_bSubtype"), [.call "call_Error" [int 21, text "Type_bSubtype is NULL", v "nError"]])
          , ( and_
                (gt (v "twRMCObjectIx") (int 0))
                (ne (eq (v "Type_bSubtype") (int 255)) (eq (v "Self_bSubtype") (int 255)))
            , [.call "call_Error" [int 21, text "Type_bSubtype can't change to or from 255", v "nError"]]) ]
          []
      , .if_
          [ (is_null (v "Type_bFiction"), [.call "call_Error" [int 21, text "Type_bFiction is NULL", v "nError"]])
          , ( not_ (between (v "Type_bFiction") (int 0) (int 1))
            , [.call "call_Error" [int 21, text "Type_bFiction is invalid", v "nError"]]) ]
          []
      , .if_
          [ ( and_
                (eq (v "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMCOBJECT"))
                (eq (v "Parent_bType") (v "MVO_RMCOBJECT_TYPE_SURFACE"))
            , [.call "call_Error" [int 21, text "A surface can't have celestial children", v "nError"]])
          , ( and_
                (eq (v "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMCOBJECT"))
                (lt (v "Type_bType") (v "Parent_bType"))
            , [ .call
                  "call_Error"
                  [int 21, text "Type_bType must be greater than or equal to its parent's Type_bType", v "nError"] ])
          , ( and_
                (and_
                  (eq (v "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMCOBJECT"))
                  (eq (v "Type_bType") (v "Parent_bType")))
                (le (v "Type_bSubtype") (v "Parent_bSubtype"))
            , [ .call
                  "call_Error"
                  [int 21, text "Type_bSubtype must be greater than its parent's Type_bType", v "nError"] ]) ]
          [] ] }

def get_RMCObject_Update : Routine :=
  { name := "get_RMCObject_Update", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMCObjectIx" .bigint
      , output "nResult" .bigint ],
    returns := none,
    body :=
      [ .declare ["MVO_RMCOBJECT_TYPE_SURFACE"] .int (some (int 20))
      , .declare ["bCommit"] .int (some (int 0))
      , .declare ["nError"] .int (some (int 0))
      , .declare ["bType"] .tinyint_unsigned none
      , .create_temporary
          "Error"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "dwError" .int (not_null := true)
          , column "sError" (.varchar 255) (not_null := true) ]
      , .create_temporary "Results" [column "nResultSet" .int, column "ObjectHead_Self_twObjectIx" .bigint]
      , .set "twRPersonaIx" (fn "IFNULL" [v "twRPersonaIx", int 0])
      , .set "twRMCObjectIx" (fn "IFNULL" [v "twRMCObjectIx", int 0])
      , .if_ [(lt (v "twRPersonaIx") (int 0), [.call "call_Error" [int 1, text "Session is invalid", v "nError"]])] []
      , .if_
          [(le (v "twRMCObjectIx") (int 0), [.call "call_Error" [int 2, text "CObject is invalid", v "nError"]])]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .select_into
                  (plain
                    (select
                      [(col "c" "Type_bType", none)]
                      (source := some (table "RMCObject" (some "c")))
                      (condition := some (eq (col "c" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx")))))
                  ["bType"]
              , .insert
                  "Results"
                  []
                  (.query
                    (plain
                      (select
                        [(int 0, none), (col "c" "ObjectHead_Self_twObjectIx", none)]
                        (source := some (table "RMCObject" (some "c")))
                        (condition := some (eq (col "c" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx"))))))
              , .if_
                  [ ( and_ (eq (fn "ROW_COUNT" []) (int 1)) (is_not_null (v "bType"))
                    , [ .if_
                          [ ( ne (v "bType") (v "MVO_RMCOBJECT_TYPE_SURFACE")
                            , [ .insert
                                  "Results"
                                  []
                                  (.query
                                    (plain
                                      (select
                                        [(int 1, none), (col "x" "ObjectHead_Self_twObjectIx", none)]
                                        (source := some (table "RMCObject" (some "c")))
                                        (joins :=
                                            [ ( table "RMCObject" (some "x")
                                              , and_
                                                  (eq
                                                    (col "x" "ObjectHead_Parent_wClass")
                                                    (col "c" "ObjectHead_Self_wClass"))
                                                  (eq
                                                    (col "x" "ObjectHead_Parent_twObjectIx")
                                                    (col "c" "ObjectHead_Self_twObjectIx"))) ])
                                        (condition :=
                                            some (eq (col "c" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx")))
                                        (order := [(col "x" "ObjectHead_Self_twObjectIx", false)])))) ]) ]
                          [ .insert
                              "Results"
                              []
                              (.query
                                (plain
                                  (select
                                    [(int 1, none), (col "t" "ObjectHead_Self_twObjectIx", none)]
                                    (source := some (table "RMCObject" (some "c")))
                                    (joins :=
                                        [ ( table "RMTObject" (some "t")
                                          , and_
                                              (eq
                                                (col "t" "ObjectHead_Parent_wClass")
                                                (col "c" "ObjectHead_Self_wClass"))
                                              (eq
                                                (col "t" "ObjectHead_Parent_twObjectIx")
                                                (col "c" "ObjectHead_Self_twObjectIx"))) ])
                                    (condition :=
                                        some (eq (col "c" "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx")))
                                    (order := [(col "t" "ObjectHead_Self_twObjectIx", false)])))) ]
                      , .call "call_RMCObject_Select" [int 0]
                      , .if_
                          [(ne (v "bType") (v "MVO_RMCOBJECT_TYPE_SURFACE"), [.call "call_RMCObject_Select" [int 1]])]
                          [.call "call_RMTObject_Select" [int 1]]
                      , .set "bCommit" (int 1) ]) ]
                  [.call "call_Error" [int 3, text "CObject does not exist", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 0)
            , [ .select
                  (plain (select [(v "dwError", none), (v "sError", none)] (source := some (table "Error" none)))) ]) ]
          []
      , .drop_temporary "Error"
      , .drop_temporary "Results"
      , .set "nResult" (sub (sub (v "bCommit") (int 1)) (v "nError")) ] }

def search_RMCObject : Routine :=
  { name := "search_RMCObject", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "dX" .double
      , input "dY" .double
      , input "dZ" .double
      , input "sText" (.varchar 48) ],
    returns := none,
    body :=
      [ .declare ["MVO_RMCOBJECT_TYPE_SATELLITE"] .int (some (int 18))
      , .declare ["bError"] .int none
      , .declare ["bCommit"] .int (some (int 0))
      , .declare ["nError"] .int (some (int 0))
      , .declare ["bType"] .tinyint_unsigned none
      , .declare ["dRange"] .double none
      , .declare ["nCount"] .int (some (int 0))
      , .create_temporary
          "Error"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "dwError" .int (not_null := true)
          , column "sError" (.varchar 255) (not_null := true) ]
      , .select_into
          (plain
            (select
              [(v "Type_bType", none)]
              (source := some (table "RMCObject" none))
              (condition := some (eq (v "ObjectHead_Self_twObjectIx") (v "twRMCObjectIx")))))
          ["bType"]
      , .if_ [(is_null (v "bType"), [.set "bError" (int 1)])] []
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .set "sText" (trim .both none (fn "IFNULL" [v "sText", text ""]))
              , .if_
                  [ ( ne (v "sText") (text "")
                    , [ .create_temporary
                          "Result"
                          [ column "nOrder" .int (auto_increment := true) (primary_key := true)
                          , column "ObjectHead_Self_twObjectIx" .bigint
                          , column "dFactor" .double
                          , column "dDistance" .double ]
                      , .insert
                          "Result"
                          ["ObjectHead_Self_twObjectIx", "dFactor", "dDistance"]
                          (.query
                            (plain
                              (select
                                [ (col "o" "ObjectHead_Self_twObjectIx", none)
                                , (fn "POW" [dec "4.0", sub (col "o" "Type_bType") (int 7)], some "dFactor")
                                , (neg (int 1), some "dDistance") ]
                                (source := some (table "RMCObject" (some "o")))
                                (condition :=
                                    some
                                      (and_
                                        (like (col "o" "Name_wsRMCObjectId") (fn "CONCAT" [v "sText", text "%"]))
                                        (between
                                          (col "o" "Type_bType")
                                          (add (v "bType") (int 1))
                                          (v "MVO_RMCOBJECT_TYPE_SATELLITE"))))
                                (order :=
                                    [ ( mul (fn "POW" [dec "4.0", sub (col "o" "Type_bType") (int 7)]) (neg (int 1))
                                      , true)
                                    , (col "o" "Name_wsRMCObjectId", false) ])
                                (limit := some 10))))
                      , .select
                          (plain
                            (select
                              [ (col "o" "ObjectHead_Parent_wClass", some "ObjectHead_wClass_Parent")
                              , (col "o" "ObjectHead_Parent_twObjectIx", some "ObjectHead_twParentIx")
                              , (col "o" "ObjectHead_Self_wClass", some "ObjectHead_wClass_Object")
                              , (col "o" "ObjectHead_Self_twObjectIx", some "ObjectHead_twObjectIx")
                              , (col "o" "ObjectHead_wFlags", none)
                              , (col "o" "ObjectHead_twEventIz", none)
                              , (col "o" "Name_wsRMCObjectId", none)
                              , (col "o" "Type_bType", none)
                              , (col "o" "Type_bSubtype", none)
                              , (col "o" "Type_bFiction", none)
                              , (col "r" "dFactor", none)
                              , (col "r" "dDistance", none) ]
                              (source := some (table "RMCObject" (some "o")))
                              (joins :=
                                  [ ( table "Result" (some "r")
                                    , eq
                                        (col "r" "ObjectHead_Self_twObjectIx")
                                        (col "o" "ObjectHead_Self_twObjectIx")) ])
                              (order := [(col "r" "nOrder", false)])))
                      , .select
                          (recursive
                            "Tree"
                            (select
                              [ (col "oa" "ObjectHead_Parent_wClass", none)
                              , (col "oa" "ObjectHead_Parent_twObjectIx", none)
                              , (col "oa" "ObjectHead_Self_wClass", none)
                              , (col "oa" "ObjectHead_Self_twObjectIx", none)
                              , (col "r" "nOrder", none)
                              , (int 0, some "nAncestor") ]
                              (source := some (table "RMCObject" (some "oa")))
                              (joins :=
                                  [ ( table "Result" (some "r")
                                    , eq
                                        (col "r" "ObjectHead_Self_twObjectIx")
                                        (col "oa" "ObjectHead_Self_twObjectIx")) ]))
                            (select
                              [ (col "ob" "ObjectHead_Parent_wClass", none)
                              , (col "ob" "ObjectHead_Parent_twObjectIx", none)
                              , (col "ob" "ObjectHead_Self_wClass", none)
                              , (col "ob" "ObjectHead_Self_twObjectIx", none)
                              , (col "x" "nOrder", none)
                              , (add (col "x" "nAncestor") (int 1), some "nAncestor") ]
                              (source := some (table "RMCObject" (some "ob")))
                              (joins :=
                                  [ ( table "Tree" (some "x")
                                    , and_
                                        (eq
                                          (col "x" "ObjectHead_Parent_twObjectIx")
                                          (col "ob" "ObjectHead_Self_twObjectIx"))
                                        (eq (col "x" "ObjectHead_Parent_wClass") (col "ob" "ObjectHead_Self_wClass"))) ]))
                            (select
                              [ (col "o" "ObjectHead_Parent_wClass", some "ObjectHead_wClass_Parent")
                              , (col "o" "ObjectHead_Parent_twObjectIx", some "ObjectHead_twParentIx")
                              , (col "o" "ObjectHead_Self_wClass", some "ObjectHead_wClass_Object")
                              , (col "o" "ObjectHead_Self_twObjectIx", some "ObjectHead_twObjectIx")
                              , (col "o" "ObjectHead_wFlags", none)
                              , (col "o" "ObjectHead_twEventIz", none)
                              , (col "o" "Name_wsRMCObjectId", none)
                              , (col "o" "Type_bType", none)
                              , (col "o" "Type_bSubtype", none)
                              , (col "o" "Type_bFiction", none)
                              , (col "x" "nAncestor", none) ]
                              (source := some (table "RMCObject" (some "o")))
                              (joins :=
                                  [ ( table "Tree" (some "x")
                                    , eq
                                        (col "x" "ObjectHead_Self_twObjectIx")
                                        (col "o" "ObjectHead_Self_twObjectIx")) ])
                              (condition := some (gt (col "x" "nAncestor") (int 0)))
                              (order := [(col "x" "nOrder", false), (col "x" "nAncestor", false)])))
                      , .drop_temporary "Result" ]) ]
                  [ .select (plain (select [(null, some "Unused")] (limit := some 0)))
                  , .select (plain (select [(null, some "Unused")] (limit := some 0))) ]
              , .set "bCommit" (int 1) ]) ]
          [.call "call_Error" [int 1, text "twRMCObjectIx is invalid", v "nError"]]
      , .if_
          [ ( eq (v "bCommit") (int 0)
            , [ .select
                  (plain (select [(v "dwError", none), (v "sError", none)] (source := some (table "Error" none)))) ]) ]
          []
      , .drop_temporary "Error"
      , .set "nError" (sub (sub (v "bCommit") (v "bError")) (int 1)) ] }

def set_RMCObject_Bound : Routine :=
  { name := "set_RMCObject_Bound", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Bound_dX" .double
      , input "Bound_dY" .double
      , input "Bound_dZ" .double
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMCOBJECT_OP_BOUND"] .int (some (int 7))
      , .declare ["nError"] .int (some (int 0))
      , .declare ["bCommit"] .int (some (int 0))
      , .declare ["bError"] .int none
      , .declare ["ObjectHead_Parent_wClass"] .smallint none
      , .declare ["ObjectHead_Parent_twObjectIx"] .bigint none
      , .create_temporary
          "Error"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "dwError" .int (not_null := true)
          , column "sError" (.varchar 255) (not_null := true) ]
      , .create_temporary
          "Event"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "sType" (.varchar 50) (not_null := true)
          , column "Self_wClass" .smallint (not_null := true)
          , column "Self_twObjectIx" .bigint (not_null := true)
          , column "Child_wClass" .smallint (not_null := true)
          , column "Child_twObjectIx" .bigint (not_null := true)
          , column "wFlags" .smallint (not_null := true)
          , column "twEventIz" .bigint (not_null := true)
          , column "sJSON_Object" .text (not_null := true)
          , column "sJSON_Child" .text (not_null := true)
          , column "sJSON_Change" .text (not_null := true) ]
      , .set "twRPersonaIx" (fn "IFNULL" [v "twRPersonaIx", int 0])
      , .set "twRMCObjectIx" (fn "IFNULL" [v "twRMCObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMCObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMCObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Validate_Bound"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMCObjectIx"
                  , v "Bound_dX"
                  , v "Bound_dY"
                  , v "Bound_dZ"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Event_Bound"
                  [v "twRMCObjectIx", v "Bound_dX", v "Bound_dY", v "Bound_dZ", v "bError"]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMCObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMCObject_Log"
                  [v "RMCOBJECT_OP_BOUND", v "sIPAddress", v "twRPersonaIx", v "twRMCObjectIx", v "bError"]
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .call "call_Event_Push" [v "bError"]
                      , .if_
                          [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                          [.call "call_Error" [neg (int 9), text "Failed to push events", v "nError"]] ]) ]
                  [.call "call_Error" [neg (int 8), text "Failed to log action", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 0)
            , [ .select
                  (plain (select [(v "dwError", none), (v "sError", none)] (source := some (table "Error" none))))
              , .rollback ]) ]
          [.commit]
      , .drop_temporary "Error"
      , .drop_temporary "Event"
      , .set "nResult" (sub (sub (v "bCommit") (int 1)) (v "nError")) ] }

def set_RMCObject_Name : Routine :=
  { name := "set_RMCObject_Name", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Name_wsRMCObjectId" (.varchar 48)
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMCOBJECT_OP_NAME"] .int (some (int 1))
      , .declare ["nError"] .int (some (int 0))
      , .declare ["bCommit"] .int (some (int 0))
      , .declare ["bError"] .int none
      , .declare ["ObjectHead_Parent_wClass"] .smallint none
      , .declare ["ObjectHead_Parent_twObjectIx"] .bigint none
      , .create_temporary
          "Error"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "dwError" .int (not_null := true)
          , column "sError" (.varchar 255) (not_null := true) ]
      , .create_temporary
          "Event"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "sType" (.varchar 50) (not_null := true)
          , column "Self_wClass" .smallint (not_null := true)
          , column "Self_twObjectIx" .bigint (not_null := true)
          , column "Child_wClass" .smallint (not_null := true)
          , column "Child_twObjectIx" .bigint (not_null := true)
          , column "wFlags" .smallint (not_null := true)
          , column "twEventIz" .bigint (not_null := true)
          , column "sJSON_Object" .text (not_null := true)
          , column "sJSON_Child" .text (not_null := true)
          , column "sJSON_Change" .text (not_null := true) ]
      , .set "twRPersonaIx" (fn "IFNULL" [v "twRPersonaIx", int 0])
      , .set "twRMCObjectIx" (fn "IFNULL" [v "twRMCObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMCObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMCObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Validate_Name"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMCObjectIx"
                  , v "Name_wsRMCObjectId"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call "call_RMCObject_Event_Name" [v "twRMCObjectIx", v "Name_wsRMCObjectId", v "bError"]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMCObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMCObject_Log"
                  [v "RMCOBJECT_OP_NAME", v "sIPAddress", v "twRPersonaIx", v "twRMCObjectIx", v "bError"]
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .call "call_Event_Push" [v "bError"]
                      , .if_
                          [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                          [.call "call_Error" [neg (int 9), text "Failed to push events", v "nError"]] ]) ]
                  [.call "call_Error" [neg (int 8), text "Failed to log action", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 0)
            , [ .select
                  (plain (select [(v "dwError", none), (v "sError", none)] (source := some (table "Error" none))))
              , .rollback ]) ]
          [.commit]
      , .drop_temporary "Error"
      , .drop_temporary "Event"
      , .set "nResult" (sub (sub (v "bCommit") (int 1)) (v "nError")) ] }

def set_RMCObject_Orbit : Routine :=
  { name := "set_RMCObject_Orbit", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Orbit_dttxPeriod" .bigint
      , input "Orbit_dttxOrigin" .bigint
      , input "Orbit_dA" .double
      , input "Orbit_dB" .double
      , input "Orbit_Precession_dX" .double
      , input "Orbit_Precession_dY" .double
      , input "Orbit_Precession_dZ" .double
      , input "Orbit_Axis_dX" .double
      , input "Orbit_Axis_dY" .double
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMCOBJECT_OP_ORBIT"] .int (some (int 18))
      , .declare ["nError"] .int (some (int 0))
      , .declare ["bCommit"] .int (some (int 0))
      , .declare ["bError"] .int none
      , .declare ["ObjectHead_Parent_wClass"] .smallint none
      , .declare ["ObjectHead_Parent_twObjectIx"] .bigint none
      , .create_temporary
          "Error"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "dwError" .int (not_null := true)
          , column "sError" (.varchar 255) (not_null := true) ]
      , .create_temporary
          "Event"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "sType" (.varchar 50) (not_null := true)
          , column "Self_wClass" .smallint (not_null := true)
          , column "Self_twObjectIx" .bigint (not_null := true)
          , column "Child_wClass" .smallint (not_null := true)
          , column "Child_twObjectIx" .bigint (not_null := true)
          , column "wFlags" .smallint (not_null := true)
          , column "twEventIz" .bigint (not_null := true)
          , column "sJSON_Object" .text (not_null := true)
          , column "sJSON_Child" .text (not_null := true)
          , column "sJSON_Change" .text (not_null := true) ]
      , .set "twRPersonaIx" (fn "IFNULL" [v "twRPersonaIx", int 0])
      , .set "twRMCObjectIx" (fn "IFNULL" [v "twRMCObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMCObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMCObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Validate_Orbit"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMCObjectIx"
                  , v "Orbit_dttxPeriod"
                  , v "Orbit_dttxOrigin"
                  , v "Orbit_dA"
                  , v "Orbit_dB"
                  , v "Orbit_Precession_dX"
                  , v "Orbit_Precession_dY"
                  , v "Orbit_Precession_dZ"
                  , v "Orbit_Axis_dX"
                  , v "Orbit_Axis_dY"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Event_Orbit"
                  [ v "twRMCObjectIx"
                  , v "Orbit_dttxPeriod"
                  , v "Orbit_dttxOrigin"
                  , v "Orbit_dA"
                  , v "Orbit_dB"
                  , v "Orbit_Precession_dX"
                  , v "Orbit_Precession_dY"
                  , v "Orbit_Precession_dZ"
                  , v "Orbit_Axis_dX"
                  , v "Orbit_Axis_dY"
                  , v "bError" ]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMCObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMCObject_Log"
                  [v "RMCOBJECT_OP_ORBIT", v "sIPAddress", v "twRPersonaIx", v "twRMCObjectIx", v "bError"]
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .call "call_Event_Push" [v "bError"]
                      , .if_
                          [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                          [.call "call_Error" [neg (int 9), text "Failed to push events", v "nError"]] ]) ]
                  [.call "call_Error" [neg (int 8), text "Failed to log action", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 0)
            , [ .select
                  (plain (select [(v "dwError", none), (v "sError", none)] (source := some (table "Error" none))))
              , .rollback ]) ]
          [.commit]
      , .drop_temporary "Error"
      , .drop_temporary "Event"
      , .set "nResult" (sub (sub (v "bCommit") (int 1)) (v "nError")) ] }

def set_RMCObject_Owner : Routine :=
  { name := "set_RMCObject_Owner", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Owner_twRPersonaIx" .bigint
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMCOBJECT_OP_OWNER"] .int (some (int 3))
      , .declare ["nError"] .int (some (int 0))
      , .declare ["bCommit"] .int (some (int 0))
      , .declare ["bError"] .int none
      , .declare ["ObjectHead_Parent_wClass"] .smallint none
      , .declare ["ObjectHead_Parent_twObjectIx"] .bigint none
      , .create_temporary
          "Error"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "dwError" .int (not_null := true)
          , column "sError" (.varchar 255) (not_null := true) ]
      , .create_temporary
          "Event"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "sType" (.varchar 50) (not_null := true)
          , column "Self_wClass" .smallint (not_null := true)
          , column "Self_twObjectIx" .bigint (not_null := true)
          , column "Child_wClass" .smallint (not_null := true)
          , column "Child_twObjectIx" .bigint (not_null := true)
          , column "wFlags" .smallint (not_null := true)
          , column "twEventIz" .bigint (not_null := true)
          , column "sJSON_Object" .text (not_null := true)
          , column "sJSON_Child" .text (not_null := true)
          , column "sJSON_Change" .text (not_null := true) ]
      , .set "twRPersonaIx" (fn "IFNULL" [v "twRPersonaIx", int 0])
      , .set "twRMCObjectIx" (fn "IFNULL" [v "twRMCObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMCObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMCObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Validate_Owner"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMCObjectIx"
                  , v "Owner_twRPersonaIx"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call "call_RMCObject_Event_Owner" [v "twRMCObjectIx", v "Owner_twRPersonaIx", v "bError"]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMCObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMCObject_Log"
                  [v "RMCOBJECT_OP_OWNER", v "sIPAddress", v "twRPersonaIx", v "twRMCObjectIx", v "bError"]
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .call "call_Event_Push" [v "bError"]
                      , .if_
                          [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                          [.call "call_Error" [neg (int 9), text "Failed to push events", v "nError"]] ]) ]
                  [.call "call_Error" [neg (int 8), text "Failed to log action", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 0)
            , [ .select
                  (plain (select [(v "dwError", none), (v "sError", none)] (source := some (table "Error" none))))
              , .rollback ]) ]
          [.commit]
      , .drop_temporary "Error"
      , .drop_temporary "Event"
      , .set "nResult" (sub (sub (v "bCommit") (int 1)) (v "nError")) ] }

def set_RMCObject_Position : Routine :=
  { name := "set_RMCObject_Position", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Transform_Position_dX" .double
      , input "Transform_Position_dY" .double
      , input "Transform_Position_dZ" .double
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMCOBJECT_OP_POSITION"] .int (some (int 17))
      , .declare ["nError"] .int (some (int 0))
      , .declare ["bCommit"] .int (some (int 0))
      , .declare ["bError"] .int none
      , .declare ["ObjectHead_Parent_wClass"] .smallint none
      , .declare ["ObjectHead_Parent_twObjectIx"] .bigint none
      , .create_temporary
          "Error"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "dwError" .int (not_null := true)
          , column "sError" (.varchar 255) (not_null := true) ]
      , .create_temporary
          "Event"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "sType" (.varchar 50) (not_null := true)
          , column "Self_wClass" .smallint (not_null := true)
          , column "Self_twObjectIx" .bigint (not_null := true)
          , column "Child_wClass" .smallint (not_null := true)
          , column "Child_twObjectIx" .bigint (not_null := true)
          , column "wFlags" .smallint (not_null := true)
          , column "twEventIz" .bigint (not_null := true)
          , column "sJSON_Object" .text (not_null := true)
          , column "sJSON_Child" .text (not_null := true)
          , column "sJSON_Change" .text (not_null := true) ]
      , .set "twRPersonaIx" (fn "IFNULL" [v "twRPersonaIx", int 0])
      , .set "twRMCObjectIx" (fn "IFNULL" [v "twRMCObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMCObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMCObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Validate_Position"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMCObjectIx"
                  , v "Transform_Position_dX"
                  , v "Transform_Position_dY"
                  , v "Transform_Position_dZ"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Event_Position"
                  [ v "twRMCObjectIx"
                  , v "Transform_Position_dX"
                  , v "Transform_Position_dY"
                  , v "Transform_Position_dZ"
                  , v "bError" ]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMCObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMCObject_Log"
                  [v "RMCOBJECT_OP_POSITION", v "sIPAddress", v "twRPersonaIx", v "twRMCObjectIx", v "bError"]
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .call "call_Event_Push" [v "bError"]
                      , .if_
                          [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                          [.call "call_Error" [neg (int 9), text "Failed to push events", v "nError"]] ]) ]
                  [.call "call_Error" [neg (int 8), text "Failed to log action", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 0)
            , [ .select
                  (plain (select [(v "dwError", none), (v "sError", none)] (source := some (table "Error" none))))
              , .rollback ]) ]
          [.commit]
      , .drop_temporary "Error"
      , .drop_temporary "Event"
      , .set "nResult" (sub (sub (v "bCommit") (int 1)) (v "nError")) ] }

def set_RMCObject_Precession : Routine :=
  { name := "set_RMCObject_Precession", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Precession_dX" .double
      , input "Precession_dY" .double
      , input "Precession_dZ" .double
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMCOBJECT_OP_PRECESSION"] .int (some (int 23))
      , .declare ["nError"] .int (some (int 0))
      , .declare ["bCommit"] .int (some (int 0))
      , .declare ["bError"] .int none
      , .declare ["ObjectHead_Parent_wClass"] .smallint none
      , .declare ["ObjectHead_Parent_twObjectIx"] .bigint none
      , .create_temporary
          "Error"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "dwError" .int (not_null := true)
          , column "sError" (.varchar 255) (not_null := true) ]
      , .create_temporary
          "Event"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "sType" (.varchar 50) (not_null := true)
          , column "Self_wClass" .smallint (not_null := true)
          , column "Self_twObjectIx" .bigint (not_null := true)
          , column "Child_wClass" .smallint (not_null := true)
          , column "Child_twObjectIx" .bigint (not_null := true)
          , column "wFlags" .smallint (not_null := true)
          , column "twEventIz" .bigint (not_null := true)
          , column "sJSON_Object" .text (not_null := true)
          , column "sJSON_Child" .text (not_null := true)
          , column "sJSON_Change" .text (not_null := true) ]
      , .set "twRPersonaIx" (fn "IFNULL" [v "twRPersonaIx", int 0])
      , .set "twRMCObjectIx" (fn "IFNULL" [v "twRMCObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMCObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMCObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Validate_Precession"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMCObjectIx"
                  , v "Precession_dX"
                  , v "Precession_dY"
                  , v "Precession_dZ"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Event_Precession"
                  [v "twRMCObjectIx", v "Precession_dX", v "Precession_dY", v "Precession_dZ", v "bError"]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMCObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMCObject_Log"
                  [v "RMCOBJECT_OP_PRECESSION", v "sIPAddress", v "twRPersonaIx", v "twRMCObjectIx", v "bError"]
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .call "call_Event_Push" [v "bError"]
                      , .if_
                          [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                          [.call "call_Error" [neg (int 9), text "Failed to push events", v "nError"]] ]) ]
                  [.call "call_Error" [neg (int 8), text "Failed to log action", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 0)
            , [ .select
                  (plain (select [(v "dwError", none), (v "sError", none)] (source := some (table "Error" none))))
              , .rollback ]) ]
          [.commit]
      , .drop_temporary "Error"
      , .drop_temporary "Event"
      , .set "nResult" (sub (sub (v "bCommit") (int 1)) (v "nError")) ] }

def set_RMCObject_Properties : Routine :=
  { name := "set_RMCObject_Properties", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Properties_fMass" .float
      , input "Properties_fGravity" .float
      , input "Properties_fColor" .float
      , input "Properties_fBrightness" .float
      , input "Properties_fReflectivity" .float
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMCOBJECT_OP_PROPERTIES"] .int (some (int 8))
      , .declare ["nError"] .int (some (int 0))
      , .declare ["bCommit"] .int (some (int 0))
      , .declare ["bError"] .int none
      , .declare ["ObjectHead_Parent_wClass"] .smallint none
      , .declare ["ObjectHead_Parent_twObjectIx"] .bigint none
      , .create_temporary
          "Error"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "dwError" .int (not_null := true)
          , column "sError" (.varchar 255) (not_null := true) ]
      , .create_temporary
          "Event"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "sType" (.varchar 50) (not_null := true)
          , column "Self_wClass" .smallint (not_null := true)
          , column "Self_twObjectIx" .bigint (not_null := true)
          , column "Child_wClass" .smallint (not_null := true)
          , column "Child_twObjectIx" .bigint (not_null := true)
          , column "wFlags" .smallint (not_null := true)
          , column "twEventIz" .bigint (not_null := true)
          , column "sJSON_Object" .text (not_null := true)
          , column "sJSON_Child" .text (not_null := true)
          , column "sJSON_Change" .text (not_null := true) ]
      , .set "twRPersonaIx" (fn "IFNULL" [v "twRPersonaIx", int 0])
      , .set "twRMCObjectIx" (fn "IFNULL" [v "twRMCObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMCObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMCObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Validate_Properties"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMCObjectIx"
                  , v "Properties_fMass"
                  , v "Properties_fGravity"
                  , v "Properties_fColor"
                  , v "Properties_fBrightness"
                  , v "Properties_fReflectivity"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Event_Properties"
                  [ v "twRMCObjectIx"
                  , v "Properties_fMass"
                  , v "Properties_fGravity"
                  , v "Properties_fColor"
                  , v "Properties_fBrightness"
                  , v "Properties_fReflectivity"
                  , v "bError" ]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMCObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMCObject_Log"
                  [v "RMCOBJECT_OP_PROPERTIES", v "sIPAddress", v "twRPersonaIx", v "twRMCObjectIx", v "bError"]
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .call "call_Event_Push" [v "bError"]
                      , .if_
                          [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                          [.call "call_Error" [neg (int 9), text "Failed to push events", v "nError"]] ]) ]
                  [.call "call_Error" [neg (int 8), text "Failed to log action", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 0)
            , [ .select
                  (plain (select [(v "dwError", none), (v "sError", none)] (source := some (table "Error" none))))
              , .rollback ]) ]
          [.commit]
      , .drop_temporary "Error"
      , .drop_temporary "Event"
      , .set "nResult" (sub (sub (v "bCommit") (int 1)) (v "nError")) ] }

def set_RMCObject_RMCObject_Close : Routine :=
  { name := "set_RMCObject_RMCObject_Close", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "twRMCObjectIx_Close" .bigint
      , input "bDeleteAll" .tinyint_unsigned
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["RMCOBJECT_OP_RMCOBJECT_CLOSE"] .int (some (int 12))
      , .declare ["nError"] .int (some (int 0))
      , .declare ["bCommit"] .int (some (int 0))
      , .declare ["bError"] .int none
      , .declare ["ObjectHead_Parent_wClass"] .smallint none
      , .declare ["ObjectHead_Parent_twObjectIx"] .bigint none
      , .declare ["nCount"] .int none
      , .create_temporary
          "Error"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "dwError" .int (not_null := true)
          , column "sError" (.varchar 255) (not_null := true) ]
      , .create_temporary
          "Event"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "sType" (.varchar 50) (not_null := true)
          , column "Self_wClass" .smallint (not_null := true)
          , column "Self_twObjectIx" .bigint (not_null := true)
          , column "Child_wClass" .smallint (not_null := true)
          , column "Child_twObjectIx" .bigint (not_null := true)
          , column "wFlags" .smallint (not_null := true)
          , column "twEventIz" .bigint (not_null := true)
          , column "sJSON_Object" .text (not_null := true)
          , column "sJSON_Child" .text (not_null := true)
          , column "sJSON_Change" .text (not_null := true) ]
      , .set "twRPersonaIx" (fn "IFNULL" [v "twRPersonaIx", int 0])
      , .set "twRMCObjectIx" (fn "IFNULL" [v "twRMCObjectIx", int 0])
      , .set "twRMCObjectIx_Close" (fn "IFNULL" [v "twRMCObjectIx_Close", int 0])
      , .set "bDeleteAll" (fn "IFNULL" [v "bDeleteAll", int 0])
      , .start_transaction
      , .call
          "call_RMCObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMCObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .select_into
                  (plain
                    (select
                      [(count_all, none)]
                      (source := some (table "RMCObject" (some "o")))
                      (condition :=
                          some
                            (and_
                              (eq (col "o" "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMCOBJECT"))
                              (eq (col "o" "ObjectHead_Parent_twObjectIx") (v "twRMCObjectIx_Close"))))))
                  ["nCount"]
              , .select_into
                  (plain
                    (select
                      [(add count_all (v "nCount"), none)]
                      (source := some (table "RMTObject" (some "o")))
                      (condition :=
                          some
                            (and_
                              (eq (col "o" "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMCOBJECT"))
                              (eq (col "o" "ObjectHead_Parent_twObjectIx") (v "twRMCObjectIx_Close"))))))
                  ["nCount"]
              , .if_
                  [ ( le (v "twRMCObjectIx_Close") (int 0)
                    , [.call "call_Error" [int 5, text "twRMCObjectIx_Close is invalid", v "nError"]])
                  , ( and_ (eq (v "bDeleteAll") (int 0)) (gt (v "nCount") (int 0))
                    , [.call "call_Error" [int 6, text "twRMCObjectIx_Close is not empty", v "nError"]]) ]
                  [] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call "call_RMCObject_Event_RMCObject_Close" [v "twRMCObjectIx", v "twRMCObjectIx_Close", v "bError"]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to delete RMCObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMCObject_Log"
                  [v "RMCOBJECT_OP_RMCOBJECT_CLOSE", v "sIPAddress", v "twRPersonaIx", v "twRMCObjectIx", v "bError"]
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .call "call_Event_Push" [v "bError"]
                      , .if_
                          [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                          [.call "call_Error" [neg (int 9), text "Failed to push events", v "nError"]] ]) ]
                  [.call "call_Error" [neg (int 8), text "Failed to log action", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 0)
            , [ .select
                  (plain (select [(v "dwError", none), (v "sError", none)] (source := some (table "Error" none))))
              , .rollback ]) ]
          [.commit]
      , .drop_temporary "Error"
      , .drop_temporary "Event"
      , .set "nResult" (sub (sub (v "bCommit") (int 1)) (v "nError")) ] }

def set_RMCObject_RMCObject_Open : Routine :=
  { name := "set_RMCObject_RMCObject_Open", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Name_wsRMCObjectId" (.varchar 48)
      , input "Type_bType" .tinyint_unsigned
      , input "Type_bSubtype" .tinyint_unsigned
      , input "Type_bFiction" .tinyint_unsigned
      , input "Owner_twRPersonaIx" .bigint
      , input "Resource_qwResource" .bigint
      , input "Resource_sName" (.varchar 48)
      , input "Resource_sReference" (.varchar 128)
      , input "Transform_Position_dX" .double
      , input "Transform_Position_dY" .double
      , input "Transform_Position_dZ" .double
      , input "Transform_Rotation_dX" .double
      , input "Transform_Rotation_dY" .double
      , input "Transform_Rotation_dZ" .double
      , input "Transform_Rotation_dW" .double
      , input "Transform_Scale_dX" .double
      , input "Transform_Scale_dY" .double
      , input "Transform_Scale_dZ" .double
      , input "Orbit_Spin_dttxPeriod" .bigint
      , input "Orbit_Spin_dttxOrigin" .bigint
      , input "Orbit_Spin_dA" .double
      , input "Orbit_Spin_dB" .double
      , input "Bound_dX" .double
      , input "Bound_dY" .double
      , input "Bound_dZ" .double
      , input "Properties_fMass" .float
      , input "Properties_fGravity" .float
      , input "Properties_fColor" .float
      , input "Properties_fBrightness" .float
      , input "Properties_fReflectivity" .float
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["RMCOBJECT_OP_RMCOBJECT_OPEN"] .int (some (int 11))
      , .declare ["nError"] .int (some (int 0))
      , .declare ["bCommit"] .int (some (int 0))
      , .declare ["bError"] .int none
      , .declare ["ObjectHead_Parent_wClass"] .smallint none
      , .declare ["ObjectHead_Parent_twObjectIx"] .bigint none
      , .declare ["twRMCObjectIx_Open"] .bigint none
      , .create_temporary
          "Error"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "dwError" .int (not_null := true)
          , column "sError" (.varchar 255) (not_null := true) ]
      , .create_temporary
          "Event"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "sType" (.varchar 50) (not_null := true)
          , column "Self_wClass" .smallint (not_null := true)
          , column "Self_twObjectIx" .bigint (not_null := true)
          , column "Child_wClass" .smallint (not_null := true)
          , column "Child_twObjectIx" .bigint (not_null := true)
          , column "wFlags" .smallint (not_null := true)
          , column "twEventIz" .bigint (not_null := true)
          , column "sJSON_Object" .text (not_null := true)
          , column "sJSON_Child" .text (not_null := true)
          , column "sJSON_Change" .text (not_null := true) ]
      , .set "twRPersonaIx" (fn "IFNULL" [v "twRPersonaIx", int 0])
      , .set "twRMCObjectIx" (fn "IFNULL" [v "twRMCObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMCObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMCObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Validate_Name"
                  [v "SBO_CLASS_RMCOBJECT", v "twRMCObjectIx", int 0, v "Name_wsRMCObjectId", v "nError"]
              , .call
                  "call_RMCObject_Validate_Type"
                  [ v "SBO_CLASS_RMCOBJECT"
                  , v "twRMCObjectIx"
                  , int 0
                  , v "Type_bType"
                  , v "Type_bSubtype"
                  , v "Type_bFiction"
                  , v "nError" ]
              , .call
                  "call_RMCObject_Validate_Owner"
                  [v "SBO_CLASS_RMCOBJECT", v "twRMCObjectIx", int 0, v "Owner_twRPersonaIx", v "nError"]
              , .call
                  "call_RMCObject_Validate_Resource"
                  [ v "SBO_CLASS_RMCOBJECT"
                  , v "twRMCObjectIx"
                  , int 0
                  , v "Resource_qwResource"
                  , v "Resource_sName"
                  , v "Resource_sReference"
                  , v "nError" ]
              , .call
                  "call_RMCObject_Validate_Transform"
                  [ v "SBO_CLASS_RMCOBJECT"
                  , v "twRMCObjectIx"
                  , int 0
                  , v "Transform_Position_dX"
                  , v "Transform_Position_dY"
                  , v "Transform_Position_dZ"
                  , v "Transform_Rotation_dX"
                  , v "Transform_Rotation_dY"
                  , v "Transform_Rotation_dZ"
                  , v "Transform_Rotation_dW"
                  , v "Transform_Scale_dX"
                  , v "Transform_Scale_dY"
                  , v "Transform_Scale_dZ"
                  , v "nError" ]
              , .call
                  "call_RMCObject_Validate_Orbit_Spin"
                  [ v "SBO_CLASS_RMCOBJECT"
                  , v "twRMCObjectIx"
                  , int 0
                  , v "Orbit_Spin_dttxPeriod"
                  , v "Orbit_Spin_dttxOrigin"
                  , v "Orbit_Spin_dA"
                  , v "Orbit_Spin_dB"
                  , v "nError" ]
              , .call
                  "call_RMCObject_Validate_Bound"
                  [ v "SBO_CLASS_RMCOBJECT"
                  , v "twRMCObjectIx"
                  , int 0
                  , v "Bound_dX"
                  , v "Bound_dY"
                  , v "Bound_dZ"
                  , v "nError" ]
              , .call
                  "call_RMCObject_Validate_Properties"
                  [ v "SBO_CLASS_RMCOBJECT"
                  , v "twRMCObjectIx"
                  , int 0
                  , v "Properties_fMass"
                  , v "Properties_fGravity"
                  , v "Properties_fColor"
                  , v "Properties_fBrightness"
                  , v "Properties_fReflectivity"
                  , v "nError" ]
              , .call
                  "call_RMCObject_Validate_Placement"
                  [ v "Type_bType"
                  , v "Type_bSubtype"
                  , v "Transform_Position_dX"
                  , v "Transform_Position_dY"
                  , v "Transform_Position_dZ"
                  , v "Orbit_Spin_dttxPeriod"
                  , v "Orbit_Spin_dA"
                  , v "Orbit_Spin_dB"
                  , v "Properties_fBrightness"
                  , v "Properties_fReflectivity"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Event_RMCObject_Open"
                  [ v "twRMCObjectIx"
                  , v "Name_wsRMCObjectId"
                  , v "Type_bType"
                  , v "Type_bSubtype"
                  , v "Type_bFiction"
                  , v "Owner_twRPersonaIx"
                  , v "Resource_qwResource"
                  , v "Resource_sName"
                  , v "Resource_sReference"
                  , v "Transform_Position_dX"
                  , v "Transform_Position_dY"
                  , v "Transform_Position_dZ"
                  , v "Transform_Rotation_dX"
                  , v "Transform_Rotation_dY"
                  , v "Transform_Rotation_dZ"
                  , v "Transform_Rotation_dW"
                  , v "Transform_Scale_dX"
                  , v "Transform_Scale_dY"
                  , v "Transform_Scale_dZ"
                  , v "Orbit_Spin_dttxPeriod"
                  , v "Orbit_Spin_dttxOrigin"
                  , v "Orbit_Spin_dA"
                  , v "Orbit_Spin_dB"
                  , v "Bound_dX"
                  , v "Bound_dY"
                  , v "Bound_dZ"
                  , v "Properties_fMass"
                  , v "Properties_fGravity"
                  , v "Properties_fColor"
                  , v "Properties_fBrightness"
                  , v "Properties_fReflectivity"
                  , v "twRMCObjectIx_Open"
                  , v "bError" ]
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .select (plain (select [(v "twRMCObjectIx_Open", some "twRMCObjectIx")]))
                      , .set "bCommit" (int 1) ]) ]
                  [.call "call_Error" [neg (int 1), text "Failed to insert RMCObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMCObject_Log"
                  [v "RMCOBJECT_OP_RMCOBJECT_OPEN", v "sIPAddress", v "twRPersonaIx", v "twRMCObjectIx", v "bError"]
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .call "call_Event_Push" [v "bError"]
                      , .if_
                          [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                          [.call "call_Error" [neg (int 9), text "Failed to push events", v "nError"]] ]) ]
                  [.call "call_Error" [neg (int 8), text "Failed to log action", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 0)
            , [ .select
                  (plain (select [(v "dwError", none), (v "sError", none)] (source := some (table "Error" none))))
              , .rollback ]) ]
          [.commit]
      , .drop_temporary "Error"
      , .drop_temporary "Event"
      , .set "nResult" (sub (sub (v "bCommit") (int 1)) (v "nError")) ] }

def set_RMCObject_RMTObject_Close : Routine :=
  { name := "set_RMCObject_RMTObject_Close", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "twRMTObjectIx_Close" .bigint
      , input "bDeleteAll" .tinyint_unsigned
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["RMCOBJECT_OP_RMTOBJECT_CLOSE"] .int (some (int 14))
      , .declare ["nError"] .int (some (int 0))
      , .declare ["bCommit"] .int (some (int 0))
      , .declare ["bError"] .int none
      , .declare ["ObjectHead_Parent_wClass"] .smallint none
      , .declare ["ObjectHead_Parent_twObjectIx"] .bigint none
      , .declare ["nCount"] .int none
      , .create_temporary
          "Error"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "dwError" .int (not_null := true)
          , column "sError" (.varchar 255) (not_null := true) ]
      , .create_temporary
          "Event"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "sType" (.varchar 50) (not_null := true)
          , column "Self_wClass" .smallint (not_null := true)
          , column "Self_twObjectIx" .bigint (not_null := true)
          , column "Child_wClass" .smallint (not_null := true)
          , column "Child_twObjectIx" .bigint (not_null := true)
          , column "wFlags" .smallint (not_null := true)
          , column "twEventIz" .bigint (not_null := true)
          , column "sJSON_Object" .text (not_null := true)
          , column "sJSON_Child" .text (not_null := true)
          , column "sJSON_Change" .text (not_null := true) ]
      , .set "twRPersonaIx" (fn "IFNULL" [v "twRPersonaIx", int 0])
      , .set "twRMCObjectIx" (fn "IFNULL" [v "twRMCObjectIx", int 0])
      , .set "twRMTObjectIx_Close" (fn "IFNULL" [v "twRMTObjectIx_Close", int 0])
      , .set "bDeleteAll" (fn "IFNULL" [v "bDeleteAll", int 0])
      , .start_transaction
      , .call
          "call_RMCObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMCObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .select_into
                  (plain
                    (select
                      [(count_all, none)]
                      (source := some (table "RMTObject" (some "o")))
                      (condition :=
                          some
                            (and_
                              (eq (col "o" "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMTOBJECT"))
                              (eq (col "o" "ObjectHead_Parent_twObjectIx") (v "twRMTObjectIx_Close"))))))
                  ["nCount"]
              , .select_into
                  (plain
                    (select
                      [(add count_all (v "nCount"), none)]
                      (source := some (table "RMPObject" (some "o")))
                      (condition :=
                          some
                            (and_
                              (eq (col "o" "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMTOBJECT"))
                              (eq (col "o" "ObjectHead_Parent_twObjectIx") (v "twRMTObjectIx_Close"))))))
                  ["nCount"]
              , .if_
                  [ ( le (v "twRMTObjectIx_Close") (int 0)
                    , [.call "call_Error" [int 5, text "twRMTObjectIx_Close is invalid", v "nError"]])
                  , ( and_ (eq (v "bDeleteAll") (int 0)) (gt (v "nCount") (int 0))
                    , [.call "call_Error" [int 6, text "twRMTObjectIx_Close is not empty", v "nError"]]) ]
                  [] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call "call_RMCObject_Event_RMTObject_Close" [v "twRMCObjectIx", v "twRMTObjectIx_Close", v "bError"]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to delete RMTObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMCObject_Log"
                  [v "RMCOBJECT_OP_RMTOBJECT_CLOSE", v "sIPAddress", v "twRPersonaIx", v "twRMCObjectIx", v "bError"]
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .call "call_Event_Push" [v "bError"]
                      , .if_
                          [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                          [.call "call_Error" [neg (int 9), text "Failed to push events", v "nError"]] ]) ]
                  [.call "call_Error" [neg (int 8), text "Failed to log action", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 0)
            , [ .select
                  (plain (select [(v "dwError", none), (v "sError", none)] (source := some (table "Error" none))))
              , .rollback ]) ]
          [.commit]
      , .drop_temporary "Error"
      , .drop_temporary "Event"
      , .set "nResult" (sub (sub (v "bCommit") (int 1)) (v "nError")) ] }

def set_RMCObject_RMTObject_Open : Routine :=
  { name := "set_RMCObject_RMTObject_Open", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Name_wsRMTObjectId" (.varchar 48)
      , input "Type_bType" .tinyint_unsigned
      , input "Type_bSubtype" .tinyint_unsigned
      , input "Type_bFiction" .tinyint_unsigned
      , input "Owner_twRPersonaIx" .bigint
      , input "Resource_qwResource" .bigint
      , input "Resource_sName" (.varchar 48)
      , input "Resource_sReference" (.varchar 128)
      , input "Transform_Position_dX" .double
      , input "Transform_Position_dY" .double
      , input "Transform_Position_dZ" .double
      , input "Transform_Rotation_dX" .double
      , input "Transform_Rotation_dY" .double
      , input "Transform_Rotation_dZ" .double
      , input "Transform_Rotation_dW" .double
      , input "Transform_Scale_dX" .double
      , input "Transform_Scale_dY" .double
      , input "Transform_Scale_dZ" .double
      , input "Bound_dX" .double
      , input "Bound_dY" .double
      , input "Bound_dZ" .double
      , input "Properties_bLockToGround" .tinyint_unsigned
      , input "Properties_bYouth" .tinyint_unsigned
      , input "Properties_bAdult" .tinyint_unsigned
      , input "Properties_bAvatar" .tinyint_unsigned
      , input "bCoord" .tinyint_unsigned
      , input "dA" .double
      , input "dB" .double
      , input "dC" .double
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["RMCOBJECT_OP_RMTOBJECT_OPEN"] .int (some (int 13))
      , .declare ["RMTMATRIX_COORD_NUL"] .int (some (int 0))
      , .declare ["RMTMATRIX_COORD_CAR"] .int (some (int 1))
      , .declare ["RMTMATRIX_COORD_CYL"] .int (some (int 2))
      , .declare ["RMTMATRIX_COORD_GEO"] .int (some (int 3))
      , .declare ["nError"] .int (some (int 0))
      , .declare ["bCommit"] .int (some (int 0))
      , .declare ["bError"] .int none
      , .declare ["ObjectHead_Parent_wClass"] .smallint none
      , .declare ["ObjectHead_Parent_twObjectIx"] .bigint none
      , .declare ["twRMTObjectIx_Open"] .bigint none
      , .create_temporary
          "Error"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "dwError" .int (not_null := true)
          , column "sError" (.varchar 255) (not_null := true) ]
      , .create_temporary
          "Event"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "sType" (.varchar 50) (not_null := true)
          , column "Self_wClass" .smallint (not_null := true)
          , column "Self_twObjectIx" .bigint (not_null := true)
          , column "Child_wClass" .smallint (not_null := true)
          , column "Child_twObjectIx" .bigint (not_null := true)
          , column "wFlags" .smallint (not_null := true)
          , column "twEventIz" .bigint (not_null := true)
          , column "sJSON_Object" .text (not_null := true)
          , column "sJSON_Child" .text (not_null := true)
          , column "sJSON_Change" .text (not_null := true) ]
      , .set "twRPersonaIx" (fn "IFNULL" [v "twRPersonaIx", int 0])
      , .set "twRMCObjectIx" (fn "IFNULL" [v "twRMCObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMCObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMCObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMTObject_Validate_Name"
                  [v "SBO_CLASS_RMCOBJECT", v "twRMCObjectIx", int 0, v "Name_wsRMTObjectId", v "nError"]
              , .call
                  "call_RMTObject_Validate_Type"
                  [ v "SBO_CLASS_RMCOBJECT"
                  , v "twRMCObjectIx"
                  , int 0
                  , v "Type_bType"
                  , v "Type_bSubtype"
                  , v "Type_bFiction"
                  , v "nError" ]
              , .call
                  "call_RMTObject_Validate_Owner"
                  [v "SBO_CLASS_RMCOBJECT", v "twRMCObjectIx", int 0, v "Owner_twRPersonaIx", v "nError"]
              , .call
                  "call_RMTObject_Validate_Resource"
                  [ v "SBO_CLASS_RMCOBJECT"
                  , v "twRMCObjectIx"
                  , int 0
                  , v "Resource_qwResource"
                  , v "Resource_sName"
                  , v "Resource_sReference"
                  , v "nError" ]
              , .call
                  "call_RMTObject_Validate_Bound"
                  [ v "SBO_CLASS_RMCOBJECT"
                  , v "twRMCObjectIx"
                  , int 0
                  , v "Bound_dX"
                  , v "Bound_dY"
                  , v "Bound_dZ"
                  , v "nError" ]
              , .call
                  "call_RMTObject_Validate_Properties"
                  [ v "SBO_CLASS_RMCOBJECT"
                  , v "twRMCObjectIx"
                  , int 0
                  , v "Properties_bLockToGround"
                  , v "Properties_bYouth"
                  , v "Properties_bAdult"
                  , v "Properties_bAvatar"
                  , v "nError" ]
              , .if_
                  [ ( eq (v "bCoord") (v "RMTMATRIX_COORD_NUL")
                    , [ .call
                          "call_RMTObject_Validate_Coord_Nul"
                          [ v "SBO_CLASS_RMCOBJECT"
                          , v "twRMCObjectIx"
                          , int 0
                          , v "Transform_Position_dX"
                          , v "Transform_Position_dY"
                          , v "Transform_Position_dZ"
                          , v "Transform_Rotation_dX"
                          , v "Transform_Rotation_dY"
                          , v "Transform_Rotation_dZ"
                          , v "Transform_Rotation_dW"
                          , v "Transform_Scale_dX"
                          , v "Transform_Scale_dY"
                          , v "Transform_Scale_dZ"
                          , v "nError" ] ])
                  , ( eq (v "bCoord") (v "RMTMATRIX_COORD_CAR")
                    , [ .call
                          "call_RMTObject_Validate_Coord_Car"
                          [v "SBO_CLASS_RMCOBJECT", v "twRMCObjectIx", int 0, v "dA", v "dB", v "dC", v "nError"] ])
                  , ( eq (v "bCoord") (v "RMTMATRIX_COORD_CYL")
                    , [ .call
                          "call_RMTObject_Validate_Coord_Cyl"
                          [v "SBO_CLASS_RMCOBJECT", v "twRMCObjectIx", int 0, v "dA", v "dB", v "dC", v "nError"] ])
                  , ( eq (v "bCoord") (v "RMTMATRIX_COORD_GEO")
                    , [ .call
                          "call_RMTObject_Validate_Coord_Geo"
                          [v "SBO_CLASS_RMCOBJECT", v "twRMCObjectIx", int 0, v "dA", v "dB", v "dC", v "nError"] ]) ]
                  [.call "call_Error" [int 99, text "bCoord is invalid", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Event_RMTObject_Open"
                  [ v "twRMCObjectIx"
                  , v "Name_wsRMTObjectId"
                  , v "Type_bType"
                  , v "Type_bSubtype"
                  , v "Type_bFiction"
                  , v "Owner_twRPersonaIx"
                  , v "Resource_qwResource"
                  , v "Resource_sName"
                  , v "Resource_sReference"
                  , v "Transform_Position_dX"
                  , v "Transform_Position_dY"
                  , v "Transform_Position_dZ"
                  , v "Transform_Rotation_dX"
                  , v "Transform_Rotation_dY"
                  , v "Transform_Rotation_dZ"
                  , v "Transform_Rotation_dW"
                  , v "Transform_Scale_dX"
                  , v "Transform_Scale_dY"
                  , v "Transform_Scale_dZ"
                  , v "Bound_dX"
                  , v "Bound_dY"
                  , v "Bound_dZ"
                  , v "Properties_bLockToGround"
                  , v "Properties_bYouth"
                  , v "Properties_bAdult"
                  , v "Properties_bAvatar"
                  , v "twRMTObjectIx_Open"
                  , v "bError" ]
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .if_
                          [ ( eq (v "bCoord") (v "RMTMATRIX_COORD_NUL")
                            , [ .call
                                  "call_RMTMatrix_Nul"
                                  [ v "SBO_CLASS_RMCOBJECT"
                                  , v "twRMCObjectIx"
                                  , v "twRMTObjectIx_Open"
                                  , v "Transform_Position_dX"
                                  , v "Transform_Position_dY"
                                  , v "Transform_Position_dZ"
                                  , v "Transform_Rotation_dX"
                                  , v "Transform_Rotation_dY"
                                  , v "Transform_Rotation_dZ"
                                  , v "Transform_Rotation_dW"
                                  , v "Transform_Scale_dX"
                                  , v "Transform_Scale_dY"
                                  , v "Transform_Scale_dZ"
                                  , v "nResult" ] ])
                          , ( eq (v "bCoord") (v "RMTMATRIX_COORD_CAR")
                            , [ .call
                                  "call_RMTMatrix_Car"
                                  [v "twRMTObjectIx_Open", v "dA", v "dB", v "dC", v "nResult"] ])
                          , ( eq (v "bCoord") (v "RMTMATRIX_COORD_CYL")
                            , [ .call
                                  "call_RMTMatrix_Cyl"
                                  [v "twRMTObjectIx_Open", v "dA", v "dB", v "dC", v "nResult"] ])
                          , ( eq (v "bCoord") (v "RMTMATRIX_COORD_GEO")
                            , [ .call
                                  "call_RMTMatrix_Geo"
                                  [v "twRMTObjectIx_Open", v "dA", v "dB", v "dC", v "nResult"] ]) ]
                          []
                      , .call
                          "call_RMTMatrix_Relative"
                          [v "SBO_CLASS_RMCOBJECT", v "twRMCObjectIx", v "twRMTObjectIx_Open"]
                      , .select (plain (select [(v "twRMTObjectIx_Open", some "twRMTObjectIx")]))
                      , .set "bCommit" (int 1) ]) ]
                  [.call "call_Error" [neg (int 1), text "Failed to insert RMTObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMCObject_Log"
                  [v "RMCOBJECT_OP_RMTOBJECT_OPEN", v "sIPAddress", v "twRPersonaIx", v "twRMCObjectIx", v "bError"]
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .call "call_Event_Push" [v "bError"]
                      , .if_
                          [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                          [.call "call_Error" [neg (int 9), text "Failed to push events", v "nError"]] ]) ]
                  [.call "call_Error" [neg (int 8), text "Failed to log action", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 0)
            , [ .select
                  (plain (select [(v "dwError", none), (v "sError", none)] (source := some (table "Error" none))))
              , .rollback ]) ]
          [.commit]
      , .drop_temporary "Error"
      , .drop_temporary "Event"
      , .set "nResult" (sub (sub (v "bCommit") (int 1)) (v "nError")) ] }

def set_RMCObject_Resource : Routine :=
  { name := "set_RMCObject_Resource", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Resource_qwResource" .bigint
      , input "Resource_sName" (.varchar 48)
      , input "Resource_sReference" (.varchar 128)
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMCOBJECT_OP_RESOURCE"] .int (some (int 4))
      , .declare ["nError"] .int (some (int 0))
      , .declare ["bCommit"] .int (some (int 0))
      , .declare ["bError"] .int none
      , .declare ["ObjectHead_Parent_wClass"] .smallint none
      , .declare ["ObjectHead_Parent_twObjectIx"] .bigint none
      , .create_temporary
          "Error"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "dwError" .int (not_null := true)
          , column "sError" (.varchar 255) (not_null := true) ]
      , .create_temporary
          "Event"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "sType" (.varchar 50) (not_null := true)
          , column "Self_wClass" .smallint (not_null := true)
          , column "Self_twObjectIx" .bigint (not_null := true)
          , column "Child_wClass" .smallint (not_null := true)
          , column "Child_twObjectIx" .bigint (not_null := true)
          , column "wFlags" .smallint (not_null := true)
          , column "twEventIz" .bigint (not_null := true)
          , column "sJSON_Object" .text (not_null := true)
          , column "sJSON_Child" .text (not_null := true)
          , column "sJSON_Change" .text (not_null := true) ]
      , .set "twRPersonaIx" (fn "IFNULL" [v "twRPersonaIx", int 0])
      , .set "twRMCObjectIx" (fn "IFNULL" [v "twRMCObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMCObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMCObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Validate_Resource"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMCObjectIx"
                  , v "Resource_qwResource"
                  , v "Resource_sName"
                  , v "Resource_sReference"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Event_Resource"
                  [ v "twRMCObjectIx"
                  , v "Resource_qwResource"
                  , v "Resource_sName"
                  , v "Resource_sReference"
                  , v "bError" ]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMCObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMCObject_Log"
                  [v "RMCOBJECT_OP_RESOURCE", v "sIPAddress", v "twRPersonaIx", v "twRMCObjectIx", v "bError"]
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .call "call_Event_Push" [v "bError"]
                      , .if_
                          [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                          [.call "call_Error" [neg (int 9), text "Failed to push events", v "nError"]] ]) ]
                  [.call "call_Error" [neg (int 8), text "Failed to log action", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 0)
            , [ .select
                  (plain (select [(v "dwError", none), (v "sError", none)] (source := some (table "Error" none))))
              , .rollback ]) ]
          [.commit]
      , .drop_temporary "Error"
      , .drop_temporary "Event"
      , .set "nResult" (sub (sub (v "bCommit") (int 1)) (v "nError")) ] }

def set_RMCObject_Ring : Routine :=
  { name := "set_RMCObject_Ring", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Ring_dInner" .double
      , input "Ring_dOuter" .double
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMCOBJECT_OP_RING"] .int (some (int 20))
      , .declare ["nError"] .int (some (int 0))
      , .declare ["bCommit"] .int (some (int 0))
      , .declare ["bError"] .int none
      , .declare ["ObjectHead_Parent_wClass"] .smallint none
      , .declare ["ObjectHead_Parent_twObjectIx"] .bigint none
      , .create_temporary
          "Error"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "dwError" .int (not_null := true)
          , column "sError" (.varchar 255) (not_null := true) ]
      , .create_temporary
          "Event"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "sType" (.varchar 50) (not_null := true)
          , column "Self_wClass" .smallint (not_null := true)
          , column "Self_twObjectIx" .bigint (not_null := true)
          , column "Child_wClass" .smallint (not_null := true)
          , column "Child_twObjectIx" .bigint (not_null := true)
          , column "wFlags" .smallint (not_null := true)
          , column "twEventIz" .bigint (not_null := true)
          , column "sJSON_Object" .text (not_null := true)
          , column "sJSON_Child" .text (not_null := true)
          , column "sJSON_Change" .text (not_null := true) ]
      , .set "twRPersonaIx" (fn "IFNULL" [v "twRPersonaIx", int 0])
      , .set "twRMCObjectIx" (fn "IFNULL" [v "twRMCObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMCObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMCObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Validate_Ring"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMCObjectIx"
                  , v "Ring_dInner"
                  , v "Ring_dOuter"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call "call_RMCObject_Event_Ring" [v "twRMCObjectIx", v "Ring_dInner", v "Ring_dOuter", v "bError"]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMCObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMCObject_Log"
                  [v "RMCOBJECT_OP_RING", v "sIPAddress", v "twRPersonaIx", v "twRMCObjectIx", v "bError"]
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .call "call_Event_Push" [v "bError"]
                      , .if_
                          [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                          [.call "call_Error" [neg (int 9), text "Failed to push events", v "nError"]] ]) ]
                  [.call "call_Error" [neg (int 8), text "Failed to log action", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 0)
            , [ .select
                  (plain (select [(v "dwError", none), (v "sError", none)] (source := some (table "Error" none))))
              , .rollback ]) ]
          [.commit]
      , .drop_temporary "Error"
      , .drop_temporary "Event"
      , .set "nResult" (sub (sub (v "bCommit") (int 1)) (v "nError")) ] }

def set_RMCObject_Rotation : Routine :=
  { name := "set_RMCObject_Rotation", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Transform_Rotation_dX" .double
      , input "Transform_Rotation_dY" .double
      , input "Transform_Rotation_dZ" .double
      , input "Transform_Rotation_dW" .double
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMCOBJECT_OP_ROTATION"] .int (some (int 21))
      , .declare ["nError"] .int (some (int 0))
      , .declare ["bCommit"] .int (some (int 0))
      , .declare ["bError"] .int none
      , .declare ["ObjectHead_Parent_wClass"] .smallint none
      , .declare ["ObjectHead_Parent_twObjectIx"] .bigint none
      , .create_temporary
          "Error"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "dwError" .int (not_null := true)
          , column "sError" (.varchar 255) (not_null := true) ]
      , .create_temporary
          "Event"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "sType" (.varchar 50) (not_null := true)
          , column "Self_wClass" .smallint (not_null := true)
          , column "Self_twObjectIx" .bigint (not_null := true)
          , column "Child_wClass" .smallint (not_null := true)
          , column "Child_twObjectIx" .bigint (not_null := true)
          , column "wFlags" .smallint (not_null := true)
          , column "twEventIz" .bigint (not_null := true)
          , column "sJSON_Object" .text (not_null := true)
          , column "sJSON_Child" .text (not_null := true)
          , column "sJSON_Change" .text (not_null := true) ]
      , .set "twRPersonaIx" (fn "IFNULL" [v "twRPersonaIx", int 0])
      , .set "twRMCObjectIx" (fn "IFNULL" [v "twRMCObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMCObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMCObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Validate_Rotation"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMCObjectIx"
                  , v "Transform_Rotation_dX"
                  , v "Transform_Rotation_dY"
                  , v "Transform_Rotation_dZ"
                  , v "Transform_Rotation_dW"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Event_Rotation"
                  [ v "twRMCObjectIx"
                  , v "Transform_Rotation_dX"
                  , v "Transform_Rotation_dY"
                  , v "Transform_Rotation_dZ"
                  , v "Transform_Rotation_dW"
                  , v "bError" ]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMCObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMCObject_Log"
                  [v "RMCOBJECT_OP_ROTATION", v "sIPAddress", v "twRPersonaIx", v "twRMCObjectIx", v "bError"]
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .call "call_Event_Push" [v "bError"]
                      , .if_
                          [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                          [.call "call_Error" [neg (int 9), text "Failed to push events", v "nError"]] ]) ]
                  [.call "call_Error" [neg (int 8), text "Failed to log action", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 0)
            , [ .select
                  (plain (select [(v "dwError", none), (v "sError", none)] (source := some (table "Error" none))))
              , .rollback ]) ]
          [.commit]
      , .drop_temporary "Error"
      , .drop_temporary "Event"
      , .set "nResult" (sub (sub (v "bCommit") (int 1)) (v "nError")) ] }

def set_RMCObject_Scale : Routine :=
  { name := "set_RMCObject_Scale", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Transform_Scale_dX" .double
      , input "Transform_Scale_dY" .double
      , input "Transform_Scale_dZ" .double
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMCOBJECT_OP_SCALE"] .int (some (int 22))
      , .declare ["nError"] .int (some (int 0))
      , .declare ["bCommit"] .int (some (int 0))
      , .declare ["bError"] .int none
      , .declare ["ObjectHead_Parent_wClass"] .smallint none
      , .declare ["ObjectHead_Parent_twObjectIx"] .bigint none
      , .create_temporary
          "Error"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "dwError" .int (not_null := true)
          , column "sError" (.varchar 255) (not_null := true) ]
      , .create_temporary
          "Event"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "sType" (.varchar 50) (not_null := true)
          , column "Self_wClass" .smallint (not_null := true)
          , column "Self_twObjectIx" .bigint (not_null := true)
          , column "Child_wClass" .smallint (not_null := true)
          , column "Child_twObjectIx" .bigint (not_null := true)
          , column "wFlags" .smallint (not_null := true)
          , column "twEventIz" .bigint (not_null := true)
          , column "sJSON_Object" .text (not_null := true)
          , column "sJSON_Child" .text (not_null := true)
          , column "sJSON_Change" .text (not_null := true) ]
      , .set "twRPersonaIx" (fn "IFNULL" [v "twRPersonaIx", int 0])
      , .set "twRMCObjectIx" (fn "IFNULL" [v "twRMCObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMCObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMCObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Validate_Scale"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMCObjectIx"
                  , v "Transform_Scale_dX"
                  , v "Transform_Scale_dY"
                  , v "Transform_Scale_dZ"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Event_Scale"
                  [ v "twRMCObjectIx"
                  , v "Transform_Scale_dX"
                  , v "Transform_Scale_dY"
                  , v "Transform_Scale_dZ"
                  , v "bError" ]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMCObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMCObject_Log"
                  [v "RMCOBJECT_OP_SCALE", v "sIPAddress", v "twRPersonaIx", v "twRMCObjectIx", v "bError"]
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .call "call_Event_Push" [v "bError"]
                      , .if_
                          [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                          [.call "call_Error" [neg (int 9), text "Failed to push events", v "nError"]] ]) ]
                  [.call "call_Error" [neg (int 8), text "Failed to log action", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 0)
            , [ .select
                  (plain (select [(v "dwError", none), (v "sError", none)] (source := some (table "Error" none))))
              , .rollback ]) ]
          [.commit]
      , .drop_temporary "Error"
      , .drop_temporary "Event"
      , .set "nResult" (sub (sub (v "bCommit") (int 1)) (v "nError")) ] }

def set_RMCObject_Spin : Routine :=
  { name := "set_RMCObject_Spin", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Spin_dttxPeriod" .bigint
      , input "Spin_dttxOrigin" .bigint
      , input "Transform_Position_dX" .double
      , input "Transform_Position_dY" .double
      , input "Transform_Position_dZ" .double
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMCOBJECT_OP_SPIN"] .int (some (int 19))
      , .declare ["nError"] .int (some (int 0))
      , .declare ["bCommit"] .int (some (int 0))
      , .declare ["bError"] .int none
      , .declare ["ObjectHead_Parent_wClass"] .smallint none
      , .declare ["ObjectHead_Parent_twObjectIx"] .bigint none
      , .create_temporary
          "Error"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "dwError" .int (not_null := true)
          , column "sError" (.varchar 255) (not_null := true) ]
      , .create_temporary
          "Event"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "sType" (.varchar 50) (not_null := true)
          , column "Self_wClass" .smallint (not_null := true)
          , column "Self_twObjectIx" .bigint (not_null := true)
          , column "Child_wClass" .smallint (not_null := true)
          , column "Child_twObjectIx" .bigint (not_null := true)
          , column "wFlags" .smallint (not_null := true)
          , column "twEventIz" .bigint (not_null := true)
          , column "sJSON_Object" .text (not_null := true)
          , column "sJSON_Child" .text (not_null := true)
          , column "sJSON_Change" .text (not_null := true) ]
      , .set "twRPersonaIx" (fn "IFNULL" [v "twRPersonaIx", int 0])
      , .set "twRMCObjectIx" (fn "IFNULL" [v "twRMCObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMCObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMCObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Validate_Spin"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMCObjectIx"
                  , v "Spin_dttxPeriod"
                  , v "Spin_dttxOrigin"
                  , v "Transform_Position_dX"
                  , v "Transform_Position_dY"
                  , v "Transform_Position_dZ"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Event_Spin"
                  [ v "twRMCObjectIx"
                  , v "Spin_dttxPeriod"
                  , v "Spin_dttxOrigin"
                  , v "Transform_Position_dX"
                  , v "Transform_Position_dY"
                  , v "Transform_Position_dZ"
                  , v "bError" ]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMCObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMCObject_Log"
                  [v "RMCOBJECT_OP_SPIN", v "sIPAddress", v "twRPersonaIx", v "twRMCObjectIx", v "bError"]
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .call "call_Event_Push" [v "bError"]
                      , .if_
                          [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                          [.call "call_Error" [neg (int 9), text "Failed to push events", v "nError"]] ]) ]
                  [.call "call_Error" [neg (int 8), text "Failed to log action", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 0)
            , [ .select
                  (plain (select [(v "dwError", none), (v "sError", none)] (source := some (table "Error" none))))
              , .rollback ]) ]
          [.commit]
      , .drop_temporary "Error"
      , .drop_temporary "Event"
      , .set "nResult" (sub (sub (v "bCommit") (int 1)) (v "nError")) ] }

def set_RMCObject_Type : Routine :=
  { name := "set_RMCObject_Type", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "Type_bType" .tinyint_unsigned
      , input "Type_bSubtype" .tinyint_unsigned
      , input "Type_bFiction" .tinyint_unsigned
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMCOBJECT_OP_TYPE"] .int (some (int 2))
      , .declare ["nError"] .int (some (int 0))
      , .declare ["bCommit"] .int (some (int 0))
      , .declare ["bError"] .int none
      , .declare ["ObjectHead_Parent_wClass"] .smallint none
      , .declare ["ObjectHead_Parent_twObjectIx"] .bigint none
      , .create_temporary
          "Error"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "dwError" .int (not_null := true)
          , column "sError" (.varchar 255) (not_null := true) ]
      , .create_temporary
          "Event"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "sType" (.varchar 50) (not_null := true)
          , column "Self_wClass" .smallint (not_null := true)
          , column "Self_twObjectIx" .bigint (not_null := true)
          , column "Child_wClass" .smallint (not_null := true)
          , column "Child_twObjectIx" .bigint (not_null := true)
          , column "wFlags" .smallint (not_null := true)
          , column "twEventIz" .bigint (not_null := true)
          , column "sJSON_Object" .text (not_null := true)
          , column "sJSON_Child" .text (not_null := true)
          , column "sJSON_Change" .text (not_null := true) ]
      , .set "twRPersonaIx" (fn "IFNULL" [v "twRPersonaIx", int 0])
      , .set "twRMCObjectIx" (fn "IFNULL" [v "twRMCObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMCObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMCObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [.call "call_Error" [int 21, text "A celestial object's type can't be changed", v "nError"]]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Validate_Type"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMCObjectIx"
                  , v "Type_bType"
                  , v "Type_bSubtype"
                  , v "Type_bFiction"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Event_Type"
                  [v "twRMCObjectIx", v "Type_bType", v "Type_bSubtype", v "Type_bFiction", v "bError"]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMCObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMCObject_Log"
                  [v "RMCOBJECT_OP_TYPE", v "sIPAddress", v "twRPersonaIx", v "twRMCObjectIx", v "bError"]
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .call "call_Event_Push" [v "bError"]
                      , .if_
                          [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                          [.call "call_Error" [neg (int 9), text "Failed to push events", v "nError"]] ]) ]
                  [.call "call_Error" [neg (int 8), text "Failed to log action", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 0)
            , [ .select
                  (plain (select [(v "dwError", none), (v "sError", none)] (source := some (table "Error" none))))
              , .rollback ]) ]
          [.commit]
      , .drop_temporary "Error"
      , .drop_temporary "Event"
      , .set "nResult" (sub (sub (v "bCommit") (int 1)) (v "nError")) ] }

def celestial_routines : List Routine :=
  [ call_RMCObject_Delete_Descendants
  , call_RMCObject_Event
  , call_RMCObject_Event_Bound
  , call_RMCObject_Event_Name
  , call_RMCObject_Event_Orbit
  , call_RMCObject_Event_Owner
  , call_RMCObject_Event_Position
  , call_RMCObject_Event_Precession
  , call_RMCObject_Event_Properties
  , call_RMCObject_Event_RMCObject_Close
  , call_RMCObject_Event_RMCObject_Open
  , call_RMCObject_Event_RMTObject_Close
  , call_RMCObject_Event_RMTObject_Open
  , call_RMCObject_Event_Resource
  , call_RMCObject_Event_Ring
  , call_RMCObject_Event_Rotation
  , call_RMCObject_Event_Scale
  , call_RMCObject_Event_Spin
  , call_RMCObject_Event_Type
  , call_RMCObject_Log
  , call_RMCObject_Select
  , call_RMCObject_Validate
  , call_RMCObject_Validate_Bound
  , call_RMCObject_Validate_Name
  , call_RMCObject_Validate_Orbit
  , call_RMCObject_Validate_Orbit_Spin
  , call_RMCObject_Validate_Owner
  , call_RMCObject_Validate_Placement
  , call_RMCObject_Validate_Position
  , call_RMCObject_Validate_Precession
  , call_RMCObject_Validate_Properties
  , call_RMCObject_Validate_Resource
  , call_RMCObject_Validate_Ring
  , call_RMCObject_Validate_Rotation
  , call_RMCObject_Validate_Scale
  , call_RMCObject_Validate_Spin
  , call_RMCObject_Validate_Transform
  , call_RMCObject_Validate_Type
  , get_RMCObject_Update
  , search_RMCObject
  , set_RMCObject_Bound
  , set_RMCObject_Name
  , set_RMCObject_Orbit
  , set_RMCObject_Owner
  , set_RMCObject_Position
  , set_RMCObject_Precession
  , set_RMCObject_Properties
  , set_RMCObject_RMCObject_Close
  , set_RMCObject_RMCObject_Open
  , set_RMCObject_RMTObject_Close
  , set_RMCObject_RMTObject_Open
  , set_RMCObject_Resource
  , set_RMCObject_Ring
  , set_RMCObject_Rotation
  , set_RMCObject_Scale
  , set_RMCObject_Spin
  , set_RMCObject_Type ]

end SpatialFabric.Stock
