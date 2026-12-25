/-
 * StockPhysical.lean
 *
 * This source file is part of the V-Sekai fork of FoundationDB.
 *
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 *
 * Transcribed from MetaversalCorp/MSF_Map_Db at commit 8fd13614cf66a068da11f2593d7a855050b74df7,
 * Copyright 2025 Metaversal Corporation, licensed under the Apache License, Version 2.0. The SQL files
 * transcribed:
 * MySQL/Procedures/RMPObject/call_RMPObject_Delete_Descendants.sql,
 * MySQL/Procedures/RMPObject/call_RMPObject_Event.sql, MySQL/Procedures/RMPObject/call_RMPObject_Event_Bound.sql,
 * MySQL/Procedures/RMPObject/call_RMPObject_Event_Name.sql,
 * MySQL/Procedures/RMPObject/call_RMPObject_Event_Owner.sql,
 * MySQL/Procedures/RMPObject/call_RMPObject_Event_RMPObject_Close.sql,
 * MySQL/Procedures/RMPObject/call_RMPObject_Event_RMPObject_Open.sql,
 * MySQL/Procedures/RMPObject/call_RMPObject_Event_Resource.sql,
 * MySQL/Procedures/RMPObject/call_RMPObject_Event_Transform.sql,
 * MySQL/Procedures/RMPObject/call_RMPObject_Event_Type.sql, MySQL/Procedures/RMPObject/call_RMPObject_Log.sql,
 * MySQL/Procedures/RMPObject/call_RMPObject_Select.sql, MySQL/Procedures/RMPObject/call_RMPObject_Validate.sql,
 * MySQL/Procedures/RMPObject/call_RMPObject_Validate_Bound.sql,
 * MySQL/Procedures/RMPObject/call_RMPObject_Validate_Name.sql,
 * MySQL/Procedures/RMPObject/call_RMPObject_Validate_Owner.sql,
 * MySQL/Procedures/RMPObject/call_RMPObject_Validate_Resource.sql,
 * MySQL/Procedures/RMPObject/call_RMPObject_Validate_Transform.sql,
 * MySQL/Procedures/RMPObject/call_RMPObject_Validate_Type.sql,
 * MySQL/Procedures/RMPObject/get_RMPObject_Update.sql, MySQL/Procedures/RMPObject/set_RMPObject_Bound.sql,
 * MySQL/Procedures/RMPObject/set_RMPObject_Name.sql, MySQL/Procedures/RMPObject/set_RMPObject_Owner.sql,
 * MySQL/Procedures/RMPObject/set_RMPObject_Parent.sql,
 * MySQL/Procedures/RMPObject/set_RMPObject_RMPObject_Close.sql,
 * MySQL/Procedures/RMPObject/set_RMPObject_RMPObject_Open.sql,
 * MySQL/Procedures/RMPObject/set_RMPObject_Resource.sql, MySQL/Procedures/RMPObject/set_RMPObject_Transform.sql,
 * MySQL/Procedures/RMPObject/set_RMPObject_Type.sql.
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
# The stock procedures of `RMPObject`.

Each stock routine the service's actions reach, as a value of the syntax of `StockSql`: the same name,
the same parameters, and the same statements in the same order. Nothing is repaired: a call with too few
arguments, two cells read in exchanged order, a variable left NULL and then tested, are all here as the
stock text has them. Comments and layout are not carried over.

The text below was written by a reader of the SQL, kept outside this tree, that stops at any construct it
does not know. It is not to be edited by hand: a change here is a change to what stock is said to do.
-/
namespace SpatialFabric.Stock

set_option maxRecDepth 4096

def call_RMPObject_Delete_Descendants : Routine :=
  { name := "call_RMPObject_Delete_Descendants", kind := .procedure,
    parameters := [input "twRMPObjectIx" .bigint, output "bError" .int],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["SBO_CLASS_RMPOBJECT"] .int (some (int 73))
      , .declare ["nCount"] .int none
      , .if_
          [ ( is_null (v "twRMPObjectIx")
            , [ .insert
                  "PObject"
                  ["ObjectHead_Self_twObjectIx"]
                  (.query
                    (recursive
                      "Tree"
                      (select
                        [(col "oa" "ObjectHead_Self_twObjectIx", none)]
                        (source := some (table "TObject" (some "p")))
                        (joins :=
                            [ ( table "RMPObject" (some "oa")
                              , and_
                                  (eq (col "oa" "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMTOBJECT"))
                                  (eq
                                    (col "oa" "ObjectHead_Parent_twObjectIx")
                                    (col "p" "ObjectHead_Self_twObjectIx"))) ]))
                      (select
                        [(col "ob" "ObjectHead_Self_twObjectIx", none)]
                        (source := some (table "Tree" (some "t")))
                        (joins :=
                            [ ( table "RMPObject" (some "ob")
                              , and_
                                  (eq (col "ob" "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMPOBJECT"))
                                  (eq
                                    (col "ob" "ObjectHead_Parent_twObjectIx")
                                    (col "t" "ObjectHead_Self_twObjectIx"))) ]))
                      (select [(v "ObjectHead_Self_twObjectIx", none)] (source := some (table "Tree" none)))))
              , .set "bError" (int 0)
              , .set "nCount" (int 0) ]) ]
          [ .insert
              "PObject"
              ["ObjectHead_Self_twObjectIx"]
              (.query
                (recursive
                  "Tree"
                  (select
                    [(col "oa" "ObjectHead_Self_twObjectIx", none)]
                    (source := some (table "RMPObject" (some "oa")))
                    (condition :=
                        some
                          (and_
                            (eq (col "oa" "ObjectHead_Self_wClass") (v "SBO_CLASS_RMPOBJECT"))
                            (eq (col "oa" "ObjectHead_Self_twObjectIx") (v "twRMPObjectIx")))))
                  (select
                    [(col "ob" "ObjectHead_Self_twObjectIx", none)]
                    (source := some (table "Tree" (some "t")))
                    (joins :=
                        [ ( table "RMPObject" (some "ob")
                          , and_
                              (eq (col "ob" "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMPOBJECT"))
                              (eq (col "ob" "ObjectHead_Parent_twObjectIx") (col "t" "ObjectHead_Self_twObjectIx"))) ]))
                  (select [(v "ObjectHead_Self_twObjectIx", none)] (source := some (table "Tree" none)))))
          , .set "bError" (int 0)
          , .set "nCount" (int 1) ]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .delete
                  (some "o")
                  (table "PObject" (some "p"))
                  [ ( table "RMPObject" (some "o")
                    , eq (col "o" "ObjectHead_Self_twObjectIx") (col "p" "ObjectHead_Self_twObjectIx")) ]
                  none
              , .set "bError" (fn "IF" [ge (fn "ROW_COUNT" []) (v "nCount"), int 0, int 1]) ]) ]
          [] ] }

def call_RMPObject_Event : Routine :=
  { name := "call_RMPObject_Event", kind := .procedure,
    parameters := [input "twRMPObjectIx" .bigint, output "twEventIz" .bigint, output "bError" .int],
    returns := none,
    body :=
      [ .select_into
          (plain
            (select
              [(v "ObjectHead_twEventIz", none)]
              (source := some (table "RMPObject" none))
              (condition := some (eq (v "ObjectHead_Self_twObjectIx") (v "twRMPObjectIx")))))
          ["twEventIz"]
      , .update
          (table "RMPObject" none)
          []
          [("ObjectHead_twEventIz", add (v "ObjectHead_twEventIz") (int 1))]
          (some (eq (v "ObjectHead_Self_twObjectIx") (v "twRMPObjectIx")))
      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ] }

def call_RMPObject_Event_Bound : Routine :=
  { name := "call_RMPObject_Event_Bound", kind := .procedure,
    parameters :=
      [ input "twRMPObjectIx" .bigint
      , input "Bound_dX" .double
      , input "Bound_dY" .double
      , input "Bound_dZ" .double
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_NULL"] .int (some (int 0))
      , .declare ["SBO_CLASS_RMPOBJECT"] .int (some (int 73))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL"] .int (some (int 16))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMPObject_Event" [v "twRMPObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .update
                  (table "RMPObject" (some "o"))
                  []
                  [("Bound_dX", v "Bound_dX"), ("Bound_dY", v "Bound_dY"), ("Bound_dZ", v "Bound_dZ")]
                  (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMPObjectIx")))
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
                                , (v "SBO_CLASS_RMPOBJECT", none)
                                , (v "twRMPObjectIx", none)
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

def call_RMPObject_Event_Name : Routine :=
  { name := "call_RMPObject_Event_Name", kind := .procedure,
    parameters := [input "twRMPObjectIx" .bigint, input "Name_wsRMPObjectId" (.varchar 48), output "bError" .int],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_NULL"] .int (some (int 0))
      , .declare ["SBO_CLASS_RMPOBJECT"] .int (some (int 73))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL"] .int (some (int 16))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMPObject_Event" [v "twRMPObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .update
                  (table "RMPObject" (some "o"))
                  []
                  [("Name_wsRMPObjectId", v "Name_wsRMPObjectId")]
                  (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMPObjectIx")))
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
                                , (v "SBO_CLASS_RMPOBJECT", none)
                                , (v "twRMPObjectIx", none)
                                , (v "SBO_CLASS_NULL", none)
                                , (int 0, none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL", none)
                                , (v "twEventIz", none)
                                , (fn "Format_Change" [fn "Format_Name" [v "Name_wsRMPObjectId"]], none)
                                , (text "{ }", none)
                                , (text "{ }", none) ])))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMPObject_Event_Owner : Routine :=
  { name := "call_RMPObject_Event_Owner", kind := .procedure,
    parameters := [input "twRMPObjectIx" .bigint, input "Owner_twRPersonaIx" .bigint, output "bError" .int],
    returns := none,
    body :=
      [ .update
          (table "RMPObject" (some "o"))
          []
          [("Owner_twRPersonaIx", v "Owner_twRPersonaIx")]
          (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMPObjectIx")))
      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ] }

def call_RMPObject_Event_RMPObject_Close : Routine :=
  { name := "call_RMPObject_Event_RMPObject_Close", kind := .procedure,
    parameters :=
      [ input "twRMPObjectIx" .bigint
      , input "twRMPObjectIx_Close" .bigint
      , output "bError" .int
      , input "bReparent" .tinyint_unsigned ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMPOBJECT"] .int (some (int 73))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_CLOSE"] .int (some (int 2))
      , .declare ["twEventIz"] .bigint none
      , .create_temporary "PObject" [column "ObjectHead_Self_twObjectIx" .bigint (not_null := true)]
      , .call "call_RMPObject_Event" [v "twRMPObjectIx", v "twEventIz", v "bError"]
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
                        , (v "SBO_CLASS_RMPOBJECT", none)
                        , (v "twRMPObjectIx", none)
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

def call_RMPObject_Event_RMPObject_Open : Routine :=
  { name := "call_RMPObject_Event_RMPObject_Open", kind := .procedure,
    parameters :=
      [ input "twRMPObjectIx" .bigint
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
      [ .declare ["SBO_CLASS_RMPOBJECT"] .int (some (int 73))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_OPEN"] .int (some (int 1))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMPObject_Event" [v "twRMPObjectIx", v "twEventIz", v "bError"]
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
                            [ [ v "SBO_CLASS_RMPOBJECT"
                              , v "twRMPObjectIx"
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
                                , (v "SBO_CLASS_RMPOBJECT", none)
                                , (v "twRMPObjectIx", none)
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

def call_RMPObject_Event_Resource : Routine :=
  { name := "call_RMPObject_Event_Resource", kind := .procedure,
    parameters :=
      [ input "twRMPObjectIx" .bigint
      , input "Resource_qwResource" .bigint
      , input "Resource_sName" (.varchar 48)
      , input "Resource_sReference" (.varchar 128)
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_NULL"] .int (some (int 0))
      , .declare ["SBO_CLASS_RMPOBJECT"] .int (some (int 73))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL"] .int (some (int 16))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMPObject_Event" [v "twRMPObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .update
                  (table "RMPObject" (some "o"))
                  []
                  [ ("Resource_qwResource", v "Resource_qwResource")
                  , ("Resource_sName", v "Resource_sName")
                  , ("Resource_sReference", v "Resource_sReference") ]
                  (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMPObjectIx")))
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
                                , (v "SBO_CLASS_RMPOBJECT", none)
                                , (v "twRMPObjectIx", none)
                                , (v "SBO_CLASS_NULL", none)
                                , (int 0, none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL", none)
                                , (v "twEventIz", none)
                                , ( fn
                                      "Format_Change"
                                      [ fn
                                          "Format_Resource"
                                          [ col "p" "Type_bSubtype"
                                          , v "Resource_qwResource"
                                          , v "Resource_sName"
                                          , v "Resource_sReference" ] ]
                                  , none)
                                , (text "{ }", none)
                                , (text "{ }", none) ]
                                (source := some (table "RMPObject" (some "p")))
                                (condition := some (eq (col "p" "ObjectHead_Self_twObjectIx") (v "twRMPObjectIx"))))))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMPObject_Event_Transform : Routine :=
  { name := "call_RMPObject_Event_Transform", kind := .procedure,
    parameters :=
      [ input "twRMPObjectIx" .bigint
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
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_NULL"] .int (some (int 0))
      , .declare ["SBO_CLASS_RMPOBJECT"] .int (some (int 73))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL"] .int (some (int 16))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMPObject_Event" [v "twRMPObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .update
                  (table "RMPObject" (some "o"))
                  []
                  [ ("Transform_Position_dX", v "Transform_Position_dX")
                  , ("Transform_Position_dY", v "Transform_Position_dY")
                  , ("Transform_Position_dZ", v "Transform_Position_dZ")
                  , ("Transform_Rotation_dX", v "Transform_Rotation_dX")
                  , ("Transform_Rotation_dY", v "Transform_Rotation_dY")
                  , ("Transform_Rotation_dZ", v "Transform_Rotation_dZ")
                  , ("Transform_Rotation_dW", v "Transform_Rotation_dW")
                  , ("Transform_Scale_dX", v "Transform_Scale_dX")
                  , ("Transform_Scale_dY", v "Transform_Scale_dY")
                  , ("Transform_Scale_dZ", v "Transform_Scale_dZ") ]
                  (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMPObjectIx")))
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
                                [ (text "TRANSFORM", none)
                                , (v "SBO_CLASS_RMPOBJECT", none)
                                , (v "twRMPObjectIx", none)
                                , (v "SBO_CLASS_NULL", none)
                                , (int 0, none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL", none)
                                , (v "twEventIz", none)
                                , ( fn
                                      "Format_Change"
                                      [ fn
                                          "CONCAT"
                                          [ fn
                                              "Format_Position"
                                              [ v "Transform_Position_dX"
                                              , v "Transform_Position_dY"
                                              , v "Transform_Position_dZ" ]
                                          , fn
                                              "Format_Rotation"
                                              [ v "Transform_Rotation_dX"
                                              , v "Transform_Rotation_dY"
                                              , v "Transform_Rotation_dZ"
                                              , v "Transform_Rotation_dW" ]
                                          , fn
                                              "Format_Scale"
                                              [v "Transform_Scale_dX", v "Transform_Scale_dY", v "Transform_Scale_dZ"] ] ]
                                  , none)
                                , (text "{ }", none)
                                , (text "{ }", none) ])))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMPObject_Event_Type : Routine :=
  { name := "call_RMPObject_Event_Type", kind := .procedure,
    parameters :=
      [ input "twRMPObjectIx" .bigint
      , input "Type_bType" .tinyint_unsigned
      , input "Type_bSubtype" .tinyint_unsigned
      , input "Type_bFiction" .tinyint_unsigned
      , input "Type_bMovable" .tinyint_unsigned
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_NULL"] .int (some (int 0))
      , .declare ["SBO_CLASS_RMPOBJECT"] .int (some (int 73))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL"] .int (some (int 16))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMPObject_Event" [v "twRMPObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .update
                  (table "RMPObject" (some "o"))
                  []
                  [ ("Type_bType", v "Type_bType")
                  , ("Type_bSubtype", v "Type_bSubtype")
                  , ("Type_bFiction", v "Type_bFiction")
                  , ("Type_bMovable", v "Type_bMovable") ]
                  (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMPObjectIx")))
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
                                , (v "SBO_CLASS_RMPOBJECT", none)
                                , (v "twRMPObjectIx", none)
                                , (v "SBO_CLASS_NULL", none)
                                , (int 0, none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL", none)
                                , (v "twEventIz", none)
                                , ( fn
                                      "Format_Change"
                                      [ fn
                                          "Format_Type_P"
                                          [v "Type_bType", v "Type_bSubtype", v "Type_bFiction", v "Type_bMovable"] ]
                                  , none)
                                , (text "{ }", none)
                                , (text "{ }", none) ])))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMPObject_Log : Routine :=
  { name := "call_RMPObject_Log", kind := .procedure,
    parameters :=
      [ input "bOp" .tinyint_unsigned
      , input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMPObjectIx" .bigint
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["dwIPAddress"] (.binary 4) (some (fn "IPstob" [v "sIPAddress"]))
      , .insert
          "RMPObjectLog"
          ["bOp", "dwIPAddress", "twRPersonaIx", "twRMPObjectIx"]
          (.rows [[v "bOp", v "dwIPAddress", v "twRPersonaIx", v "twRMPObjectIx"]])
      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ] }

def call_RMPObject_Select : Routine :=
  { name := "call_RMPObject_Select", kind := .procedure,
    parameters := [input "nResultSet" .int],
    returns := none,
    body :=
      [ .declare ["OBJECTHEAD_FLAG_SUBSCRIBE_PARTIAL"] .int (some (int 16))
      , .declare ["OBJECTHEAD_FLAG_SUBSCRIBE_FULL"] .int (some (int 32))
      , .select
          (plain
            (select
              [ ( fn
                    "Json_RMPObject"
                    [ col "x" "ObjectHead_Self_twObjectIx"
                    , fn
                        "IF"
                        [ eq (v "nResultSet") (int 0)
                        , v "OBJECTHEAD_FLAG_SUBSCRIBE_FULL"
                        , v "OBJECTHEAD_FLAG_SUBSCRIBE_PARTIAL" ] ]
                , some "Object") ]
              (source := some (table "Results" (some "x")))
              (condition := some (eq (col "x" "nResultSet") (v "nResultSet"))))) ] }

def call_RMPObject_Validate : Routine :=
  { name := "call_RMPObject_Validate", kind := .procedure,
    parameters :=
      [ input "twRPersonaIx" .bigint
      , input "twRMPObjectIx" .bigint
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
              (source := some (table "RMPObject" (some "o")))
              (condition := some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMPObjectIx")))))
          ["ObjectHead_Parent_wClass", "ObjectHead_Parent_twObjectIx"]
      , .set "nCount" (fn "ROW_COUNT" [])
      , .if_
          [ (le (v "twRPersonaIx") (int 0), [.call "call_Error" [int 1, text "twRPersonaIx is invalid", v "nError"]])
          , ( le (v "twRMPObjectIx") (int 0)
            , [.call "call_Error" [int 2, text "twRMPObjectIx is invalid", v "nError"]])
          , (ne (v "nCount") (int 1), [.call "call_Error" [int 3, text "twRMPObjectIx is unknown", v "nError"]])
          , (eq (v "bAdmin") (int 0), [.call "call_Error" [int 4, text "Invalid rights", v "nError"]]) ]
          [] ] }

def call_RMPObject_Validate_Bound : Routine :=
  { name := "call_RMPObject_Validate_Bound", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMPObjectIx" .bigint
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

def call_RMPObject_Validate_Name : Routine :=
  { name := "call_RMPObject_Validate_Name", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMPObjectIx" .bigint
      , input "Name_wsRMPObjectId" (.varchar 48)
      , both "nError" .int ],
    returns := none,
    body :=
      [ .if_
          [ ( is_null (v "Name_wsRMPObjectId")
            , [.call "call_Error" [int 21, text "Name_wsRMPObjectId is NULL", v "nError"]]) ]
          [] ] }

def call_RMPObject_Validate_Owner : Routine :=
  { name := "call_RMPObject_Validate_Owner", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMPObjectIx" .bigint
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

def call_RMPObject_Validate_Resource : Routine :=
  { name := "call_RMPObject_Validate_Resource", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMPObjectIx" .bigint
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

def call_RMPObject_Validate_Transform : Routine :=
  { name := "call_RMPObject_Validate_Transform", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMPObjectIx" .bigint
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

def call_RMPObject_Validate_Type : Routine :=
  { name := "call_RMPObject_Validate_Type", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMPObjectIx" .bigint
      , input "Type_bType" .tinyint_unsigned
      , input "Type_bSubtype" .tinyint_unsigned
      , input "Type_bFiction" .tinyint_unsigned
      , input "Type_bMovable" .tinyint_unsigned
      , both "nError" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["SBO_CLASS_RMPOBJECT"] .int (some (int 73))
      , .declare ["MVO_RMTOBJECT_TYPE_PARCEL"] .int (some (int 11))
      , .declare ["Parent_bType"] .tinyint_unsigned none
      , .declare ["Parent_bSubtype"] .tinyint_unsigned none
      , .declare ["Self_bType"] .tinyint_unsigned none
      , .declare ["Self_bSubtype"] .tinyint_unsigned none
      , .if_
          [ ( eq (v "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMTOBJECT")
            , [ .select_into
                  (plain
                    (select
                      [(col "o" "Type_bType", none)]
                      (source := some (table "RMTObject" (some "o")))
                      (condition :=
                          some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "ObjectHead_Parent_twObjectIx")))))
                  ["Parent_bType"] ])
          , ( eq (v "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMPOBJECT")
            , [ .select_into
                  (plain
                    (select
                      [(col "o" "Type_bType", none), (col "o" "Type_bSubtype", none)]
                      (source := some (table "RMPObject" (some "o")))
                      (condition :=
                          some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "ObjectHead_Parent_twObjectIx")))))
                  ["Parent_bType", "Parent_bSubtype"] ]) ]
          []
      , .if_
          [ ( gt (v "twRMPObjectIx") (int 0)
            , [ .select_into
                  (plain
                    (select
                      [(col "o" "Type_bType", none), (col "o" "Type_bSubtype", none)]
                      (source := some (table "RMPObject" (some "o")))
                      (condition := some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMPObjectIx")))))
                  ["Self_bType", "Self_bSubtype"] ]) ]
          []
      , .if_ [(is_null (v "Type_bType"), [.call "call_Error" [int 21, text "Type_bType is NULL", v "nError"]])] []
      , .if_
          [ (is_null (v "Type_bSubtype"), [.call "call_Error" [int 21, text "Type_bSubtype is NULL", v "nError"]])
          , ( and_
                (gt (v "twRMPObjectIx") (int 0))
                (ne (eq (v "Type_bSubtype") (int 255)) (eq (v "Self_bSubtype") (int 255)))
            , [.call "call_Error" [int 21, text "Type_bSubtype can't change to or from 255", v "nError"]]) ]
          []
      , .if_
          [ (is_null (v "Type_bFiction"), [.call "call_Error" [int 21, text "Type_bFiction is NULL", v "nError"]])
          , ( not_ (between (v "Type_bFiction") (int 0) (int 1))
            , [.call "call_Error" [int 21, text "Type_bFiction is invalid", v "nError"]]) ]
          []
      , .if_
          [ (is_null (v "Type_bMovable"), [.call "call_Error" [int 21, text "Type_bMovable is NULL", v "nError"]])
          , ( not_ (between (v "Type_bMovable") (int 0) (int 1))
            , [.call "call_Error" [int 21, text "Type_bMovable is invalid", v "nError"]]) ]
          []
      , .if_
          [ ( and_
                (eq (v "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMTOBJECT"))
                (ne (v "Parent_bType") (v "MVO_RMTOBJECT_TYPE_PARCEL"))
            , [ .call
                  "call_Error"
                  [ int 21
                  , text "Parent's Type_bType must be equal to PARCEL when its parent's class is RMTOBJECT"
                  , v "nError" ] ]) ]
          [] ] }

def get_RMPObject_Update : Routine :=
  { name := "get_RMPObject_Update", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMPObjectIx" .bigint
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
      , .set "twRMPObjectIx" (fn "IFNULL" [v "twRMPObjectIx", int 0])
      , .if_ [(lt (v "twRPersonaIx") (int 0), [.call "call_Error" [int 1, text "Session is invalid", v "nError"]])] []
      , .if_
          [(le (v "twRMPObjectIx") (int 0), [.call "call_Error" [int 2, text "PObject is invalid", v "nError"]])]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .insert
                  "Results"
                  []
                  (.query
                    (plain
                      (select
                        [(int 0, none), (col "p" "ObjectHead_Self_twObjectIx", none)]
                        (source := some (table "RMPObject" (some "p")))
                        (condition := some (eq (col "p" "ObjectHead_Self_twObjectIx") (v "twRMPObjectIx"))))))
              , .if_
                  [ ( eq (fn "ROW_COUNT" []) (int 1)
                    , [ .insert
                          "Results"
                          []
                          (.query
                            (plain
                              (select
                                [(int 1, none), (col "x" "ObjectHead_Self_twObjectIx", none)]
                                (source := some (table "RMPObject" (some "p")))
                                (joins :=
                                    [ ( table "RMPObject" (some "x")
                                      , and_
                                          (eq (col "x" "ObjectHead_Parent_wClass") (col "p" "ObjectHead_Self_wClass"))
                                          (eq
                                            (col "x" "ObjectHead_Parent_twObjectIx")
                                            (col "p" "ObjectHead_Self_twObjectIx"))) ])
                                (condition := some (eq (col "p" "ObjectHead_Self_twObjectIx") (v "twRMPObjectIx")))
                                (order := [(col "x" "ObjectHead_Self_twObjectIx", false)]))))
                      , .call "call_RMPObject_Select" [int 0]
                      , .call "call_RMPObject_Select" [int 1]
                      , .set "bCommit" (int 1) ]) ]
                  [.call "call_Error" [int 3, text "PObject does not exist", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 0)
            , [ .select
                  (plain (select [(v "dwError", none), (v "sError", none)] (source := some (table "Error" none)))) ]) ]
          []
      , .drop_temporary "Error"
      , .drop_temporary "Results"
      , .set "nResult" (sub (sub (v "bCommit") (int 1)) (v "nError")) ] }

def set_RMPObject_Bound : Routine :=
  { name := "set_RMPObject_Bound", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMPObjectIx" .bigint
      , input "Bound_dX" .double
      , input "Bound_dY" .double
      , input "Bound_dZ" .double
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMPOBJECT_OP_BOUND"] .int (some (int 8))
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
      , .set "twRMPObjectIx" (fn "IFNULL" [v "twRMPObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMPObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMPObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMPObject_Validate_Bound"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMPObjectIx"
                  , v "Bound_dX"
                  , v "Bound_dY"
                  , v "Bound_dZ"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMPObject_Event_Bound"
                  [v "twRMPObjectIx", v "Bound_dX", v "Bound_dY", v "Bound_dZ", v "bError"]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMPObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMPObject_Log"
                  [v "RMPOBJECT_OP_BOUND", v "sIPAddress", v "twRPersonaIx", v "twRMPObjectIx", v "bError"]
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

def set_RMPObject_Name : Routine :=
  { name := "set_RMPObject_Name", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMPObjectIx" .bigint
      , input "Name_wsRMPObjectId" (.varchar 48)
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMPOBJECT_OP_NAME"] .int (some (int 1))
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
      , .set "twRMPObjectIx" (fn "IFNULL" [v "twRMPObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMPObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMPObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMPObject_Validate_Name"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMPObjectIx"
                  , v "Name_wsRMPObjectId"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call "call_RMPObject_Event_Name" [v "twRMPObjectIx", v "Name_wsRMPObjectId", v "bError"]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMPObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMPObject_Log"
                  [v "RMPOBJECT_OP_NAME", v "sIPAddress", v "twRPersonaIx", v "twRMPObjectIx", v "bError"]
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

def set_RMPObject_Owner : Routine :=
  { name := "set_RMPObject_Owner", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMPObjectIx" .bigint
      , input "Owner_twRPersonaIx" .bigint
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMPOBJECT_OP_OWNER"] .int (some (int 3))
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
      , .set "twRMPObjectIx" (fn "IFNULL" [v "twRMPObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMPObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMPObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMPObject_Validate_Owner"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMPObjectIx"
                  , v "Owner_twRPersonaIx"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call "call_RMPObject_Event_Owner" [v "twRMPObjectIx", v "Owner_twRPersonaIx", v "bError"]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMPObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMPObject_Log"
                  [v "RMPOBJECT_OP_OWNER", v "sIPAddress", v "twRPersonaIx", v "twRMPObjectIx", v "bError"]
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

def set_RMPObject_Parent : Routine :=
  { name := "set_RMPObject_Parent", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMPObjectIx" .bigint
      , input "wClass" .smallint
      , input "twObjectIx" .bigint
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMROOT"] .int (some (int 70))
      , .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["SBO_CLASS_RMPOBJECT"] .int (some (int 73))
      , .declare ["RMPOBJECT_OP_PARENT"] .int (some (int 18))
      , .declare ["nError"] .int (some (int 0))
      , .declare ["bCommit"] .int (some (int 0))
      , .declare ["bError"] .int none
      , .declare ["ObjectHead_Parent_wClass"] .smallint none
      , .declare ["ObjectHead_Parent_twObjectIx"] .bigint none
      , .declare ["nCount"] .int none
      , .declare ["nLock"] .int none
      , .declare ["Name_wsRMPObjectId"] (.varchar 48) none
      , .declare ["Type_bType"] .tinyint_unsigned none
      , .declare ["Type_bSubtype"] .tinyint_unsigned none
      , .declare ["Type_bFiction"] .tinyint_unsigned none
      , .declare ["Type_bMovable"] .tinyint_unsigned none
      , .declare ["Owner_twRPersonaIx"] .bigint none
      , .declare ["Resource_qwResource"] .bigint none
      , .declare ["Resource_sName"] (.varchar 48) none
      , .declare ["Resource_sReference"] (.varchar 128) none
      , .declare ["Transform_Position_dX"] .double none
      , .declare ["Transform_Position_dY"] .double none
      , .declare ["Transform_Position_dZ"] .double none
      , .declare ["Transform_Rotation_dX"] .double none
      , .declare ["Transform_Rotation_dY"] .double none
      , .declare ["Transform_Rotation_dZ"] .double none
      , .declare ["Transform_Rotation_dW"] .double none
      , .declare ["Transform_Scale_dX"] .double none
      , .declare ["Transform_Scale_dY"] .double none
      , .declare ["Transform_Scale_dZ"] .double none
      , .declare ["Bound_dX"] .double none
      , .declare ["Bound_dY"] .double none
      , .declare ["Bound_dZ"] .double none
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
      , .set "twRMPObjectIx" (fn "IFNULL" [v "twRMPObjectIx", int 0])
      , .set "nLock" (fn "GET_LOCK" [text "parent", int 10])
      , .start_transaction
      , .call
          "call_RMPObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMPObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .if_
                  [ ( and_
                        (eq (v "wClass") (v "ObjectHead_Parent_wClass"))
                        (eq (v "twObjectIx") (v "ObjectHead_Parent_twObjectIx"))
                    , [ .call
                          "call_Error"
                          [int 99, text "The new parent is the same as the current parent", v "nError"] ])
                  , ( eq (v "wClass") (v "SBO_CLASS_RMROOT")
                    , [ .if_
                          [ ( not_
                                (exists_
                                  (plain
                                    (select
                                      [(int 1, none)]
                                      (source := some (table "RMRoot" none))
                                      (condition := some (eq (v "ObjectHead_Self_twObjectIx") (v "twObjectIx"))))))
                            , [.call "call_Error" [int 99, text "twObjectIx is invalid", v "nError"]]) ]
                          [] ])
                  , ( eq (v "wClass") (v "SBO_CLASS_RMTOBJECT")
                    , [ .if_
                          [ ( not_
                                (exists_
                                  (plain
                                    (select
                                      [(int 1, none)]
                                      (source := some (table "RMTObject" none))
                                      (condition := some (eq (v "ObjectHead_Self_twObjectIx") (v "twObjectIx"))))))
                            , [.call "call_Error" [int 99, text "twObjectIx is invalid", v "nError"]]) ]
                          [] ])
                  , ( eq (v "wClass") (v "SBO_CLASS_RMPOBJECT")
                    , [ .if_
                          [ ( not_
                                (exists_
                                  (plain
                                    (select
                                      [(int 1, none)]
                                      (source := some (table "RMPObject" none))
                                      (condition := some (eq (v "ObjectHead_Self_twObjectIx") (v "twObjectIx"))))))
                            , [.call "call_Error" [int 99, text "twObjectIx is invalid", v "nError"]]) ]
                          [] ]) ]
                  [.call "call_Error" [int 99, text "wClass is invalid", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .select_into
                  (plain
                    (select
                      [ (col "o" "Name_wsRMPObjectId", none)
                      , (col "o" "Type_bType", none)
                      , (col "o" "Type_bSubtype", none)
                      , (col "o" "Type_bFiction", none)
                      , (col "o" "Type_bMovable", none)
                      , (col "o" "Owner_twRPersonaIx", none)
                      , (col "o" "Resource_qwResource", none)
                      , (col "o" "Resource_sName", none)
                      , (col "o" "Resource_sReference", none)
                      , (col "o" "Transform_Position_dX", none)
                      , (col "o" "Transform_Position_dY", none)
                      , (col "o" "Transform_Position_dZ", none)
                      , (col "o" "Transform_Rotation_dX", none)
                      , (col "o" "Transform_Rotation_dY", none)
                      , (col "o" "Transform_Rotation_dZ", none)
                      , (col "o" "Transform_Rotation_dW", none)
                      , (col "o" "Transform_Scale_dX", none)
                      , (col "o" "Transform_Scale_dY", none)
                      , (col "o" "Transform_Scale_dZ", none)
                      , (col "o" "Bound_dX", none)
                      , (col "o" "Bound_dY", none)
                      , (col "o" "Bound_dZ", none) ]
                      (source := some (table "RMPObject" (some "o")))
                      (condition := some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMPObjectIx")))))
                  [ "Name_wsRMPObjectId"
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
              , .call
                  "call_RMPObject_Validate_Type"
                  [ v "wClass"
                  , v "twObjectIx"
                  , v "twRMPObjectIx"
                  , v "Type_bType"
                  , v "Type_bSubtype"
                  , v "Type_bFiction"
                  , v "Type_bMovable"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .if_
                  [ ( eq (v "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMROOT")
                    , [ .call
                          "call_RMRoot_Event_RMPObject_Close"
                          [v "ObjectHead_Parent_twObjectIx", v "twRMPObjectIx", v "bError", int 1] ])
                  , ( eq (v "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMTOBJECT")
                    , [ .call
                          "call_RMTObject_Event_RMPObject_Close"
                          [v "ObjectHead_Parent_twObjectIx", v "twRMPObjectIx", v "bError", int 1] ])
                  , ( eq (v "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMPOBJECT")
                    , [ .call
                          "call_RMPObject_Event_RMPObject_Close"
                          [v "ObjectHead_Parent_twObjectIx", v "twRMPObjectIx", v "bError", int 1] ]) ]
                  [.call "call_Error" [int 99, text "Internal error", v "nError"]]
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .update
                          (table "RMPObject" (some "o"))
                          []
                          [("ObjectHead_Parent_wClass", v "wClass"), ("ObjectHead_Parent_twObjectIx", v "twObjectIx")]
                          (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMPObjectIx")))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1])
                      , .if_
                          [ ( eq (v "bError") (int 0)
                            , [ .if_
                                  [ ( eq (v "wClass") (v "SBO_CLASS_RMROOT")
                                    , [ .call
                                          "call_RMRoot_Event_RMPObject_Open"
                                          [ v "twObjectIx"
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
                                          , v "twRMPObjectIx"
                                          , v "bError"
                                          , int 1 ] ])
                                  , ( eq (v "wClass") (v "SBO_CLASS_RMTOBJECT")
                                    , [ .call
                                          "call_RMTObject_Event_RMPObject_Open"
                                          [ v "twObjectIx"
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
                                          , v "twRMPObjectIx"
                                          , v "bError"
                                          , int 1 ] ])
                                  , ( eq (v "wClass") (v "SBO_CLASS_RMPOBJECT")
                                    , [ .call
                                          "call_RMPObject_Event_RMPObject_Open"
                                          [ v "twObjectIx"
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
                                          , v "twRMPObjectIx"
                                          , v "bError"
                                          , int 1 ] ]) ]
                                  [.call "call_Error" [int 99, text "Internal error", v "nError"]]
                              , .if_
                                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                                  [.call "call_Error" [neg (int 3), text "Failed to update new parent"]] ]) ]
                          [.call "call_Error" [neg (int 2), text "Failed to update RMPObject"]] ]) ]
                  [.call "call_Error" [neg (int 1), text "Failed to update old parent"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMPObject_Log"
                  [v "RMPOBJECT_OP_PARENT", v "sIPAddress", v "twRPersonaIx", v "twRMPObjectIx", v "bError"]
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
      , .set "nLock" (fn "RELEASE_LOCK" [text "parent"])
      , .drop_temporary "Error"
      , .drop_temporary "Event"
      , .set "nResult" (sub (sub (v "bCommit") (int 1)) (v "nError")) ] }

def set_RMPObject_RMPObject_Close : Routine :=
  { name := "set_RMPObject_RMPObject_Close", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMPObjectIx" .bigint
      , input "twRMPObjectIx_Close" .bigint
      , input "bDeleteAll" .tinyint_unsigned
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMPOBJECT"] .int (some (int 73))
      , .declare ["RMPOBJECT_OP_RMPOBJECT_CLOSE"] .int (some (int 17))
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
      , .set "twRMPObjectIx" (fn "IFNULL" [v "twRMPObjectIx", int 0])
      , .set "twRMPObjectIx_Close" (fn "IFNULL" [v "twRMPObjectIx_Close", int 0])
      , .set "bDeleteAll" (fn "IFNULL" [v "bDeleteAll", int 0])
      , .start_transaction
      , .call
          "call_RMPObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMPObjectIx"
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
                  "call_RMPObject_Event_RMPObject_Close"
                  [v "twRMPObjectIx", v "twRMPObjectIx_Close", v "bError", int 0]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to delete RMPObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMPObject_Log"
                  [v "RMPOBJECT_OP_RMPOBJECT_CLOSE", v "sIPAddress", v "twRPersonaIx", v "twRMPObjectIx", v "bError"]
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

def set_RMPObject_RMPObject_Open : Routine :=
  { name := "set_RMPObject_RMPObject_Open", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMPObjectIx" .bigint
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
      [ .declare ["SBO_CLASS_RMPOBJECT"] .int (some (int 73))
      , .declare ["RMPOBJECT_OP_RMPOBJECT_OPEN"] .int (some (int 16))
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
      , .set "twRMPObjectIx" (fn "IFNULL" [v "twRMPObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMPObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMPObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMPObject_Validate_Name"
                  [v "SBO_CLASS_RMPOBJECT", v "twRMPObjectIx", int 0, v "Name_wsRMPObjectId", v "nError"]
              , .call
                  "call_RMPObject_Validate_Type"
                  [ v "SBO_CLASS_RMPOBJECT"
                  , v "twRMPObjectIx"
                  , int 0
                  , v "Type_bType"
                  , v "Type_bSubtype"
                  , v "Type_bFiction"
                  , v "Type_bMovable"
                  , v "nError" ]
              , .call
                  "call_RMPObject_Validate_Owner"
                  [v "SBO_CLASS_RMPOBJECT", v "twRMPObjectIx", int 0, v "Owner_twRPersonaIx", v "nError"]
              , .call
                  "call_RMPObject_Validate_Resource"
                  [ v "SBO_CLASS_RMPOBJECT"
                  , v "twRMPObjectIx"
                  , int 0
                  , v "Resource_qwResource"
                  , v "Resource_sName"
                  , v "Resource_sReference"
                  , v "nError" ]
              , .call
                  "call_RMPObject_Validate_Transform"
                  [ v "SBO_CLASS_RMPOBJECT"
                  , v "twRMPObjectIx"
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
                  [ v "SBO_CLASS_RMPOBJECT"
                  , v "twRMPObjectIx"
                  , int 0
                  , v "Bound_dX"
                  , v "Bound_dY"
                  , v "Bound_dZ"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMPObject_Event_RMPObject_Open"
                  [ v "twRMPObjectIx"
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
                  "call_RMPObject_Log"
                  [v "RMPOBJECT_OP_RMPOBJECT_OPEN", v "sIPAddress", v "twRPersonaIx", v "twRMPObjectIx", v "bError"]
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

def set_RMPObject_Resource : Routine :=
  { name := "set_RMPObject_Resource", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMPObjectIx" .bigint
      , input "Resource_qwResource" .bigint
      , input "Resource_sName" (.varchar 48)
      , input "Resource_sReference" (.varchar 128)
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMPOBJECT_OP_RESOURCE"] .int (some (int 4))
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
      , .set "twRMPObjectIx" (fn "IFNULL" [v "twRMPObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMPObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMPObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMPObject_Validate_Resource"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMPObjectIx"
                  , v "Resource_qwResource"
                  , v "Resource_sName"
                  , v "Resource_sReference"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMPObject_Event_Resource"
                  [ v "twRMPObjectIx"
                  , v "Resource_qwResource"
                  , v "Resource_sName"
                  , v "Resource_sReference"
                  , v "bError" ]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMPObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMPObject_Log"
                  [v "RMPOBJECT_OP_RESOURCE", v "sIPAddress", v "twRPersonaIx", v "twRMPObjectIx", v "bError"]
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

def set_RMPObject_Transform : Routine :=
  { name := "set_RMPObject_Transform", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMPObjectIx" .bigint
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
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMPOBJECT_OP_TRANSFORM"] .int (some (int 5))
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
      , .set "twRMPObjectIx" (fn "IFNULL" [v "twRMPObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMPObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMPObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMPObject_Validate_Transform"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMPObjectIx"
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
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMPObject_Event_Transform"
                  [ v "twRMPObjectIx"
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
                  , v "bError" ]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMPObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMPObject_Log"
                  [v "RMPOBJECT_OP_TRANSFORM", v "sIPAddress", v "twRPersonaIx", v "twRMPObjectIx", v "bError"]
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

def set_RMPObject_Type : Routine :=
  { name := "set_RMPObject_Type", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMPObjectIx" .bigint
      , input "Type_bType" .tinyint_unsigned
      , input "Type_bSubtype" .tinyint_unsigned
      , input "Type_bFiction" .tinyint_unsigned
      , input "Type_bMovable" .tinyint_unsigned
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMPOBJECT_OP_TYPE"] .int (some (int 2))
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
      , .set "twRMPObjectIx" (fn "IFNULL" [v "twRMPObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMPObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMPObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMPObject_Validate_Type"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMPObjectIx"
                  , v "Type_bType"
                  , v "Type_bSubtype"
                  , v "Type_bFiction"
                  , v "Type_bMovable"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMPObject_Event_Type"
                  [ v "twRMPObjectIx"
                  , v "Type_bType"
                  , v "Type_bSubtype"
                  , v "Type_bFiction"
                  , v "Type_bMovable"
                  , v "bError" ]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMPObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMPObject_Log"
                  [v "RMPOBJECT_OP_TYPE", v "sIPAddress", v "twRPersonaIx", v "twRMPObjectIx", v "bError"]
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

def physical_routines : List Routine :=
  [ call_RMPObject_Delete_Descendants
  , call_RMPObject_Event
  , call_RMPObject_Event_Bound
  , call_RMPObject_Event_Name
  , call_RMPObject_Event_Owner
  , call_RMPObject_Event_RMPObject_Close
  , call_RMPObject_Event_RMPObject_Open
  , call_RMPObject_Event_Resource
  , call_RMPObject_Event_Transform
  , call_RMPObject_Event_Type
  , call_RMPObject_Log
  , call_RMPObject_Select
  , call_RMPObject_Validate
  , call_RMPObject_Validate_Bound
  , call_RMPObject_Validate_Name
  , call_RMPObject_Validate_Owner
  , call_RMPObject_Validate_Resource
  , call_RMPObject_Validate_Transform
  , call_RMPObject_Validate_Type
  , get_RMPObject_Update
  , set_RMPObject_Bound
  , set_RMPObject_Name
  , set_RMPObject_Owner
  , set_RMPObject_Parent
  , set_RMPObject_RMPObject_Close
  , set_RMPObject_RMPObject_Open
  , set_RMPObject_Resource
  , set_RMPObject_Transform
  , set_RMPObject_Type ]

end SpatialFabric.Stock
