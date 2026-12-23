/-
 * StockRoot.lean
 *
 * This source file is part of the V-Sekai fork of FoundationDB.
 *
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 *
 * Transcribed from MetaversalCorp/MSF_Map_Db at commit 8fd13614cf66a068da11f2593d7a855050b74df7,
 * Copyright 2025 Metaversal Corporation, licensed under the Apache License, Version 2.0. The SQL files
 * transcribed:
 * MySQL/Procedures/RMRoot/call_RMRoot_Event.sql, MySQL/Procedures/RMRoot/call_RMRoot_Event_Name.sql,
 * MySQL/Procedures/RMRoot/call_RMRoot_Event_Owner.sql,
 * MySQL/Procedures/RMRoot/call_RMRoot_Event_RMCObject_Close.sql,
 * MySQL/Procedures/RMRoot/call_RMRoot_Event_RMCObject_Open.sql,
 * MySQL/Procedures/RMRoot/call_RMRoot_Event_RMPObject_Close.sql,
 * MySQL/Procedures/RMRoot/call_RMRoot_Event_RMPObject_Open.sql,
 * MySQL/Procedures/RMRoot/call_RMRoot_Event_RMTObject_Close.sql,
 * MySQL/Procedures/RMRoot/call_RMRoot_Event_RMTObject_Open.sql, MySQL/Procedures/RMRoot/call_RMRoot_Log.sql,
 * MySQL/Procedures/RMRoot/call_RMRoot_Select.sql, MySQL/Procedures/RMRoot/call_RMRoot_Validate.sql,
 * MySQL/Procedures/RMRoot/call_RMRoot_Validate_Name.sql, MySQL/Procedures/RMRoot/call_RMRoot_Validate_Owner.sql,
 * MySQL/Procedures/RMRoot/get_RMRoot_Update.sql, MySQL/Procedures/RMRoot/set_RMRoot_Name.sql,
 * MySQL/Procedures/RMRoot/set_RMRoot_Owner.sql, MySQL/Procedures/RMRoot/set_RMRoot_RMCObject_Close.sql,
 * MySQL/Procedures/RMRoot/set_RMRoot_RMCObject_Open.sql, MySQL/Procedures/RMRoot/set_RMRoot_RMPObject_Close.sql,
 * MySQL/Procedures/RMRoot/set_RMRoot_RMPObject_Open.sql, MySQL/Procedures/RMRoot/set_RMRoot_RMTObject_Close.sql,
 * MySQL/Procedures/RMRoot/set_RMRoot_RMTObject_Open.sql.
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
# The stock procedures of `RMRoot`.

Each stock routine the service's actions reach, as a value of the syntax of `StockSql`: the same name,
the same parameters, and the same statements in the same order. Nothing is repaired: a call with too few
arguments, two cells read in exchanged order, a variable left NULL and then tested, are all here as the
stock text has them. Comments and layout are not carried over.

The text below was written by a reader of the SQL, kept outside this tree, that stops at any construct it
does not know. It is not to be edited by hand: a change here is a change to what stock is said to do.
-/
namespace SpatialFabric.Stock

set_option maxRecDepth 4096

def call_RMRoot_Event : Routine :=
  { name := "call_RMRoot_Event", kind := .procedure,
    parameters := [input "twRMRootIx" .bigint, output "twEventIz" .bigint, output "bError" .int],
    returns := none,
    body :=
      [ .select_into
          (plain
            (select
              [(v "ObjectHead_twEventIz", none)]
              (source := some (table "RMRoot" none))
              (condition := some (eq (v "ObjectHead_Self_twObjectIx") (v "twRMRootIx")))))
          ["twEventIz"]
      , .update
          (table "RMRoot" none)
          []
          [("ObjectHead_twEventIz", add (v "ObjectHead_twEventIz") (int 1))]
          (some (eq (v "ObjectHead_Self_twObjectIx") (v "twRMRootIx")))
      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ] }

def call_RMRoot_Event_Name : Routine :=
  { name := "call_RMRoot_Event_Name", kind := .procedure,
    parameters := [input "twRMRootIx" .bigint, input "Name_wsRMRootId" (.varchar 48), output "bError" .int],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_NULL"] .int (some (int 0))
      , .declare ["SBO_CLASS_RMROOT"] .int (some (int 70))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL"] .int (some (int 16))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMRoot_Event" [v "twRMRootIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .update
                  (table "RMRoot" (some "o"))
                  []
                  [("Name_wsRMRootId", v "Name_wsRMRootId")]
                  (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMRootIx")))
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
                                , (v "SBO_CLASS_RMROOT", none)
                                , (v "twRMRootIx", none)
                                , (v "SBO_CLASS_NULL", none)
                                , (int 0, none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL", none)
                                , (v "twEventIz", none)
                                , (fn "Format_Change" [fn "Format_Name" [v "Name_wsRMRootId"]], none)
                                , (text "{ }", none)
                                , (text "{ }", none) ])))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMRoot_Event_Owner : Routine :=
  { name := "call_RMRoot_Event_Owner", kind := .procedure,
    parameters := [input "twRMRootIx" .bigint, input "Owner_twRPersonaIx" .bigint, output "bError" .int],
    returns := none,
    body :=
      [ .update
          (table "RMRoot" (some "o"))
          []
          [("Owner_twRPersonaIx", v "Owner_twRPersonaIx")]
          (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMRootIx")))
      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ] }

def call_RMRoot_Event_RMCObject_Close : Routine :=
  { name := "call_RMRoot_Event_RMCObject_Close", kind := .procedure,
    parameters := [input "twRMRootIx" .bigint, input "twRMCObjectIx_Close" .bigint, output "bError" .int],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMROOT"] .int (some (int 70))
      , .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_CLOSE"] .int (some (int 2))
      , .declare ["twEventIz"] .bigint none
      , .create_temporary "CObject" [column "ObjectHead_Self_twObjectIx" .bigint (not_null := true)]
      , .create_temporary "TObject" [column "ObjectHead_Self_twObjectIx" .bigint (not_null := true)]
      , .create_temporary "PObject" [column "ObjectHead_Self_twObjectIx" .bigint (not_null := true)]
      , .call "call_RMRoot_Event" [v "twRMRootIx", v "twEventIz", v "bError"]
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
                        , (v "SBO_CLASS_RMROOT", none)
                        , (v "twRMRootIx", none)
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

def call_RMRoot_Event_RMCObject_Open : Routine :=
  { name := "call_RMRoot_Event_RMCObject_Open", kind := .procedure,
    parameters :=
      [ input "twRMRootIx" .bigint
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
      , output "twRMCObjectIx" .bigint
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMROOT"] .int (some (int 70))
      , .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_OPEN"] .int (some (int 1))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMRoot_Event" [v "twRMRootIx", v "twEventIz", v "bError"]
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
                    [ [ v "SBO_CLASS_RMROOT"
                      , v "twRMRootIx"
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
                    , [ .set "twRMCObjectIx" (fn "LAST_INSERT_ID" [])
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
                                , (v "SBO_CLASS_RMROOT", none)
                                , (v "twRMRootIx", none)
                                , (v "SBO_CLASS_RMCOBJECT", none)
                                , (v "twRMCObjectIx", none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_OPEN", none)
                                , (v "twEventIz", none)
                                , (text "{ }", none)
                                , (fn "Format_Change" [fn "Format_RMCObject" [v "twRMCObjectIx"]], none)
                                , (text "{ }", none) ])))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMRoot_Event_RMPObject_Close : Routine :=
  { name := "call_RMRoot_Event_RMPObject_Close", kind := .procedure,
    parameters :=
      [ input "twRMRootIx" .bigint
      , input "twRMPObjectIx_Close" .bigint
      , output "bError" .int
      , input "bReparent" .tinyint_unsigned ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMROOT"] .int (some (int 70))
      , .declare ["SBO_CLASS_RMPOBJECT"] .int (some (int 73))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_CLOSE"] .int (some (int 2))
      , .declare ["twEventIz"] .bigint none
      , .create_temporary "PObject" [column "ObjectHead_Self_twObjectIx" .bigint (not_null := true)]
      , .call "call_RMRoot_Event" [v "twRMRootIx", v "twEventIz", v "bError"]
      , .if_
          [ ( and_ (eq (v "bError") (int 0)) (eq (v "bReparent") (int 0))
            , [.call "call_RMPObject_Delete_Descendants" [v "twRMPObjectIx_Close", v "bError"]]) ]
          []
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
                        [ (text "RMPOBJECT_CLOSE", none)
                        , (v "SBO_CLASS_RMROOT", none)
                        , (v "twRMRootIx", none)
                        , (v "SBO_CLASS_RMPOBJECT", none)
                        , (v "twRMPObjectIx_Close", none)
                        , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_CLOSE", none)
                        , (v "twEventIz", none)
                        , (text "{ }", none)
                        , (text "{ }", none)
                        , (text "{ }", none) ])))
              , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
          []
      , .drop_temporary "PObject" ] }

def call_RMRoot_Event_RMPObject_Open : Routine :=
  { name := "call_RMRoot_Event_RMPObject_Open", kind := .procedure,
    parameters :=
      [ input "twRMRootIx" .bigint
      , input "Name_wsRMPObjectId" (.varchar 48)
      , input "Type_bType" .tinyint_unsigned
      , input "Type_bSubtype" .tinyint_unsigned
      , input "Type_bFiction" .tinyint_unsigned
      , input "Type_bMovable" .tinyint_unsigned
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
      , both "twRMPObjectIx_Open" .bigint
      , output "bError" .int
      , input "bReparent" .tinyint_unsigned ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMROOT"] .int (some (int 70))
      , .declare ["SBO_CLASS_RMPOBJECT"] .int (some (int 73))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_OPEN"] .int (some (int 1))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMRoot_Event" [v "twRMRootIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .if_
                  [ ( eq (v "bReparent") (int 0)
                    , [ .insert
                          "RMPObject"
                          [ "ObjectHead_Parent_wClass"
                          , "ObjectHead_Parent_twObjectIx"
                          , "ObjectHead_Self_wClass"
                          , "ObjectHead_twEventIz"
                          , "ObjectHead_wFlags"
                          , "Name_wsRMPObjectId"
                          , "Type_bType"
                          , "Type_bSubtype"
                          , "Type_bFiction"
                          , "Type_bMovable"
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
                          , "Bound_dZ" ]
                          (.rows
                            [ [ v "SBO_CLASS_RMROOT"
                              , v "twRMRootIx"
                              , v "SBO_CLASS_RMPOBJECT"
                              , int 0
                              , int 32
                              , v "Name_wsRMPObjectId"
                              , v "Type_bType"
                              , v "Type_bSubtype"
                              , v "Type_bFiction"
                              , v "Type_bMovable"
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
                              , v "Bound_dZ" ] ])
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1])
                      , .set "twRMPObjectIx_Open" (fn "LAST_INSERT_ID" []) ]) ]
                  []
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
                                [ (text "RMPOBJECT_OPEN", none)
                                , (v "SBO_CLASS_RMROOT", none)
                                , (v "twRMRootIx", none)
                                , (v "SBO_CLASS_RMPOBJECT", none)
                                , (v "twRMPObjectIx_Open", none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_OPEN", none)
                                , (v "twEventIz", none)
                                , (text "{ }", none)
                                , (fn "Format_Change" [fn "Format_RMPObject" [v "twRMPObjectIx_Open"]], none)
                                , (text "{ }", none) ])))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMRoot_Event_RMTObject_Close : Routine :=
  { name := "call_RMRoot_Event_RMTObject_Close", kind := .procedure,
    parameters := [input "twRMRootIx" .bigint, input "twRMTObjectIx_Close" .bigint, output "bError" .int],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMROOT"] .int (some (int 70))
      , .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_CLOSE"] .int (some (int 2))
      , .declare ["twEventIz"] .bigint none
      , .create_temporary "TObject" [column "ObjectHead_Self_twObjectIx" .bigint (not_null := true)]
      , .create_temporary "PObject" [column "ObjectHead_Self_twObjectIx" .bigint (not_null := true)]
      , .call "call_RMRoot_Event" [v "twRMRootIx", v "twEventIz", v "bError"]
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
                        [ (text "RMTOBJECT_Close", none)
                        , (v "SBO_CLASS_RMROOT", none)
                        , (v "twRMRootIx", none)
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

def call_RMRoot_Event_RMTObject_Open : Routine :=
  { name := "call_RMRoot_Event_RMTObject_Open", kind := .procedure,
    parameters :=
      [ input "twRMRootIx" .bigint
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
      [ .declare ["SBO_CLASS_RMROOT"] .int (some (int 70))
      , .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_OPEN"] .int (some (int 1))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMRoot_Event" [v "twRMRootIx", v "twEventIz", v "bError"]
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
                    [ [ v "SBO_CLASS_RMROOT"
                      , v "twRMRootIx"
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
                                , (v "SBO_CLASS_RMROOT", none)
                                , (v "twRMRootIx", none)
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

def call_RMRoot_Log : Routine :=
  { name := "call_RMRoot_Log", kind := .procedure,
    parameters :=
      [ input "bOp" .tinyint_unsigned
      , input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMRootIx" .bigint
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["dwIPAddress"] (.binary 4) (some (fn "IPstob" [v "sIPAddress"]))
      , .insert
          "RMRootLog"
          ["bOp", "dwIPAddress", "twRPersonaIx", "twRMRootIx"]
          (.rows [[v "bOp", v "dwIPAddress", v "twRPersonaIx", v "twRMRootIx"]])
      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ] }

def call_RMRoot_Select : Routine :=
  { name := "call_RMRoot_Select", kind := .procedure,
    parameters := [input "nResultSet" .int],
    returns := none,
    body :=
      [ .declare ["OBJECTHEAD_FLAG_SUBSCRIBE_PARTIAL"] .int (some (int 16))
      , .declare ["OBJECTHEAD_FLAG_SUBSCRIBE_FULL"] .int (some (int 32))
      , .select
          (plain
            (select
              [ ( fn
                    "Json_RMRoot"
                    [ col "x" "ObjectHead_Self_twObjectIx"
                    , fn
                        "IF"
                        [ eq (v "nResultSet") (int 0)
                        , v "OBJECTHEAD_FLAG_SUBSCRIBE_FULL"
                        , v "OBJECTHEAD_FLAG_SUBSCRIBE_PARTIAL" ] ]
                , some "Object") ]
              (source := some (table "Results" (some "x")))
              (condition := some (eq (col "x" "nResultSet") (v "nResultSet"))))) ] }

def call_RMRoot_Validate : Routine :=
  { name := "call_RMRoot_Validate", kind := .procedure,
    parameters :=
      [ input "twRPersonaIx" .bigint
      , input "twRMRootIx" .bigint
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
              (source := some (table "RMRoot" (some "o")))
              (condition := some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMRootIx")))))
          ["ObjectHead_Parent_wClass", "ObjectHead_Parent_twObjectIx"]
      , .set "nCount" (fn "ROW_COUNT" [])
      , .if_
          [ (le (v "twRPersonaIx") (int 0), [.call "call_Error" [int 1, text "twRPersonaIx is invalid", v "nError"]])
          , (le (v "twRMRootIx") (int 0), [.call "call_Error" [int 2, text "twRMRootIx is invalid", v "nError"]])
          , (ne (v "nCount") (int 1), [.call "call_Error" [int 3, text "twRMRootIx is unknown", v "nError"]])
          , (eq (v "bAdmin") (int 0), [.call "call_Error" [int 4, text "Invalid rights", v "nError"]]) ]
          [] ] }

def call_RMRoot_Validate_Name : Routine :=
  { name := "call_RMRoot_Validate_Name", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMRootIx" .bigint
      , input "Name_wsRMRootId" (.varchar 48)
      , both "nError" .int ],
    returns := none,
    body :=
      [ .if_
          [(is_null (v "Name_wsRMRootId"), [.call "call_Error" [int 21, text "Name_wsRMRootId is NULL", v "nError"]])]
          [] ] }

def call_RMRoot_Validate_Owner : Routine :=
  { name := "call_RMRoot_Validate_Owner", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMRootIx" .bigint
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

def get_RMRoot_Update : Routine :=
  { name := "get_RMRoot_Update", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMRootIx" .bigint
      , output "nResult" .bigint ],
    returns := none,
    body :=
      [ .declare ["bCommit"] .int (some (int 0))
      , .declare ["nError"] .int (some (int 0))
      , .create_temporary
          "Error"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "dwError" .int (not_null := true)
          , column "sError" (.varchar 255) (not_null := true) ]
      , .create_temporary "Results" [column "nResultSet" .int, column "ObjectHead_Self_twObjectIx" .bigint]
      , .set "twRPersonaIx" (fn "IFNULL" [v "twRPersonaIx", int 0])
      , .set "twRMRootIx" (fn "IFNULL" [v "twRMRootIx", int 0])
      , .if_ [(lt (v "twRPersonaIx") (int 0), [.call "call_Error" [int 1, text "Session is invalid", v "nError"]])] []
      , .if_ [(le (v "twRMRootIx") (int 0), [.call "call_Error" [int 2, text "Root is invalid", v "nError"]])] []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .insert
                  "Results"
                  []
                  (.query
                    (plain
                      (select
                        [(int 0, none), (col "r" "ObjectHead_Self_twObjectIx", none)]
                        (source := some (table "RMRoot" (some "r")))
                        (condition := some (eq (col "r" "ObjectHead_Self_twObjectIx") (v "twRMRootIx"))))))
              , .if_
                  [ ( eq (fn "ROW_COUNT" []) (int 1)
                    , [ .insert
                          "Results"
                          []
                          (.query
                            (plain
                              (select
                                [(int 1, none), (col "c" "ObjectHead_Self_twObjectIx", none)]
                                (source := some (table "RMRoot" (some "r")))
                                (joins :=
                                    [ ( table "RMCObject" (some "c")
                                      , and_
                                          (eq (col "c" "ObjectHead_Parent_wClass") (col "r" "ObjectHead_Self_wClass"))
                                          (eq
                                            (col "c" "ObjectHead_Parent_twObjectIx")
                                            (col "r" "ObjectHead_Self_twObjectIx"))) ])
                                (condition := some (eq (col "r" "ObjectHead_Self_twObjectIx") (v "twRMRootIx")))
                                (order := [(col "c" "ObjectHead_Self_twObjectIx", false)]))))
                      , .insert
                          "Results"
                          []
                          (.query
                            (plain
                              (select
                                [(int 2, none), (col "t" "ObjectHead_Self_twObjectIx", none)]
                                (source := some (table "RMRoot" (some "r")))
                                (joins :=
                                    [ ( table "RMTObject" (some "t")
                                      , and_
                                          (eq (col "t" "ObjectHead_Parent_wClass") (col "r" "ObjectHead_Self_wClass"))
                                          (eq
                                            (col "t" "ObjectHead_Parent_twObjectIx")
                                            (col "r" "ObjectHead_Self_twObjectIx"))) ])
                                (condition := some (eq (col "r" "ObjectHead_Self_twObjectIx") (v "twRMRootIx")))
                                (order := [(col "t" "ObjectHead_Self_twObjectIx", false)]))))
                      , .insert
                          "Results"
                          []
                          (.query
                            (plain
                              (select
                                [(int 3, none), (col "p" "ObjectHead_Self_twObjectIx", none)]
                                (source := some (table "RMRoot" (some "r")))
                                (joins :=
                                    [ ( table "RMPObject" (some "p")
                                      , and_
                                          (eq (col "p" "ObjectHead_Parent_wClass") (col "r" "ObjectHead_Self_wClass"))
                                          (eq
                                            (col "p" "ObjectHead_Parent_twObjectIx")
                                            (col "r" "ObjectHead_Self_twObjectIx"))) ])
                                (condition := some (eq (col "r" "ObjectHead_Self_twObjectIx") (v "twRMRootIx")))
                                (order := [(col "p" "ObjectHead_Self_twObjectIx", false)]))))
                      , .call "call_RMRoot_Select" [int 0]
                      , .call "call_RMCObject_Select" [int 1]
                      , .call "call_RMTObject_Select" [int 2]
                      , .call "call_RMPObject_Select" [int 3]
                      , .set "bCommit" (int 1) ]) ]
                  [.call "call_Error" [int 3, text "Root does not exist", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 0)
            , [ .select
                  (plain (select [(v "dwError", none), (v "sError", none)] (source := some (table "Error" none)))) ]) ]
          []
      , .drop_temporary "Error"
      , .drop_temporary "Results"
      , .set "nResult" (sub (sub (v "bCommit") (int 1)) (v "nError")) ] }

def set_RMRoot_Name : Routine :=
  { name := "set_RMRoot_Name", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMRootIx" .bigint
      , input "Name_wsRMRootId" (.varchar 48)
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMROOT_OP_NAME"] .int (some (int 1))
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
      , .set "twRMRootIx" (fn "IFNULL" [v "twRMRootIx", int 0])
      , .start_transaction
      , .call
          "call_RMRoot_Validate"
          [ v "twRPersonaIx"
          , v "twRMRootIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMRoot_Validate_Name"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMRootIx"
                  , v "Name_wsRMRootId"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call "call_RMRoot_Event_Name" [v "twRMRootIx", v "Name_wsRMRootId", v "bError"]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMRoot", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMRoot_Log"
                  [v "RMROOT_OP_NAME", v "sIPAddress", v "twRPersonaIx", v "twRMRootIx", v "bError"]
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

def set_RMRoot_Owner : Routine :=
  { name := "set_RMRoot_Owner", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMRootIx" .bigint
      , input "Owner_twRPersonaIx" .bigint
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMROOT_OP_OWNER"] .int (some (int 3))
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
      , .set "twRMRootIx" (fn "IFNULL" [v "twRMRootIx", int 0])
      , .start_transaction
      , .call
          "call_RMRoot_Validate"
          [ v "twRPersonaIx"
          , v "twRMRootIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMRoot_Validate_Owner"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMRootIx"
                  , v "Owner_twRPersonaIx"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call "call_RMRoot_Event_Owner" [v "twRMRootIx", v "Owner_twRPersonaIx", v "bError"]
              , .if_
                  [(gt (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMRoot", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMRoot_Log"
                  [v "RMROOT_OP_OWNER", v "sIPAddress", v "twRPersonaIx", v "twRMRootIx", v "bError"]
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

def set_RMRoot_RMCObject_Close : Routine :=
  { name := "set_RMRoot_RMCObject_Close", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMRootIx" .bigint
      , input "twRMCObjectIx_Close" .bigint
      , input "bDeleteAll" .tinyint_unsigned
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["RMROOT_OP_RMCOBJECT_CLOSE"] .int (some (int 14))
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
      , .set "twRMRootIx" (fn "IFNULL" [v "twRMRootIx", int 0])
      , .set "twRMCObjectIx_Close" (fn "IFNULL" [v "twRMCObjectIx_Close", int 0])
      , .set "bDeleteAll" (fn "IFNULL" [v "bDeleteAll", int 0])
      , .start_transaction
      , .call
          "call_RMRoot_Validate"
          [ v "twRPersonaIx"
          , v "twRMRootIx"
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
            , [ .call "call_RMRoot_Event_RMCObject_Close" [v "twRMRootIx", v "twRMCObjectIx_Close", v "bError"]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to delete RMCObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMRoot_Log"
                  [v "RMROOT_OP_RMCOBJECT_CLOSE", v "sIPAddress", v "twRPersonaIx", v "twRMRootIx", v "bError"]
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

def set_RMRoot_RMCObject_Open : Routine :=
  { name := "set_RMRoot_RMCObject_Open", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMRootIx" .bigint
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
      [ .declare ["SBO_CLASS_RMROOT"] .int (some (int 70))
      , .declare ["RMROOT_OP_RMCOBJECT_OPEN"] .int (some (int 12))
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
      , .set "twRMRootIx" (fn "IFNULL" [v "twRMRootIx", int 0])
      , .start_transaction
      , .call
          "call_RMRoot_Validate"
          [ v "twRPersonaIx"
          , v "twRMRootIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMCObject_Validate_Name"
                  [v "SBO_CLASS_RMROOT", v "twRMRootIx", int 0, v "Name_wsRMCObjectId", v "nError"]
              , .call
                  "call_RMCObject_Validate_Type"
                  [ v "SBO_CLASS_RMROOT"
                  , v "twRMRootIx"
                  , int 0
                  , v "Type_bType"
                  , v "Type_bSubtype"
                  , v "Type_bFiction"
                  , v "nError" ]
              , .call
                  "call_RMCObject_Validate_Owner"
                  [v "SBO_CLASS_RMROOT", v "twRMRootIx", int 0, v "Owner_twRPersonaIx", v "nError"]
              , .call
                  "call_RMCObject_Validate_Resource"
                  [ v "SBO_CLASS_RMROOT"
                  , v "twRMRootIx"
                  , int 0
                  , v "Resource_qwResource"
                  , v "Resource_sName"
                  , v "Resource_sReference"
                  , v "nError" ]
              , .call
                  "call_RMCObject_Validate_Transform"
                  [ v "SBO_CLASS_RMROOT"
                  , v "twRMRootIx"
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
                  [ v "SBO_CLASS_RMROOT"
                  , v "twRMRootIx"
                  , int 0
                  , v "Orbit_Spin_dttxPeriod"
                  , v "Orbit_Spin_dttxOrigin"
                  , v "Orbit_Spin_dA"
                  , v "Orbit_Spin_dB"
                  , v "nError" ]
              , .call
                  "call_RMCObject_Validate_Bound"
                  [v "SBO_CLASS_RMROOT", v "twRMRootIx", int 0, v "Bound_dX", v "Bound_dY", v "Bound_dZ", v "nError"]
              , .call
                  "call_RMCObject_Validate_Properties"
                  [ v "SBO_CLASS_RMROOT"
                  , v "twRMRootIx"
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
                  "call_RMRoot_Event_RMCObject_Open"
                  [ v "twRMRootIx"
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
                  "call_RMRoot_Log"
                  [v "RMROOT_OP_RMCOBJECT_OPEN", v "sIPAddress", v "twRPersonaIx", v "twRMRootIx", v "bError"]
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

def set_RMRoot_RMPObject_Close : Routine :=
  { name := "set_RMRoot_RMPObject_Close", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMRootIx" .bigint
      , input "twRMPObjectIx_Close" .bigint
      , input "bDeleteAll" .tinyint_unsigned
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMPOBJECT"] .int (some (int 73))
      , .declare ["RMROOT_OP_RMPOBJECT_CLOSE"] .int (some (int 17))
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
      , .set "twRMRootIx" (fn "IFNULL" [v "twRMRootIx", int 0])
      , .set "twRMPObjectIx_Close" (fn "IFNULL" [v "twRMPObjectIx_Close", int 0])
      , .set "bDeleteAll" (fn "IFNULL" [v "bDeleteAll", int 0])
      , .start_transaction
      , .call
          "call_RMRoot_Validate"
          [ v "twRPersonaIx"
          , v "twRMRootIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .select_into
                  (plain
                    (select
                      [(count_all, none)]
                      (source := some (table "RMPObject" (some "o")))
                      (condition :=
                          some
                            (and_
                              (eq (col "o" "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMPOBJECT"))
                              (eq (col "o" "ObjectHead_Parent_twObjectIx") (v "twRMPObjectIx_Close"))))))
                  ["nCount"]
              , .if_
                  [ ( le (v "twRMPObjectIx_Close") (int 0)
                    , [.call "call_Error" [int 5, text "twRMPObjectIx_Close is invalid", v "nError"]])
                  , ( and_ (eq (v "bDeleteAll") (int 0)) (gt (v "nCount") (int 0))
                    , [.call "call_Error" [int 6, text "twRMPObjectIx_Close is not empty", v "nError"]]) ]
                  [] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMRoot_Event_RMPObject_Close"
                  [v "twRMRootIx", v "twRMPObjectIx_Close", v "bError", int 0]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to delete RMPObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMRoot_Log"
                  [v "RMROOT_OP_RMPOBJECT_CLOSE", v "sIPAddress", v "twRPersonaIx", v "twRMRootIx", v "bError"]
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

def set_RMRoot_RMPObject_Open : Routine :=
  { name := "set_RMRoot_RMPObject_Open", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMRootIx" .bigint
      , input "Name_wsRMPObjectId" (.varchar 48)
      , input "Type_bType" .tinyint_unsigned
      , input "Type_bSubtype" .tinyint_unsigned
      , input "Type_bFiction" .tinyint_unsigned
      , input "Type_bMovable" .tinyint_unsigned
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
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMROOT"] .int (some (int 70))
      , .declare ["RMROOT_OP_RMPOBJECT_OPEN"] .int (some (int 16))
      , .declare ["nError"] .int (some (int 0))
      , .declare ["bCommit"] .int (some (int 0))
      , .declare ["bError"] .int none
      , .declare ["ObjectHead_Parent_wClass"] .smallint none
      , .declare ["ObjectHead_Parent_twObjectIx"] .bigint none
      , .declare ["twRMPObjectIx_Open"] .bigint none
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
      , .set "twRMRootIx" (fn "IFNULL" [v "twRMRootIx", int 0])
      , .start_transaction
      , .call
          "call_RMRoot_Validate"
          [ v "twRPersonaIx"
          , v "twRMRootIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMPObject_Validate_Name"
                  [v "SBO_CLASS_RMROOT", v "twRMRootIx", int 0, v "Name_wsRMPObjectId", v "nError"]
              , .call
                  "call_RMPObject_Validate_Type"
                  [ v "SBO_CLASS_RMROOT"
                  , v "twRMRootIx"
                  , int 0
                  , v "Type_bType"
                  , v "Type_bSubtype"
                  , v "Type_bFiction"
                  , v "Type_bMovable"
                  , v "nError" ]
              , .call
                  "call_RMPObject_Validate_Owner"
                  [v "SBO_CLASS_RMROOT", v "twRMRootIx", int 0, v "Owner_twRPersonaIx", v "nError"]
              , .call
                  "call_RMPObject_Validate_Resource"
                  [ v "SBO_CLASS_RMROOT"
                  , v "twRMRootIx"
                  , int 0
                  , v "Resource_qwResource"
                  , v "Resource_sName"
                  , v "Resource_sReference"
                  , v "nError" ]
              , .call
                  "call_RMPObject_Validate_Transform"
                  [ v "SBO_CLASS_RMROOT"
                  , v "twRMRootIx"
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
                  "call_RMPObject_Validate_Bound"
                  [v "SBO_CLASS_RMROOT", v "twRMRootIx", int 0, v "Bound_dX", v "Bound_dY", v "Bound_dZ", v "nError"] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMRoot_Event_RMPObject_Open"
                  [ v "twRMRootIx"
                  , v "Name_wsRMPObjectId"
                  , v "Type_bType"
                  , v "Type_bSubtype"
                  , v "Type_bFiction"
                  , v "Type_bMovable"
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
                  , v "twRMPObjectIx_Open"
                  , v "bError"
                  , int 0 ]
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .select (plain (select [(v "twRMPObjectIx_Open", some "twRMPObjectIx")]))
                      , .set "bCommit" (int 1) ]) ]
                  [.call "call_Error" [neg (int 1), text "Failed to insert RMPObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMRoot_Log"
                  [v "RMROOT_OP_RMPOBJECT_OPEN", v "sIPAddress", v "twRPersonaIx", v "twRMRootIx", v "bError"]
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

def set_RMRoot_RMTObject_Close : Routine :=
  { name := "set_RMRoot_RMTObject_Close", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMRootIx" .bigint
      , input "twRMTObjectIx_Close" .bigint
      , input "bDeleteAll" .tinyint_unsigned
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["RMROOT_OP_RMTOBJECT_CLOSE"] .int (some (int 14))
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
      , .set "twRMRootIx" (fn "IFNULL" [v "twRMRootIx", int 0])
      , .set "twRMTObjectIx_Close" (fn "IFNULL" [v "twRMTObjectIx_Close", int 0])
      , .set "bDeleteAll" (fn "IFNULL" [v "bDeleteAll", int 0])
      , .start_transaction
      , .call
          "call_RMRoot_Validate"
          [ v "twRPersonaIx"
          , v "twRMRootIx"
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
            , [ .call "call_RMRoot_Event_RMTObject_Close" [v "twRMRootIx", v "twRMTObjectIx_Close", v "bError"]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to delete RMTObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMRoot_Log"
                  [v "RMROOT_OP_RMTOBJECT_CLOSE", v "sIPAddress", v "twRPersonaIx", v "twRMRootIx", v "bError"]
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

def set_RMRoot_RMTObject_Open : Routine :=
  { name := "set_RMRoot_RMTObject_Open", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMRootIx" .bigint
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
      [ .declare ["SBO_CLASS_RMROOT"] .int (some (int 70))
      , .declare ["RMROOT_OP_RMTOBJECT_OPEN"] .int (some (int 13))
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
      , .set "twRMRootIx" (fn "IFNULL" [v "twRMRootIx", int 0])
      , .start_transaction
      , .call
          "call_RMRoot_Validate"
          [ v "twRPersonaIx"
          , v "twRMRootIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMTObject_Validate_Name"
                  [v "SBO_CLASS_RMROOT", v "twRMRootIx", int 0, v "Name_wsRMTObjectId", v "nError"]
              , .call
                  "call_RMTObject_Validate_Type"
                  [ v "SBO_CLASS_RMROOT"
                  , v "twRMRootIx"
                  , int 0
                  , v "Type_bType"
                  , v "Type_bSubtype"
                  , v "Type_bFiction"
                  , v "nError" ]
              , .call
                  "call_RMTObject_Validate_Owner"
                  [v "SBO_CLASS_RMROOT", v "twRMRootIx", int 0, v "Owner_twRPersonaIx", v "nError"]
              , .call
                  "call_RMTObject_Validate_Resource"
                  [ v "SBO_CLASS_RMROOT"
                  , v "twRMRootIx"
                  , int 0
                  , v "Resource_qwResource"
                  , v "Resource_sName"
                  , v "Resource_sReference"
                  , v "nError" ]
              , .call
                  "call_RMTObject_Validate_Bound"
                  [v "SBO_CLASS_RMROOT", v "twRMRootIx", int 0, v "Bound_dX", v "Bound_dY", v "Bound_dZ", v "nError"]
              , .call
                  "call_RMTObject_Validate_Properties"
                  [ v "SBO_CLASS_RMROOT"
                  , v "twRMRootIx"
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
                          [ v "SBO_CLASS_RMROOT"
                          , v "twRMRootIx"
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
                          [v "SBO_CLASS_RMROOT", v "twRMRootIx", int 0, v "dA", v "dB", v "dC", v "nError"] ])
                  , ( eq (v "bCoord") (v "RMTMATRIX_COORD_CYL")
                    , [ .call
                          "call_RMTObject_Validate_Coord_Cyl"
                          [v "SBO_CLASS_RMROOT", v "twRMRootIx", int 0, v "dA", v "dB", v "dC", v "nError"] ])
                  , ( eq (v "bCoord") (v "RMTMATRIX_COORD_GEO")
                    , [ .call
                          "call_RMTObject_Validate_Coord_Geo"
                          [v "SBO_CLASS_RMROOT", v "twRMRootIx", int 0, v "dA", v "dB", v "dC", v "nError"] ]) ]
                  [.call "call_Error" [int 99, text "bCoord is invalid", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMRoot_Event_RMTObject_Open"
                  [ v "twRMRootIx"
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
                                  [ v "SBO_CLASS_RMROOT"
                                  , v "twRMRootIx"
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
                          [v "SBO_CLASS_RMROOT", v "twRMRootIx", v "twRMTObjectIx_Open"]
                      , .select (plain (select [(v "twRMTObjectIx_Open", some "twRMTObjectIx")]))
                      , .set "bCommit" (int 1) ]) ]
                  [.call "call_Error" [neg (int 1), text "Failed to insert RMTObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMRoot_Log"
                  [v "RMROOT_OP_RMTOBJECT_OPEN", v "sIPAddress", v "twRPersonaIx", v "twRMRootIx", v "bError"]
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

def root_routines : List Routine :=
  [ call_RMRoot_Event
  , call_RMRoot_Event_Name
  , call_RMRoot_Event_Owner
  , call_RMRoot_Event_RMCObject_Close
  , call_RMRoot_Event_RMCObject_Open
  , call_RMRoot_Event_RMPObject_Close
  , call_RMRoot_Event_RMPObject_Open
  , call_RMRoot_Event_RMTObject_Close
  , call_RMRoot_Event_RMTObject_Open
  , call_RMRoot_Log
  , call_RMRoot_Select
  , call_RMRoot_Validate
  , call_RMRoot_Validate_Name
  , call_RMRoot_Validate_Owner
  , get_RMRoot_Update
  , set_RMRoot_Name
  , set_RMRoot_Owner
  , set_RMRoot_RMCObject_Close
  , set_RMRoot_RMCObject_Open
  , set_RMRoot_RMPObject_Close
  , set_RMRoot_RMPObject_Open
  , set_RMRoot_RMTObject_Close
  , set_RMRoot_RMTObject_Open ]

end SpatialFabric.Stock
