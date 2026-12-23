/-
 * StockTerrestrial.lean
 *
 * This source file is part of the V-Sekai fork of FoundationDB.
 *
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 *
 * Transcribed from MetaversalCorp/MSF_Map_Db at commit 8fd13614cf66a068da11f2593d7a855050b74df7,
 * Copyright 2025 Metaversal Corporation, licensed under the Apache License, Version 2.0. The SQL files
 * transcribed:
 * MySQL/Procedures/RMTObject/call_RMTObject_Delete_Descendants.sql,
 * MySQL/Procedures/RMTObject/call_RMTObject_Event.sql, MySQL/Procedures/RMTObject/call_RMTObject_Event_Bound.sql,
 * MySQL/Procedures/RMTObject/call_RMTObject_Event_Name.sql,
 * MySQL/Procedures/RMTObject/call_RMTObject_Event_Owner.sql,
 * MySQL/Procedures/RMTObject/call_RMTObject_Event_Properties.sql,
 * MySQL/Procedures/RMTObject/call_RMTObject_Event_RMPObject_Close.sql,
 * MySQL/Procedures/RMTObject/call_RMTObject_Event_RMPObject_Open.sql,
 * MySQL/Procedures/RMTObject/call_RMTObject_Event_RMTObject_Close.sql,
 * MySQL/Procedures/RMTObject/call_RMTObject_Event_RMTObject_Open.sql,
 * MySQL/Procedures/RMTObject/call_RMTObject_Event_Resource.sql,
 * MySQL/Procedures/RMTObject/call_RMTObject_Event_Transform.sql,
 * MySQL/Procedures/RMTObject/call_RMTObject_Event_Type.sql, MySQL/Procedures/RMTObject/call_RMTObject_Log.sql,
 * MySQL/Procedures/RMTObject/call_RMTObject_Select.sql, MySQL/Procedures/RMTObject/call_RMTObject_Validate.sql,
 * MySQL/Procedures/RMTObject/call_RMTObject_Validate_Bound.sql,
 * MySQL/Procedures/RMTObject/call_RMTObject_Validate_Coord_Car.sql,
 * MySQL/Procedures/RMTObject/call_RMTObject_Validate_Coord_Cyl.sql,
 * MySQL/Procedures/RMTObject/call_RMTObject_Validate_Coord_Geo.sql,
 * MySQL/Procedures/RMTObject/call_RMTObject_Validate_Coord_Nul.sql,
 * MySQL/Procedures/RMTObject/call_RMTObject_Validate_Name.sql,
 * MySQL/Procedures/RMTObject/call_RMTObject_Validate_Owner.sql,
 * MySQL/Procedures/RMTObject/call_RMTObject_Validate_Properties.sql,
 * MySQL/Procedures/RMTObject/call_RMTObject_Validate_Resource.sql,
 * MySQL/Procedures/RMTObject/call_RMTObject_Validate_Type.sql,
 * MySQL/Procedures/RMTObject/get_RMTObject_Update.sql, MySQL/Procedures/RMTObject/search_RMTObject.sql,
 * MySQL/Procedures/RMTObject/set_RMTObject_Bound.sql, MySQL/Procedures/RMTObject/set_RMTObject_Name.sql,
 * MySQL/Procedures/RMTObject/set_RMTObject_Owner.sql, MySQL/Procedures/RMTObject/set_RMTObject_Properties.sql,
 * MySQL/Procedures/RMTObject/set_RMTObject_RMPObject_Close.sql,
 * MySQL/Procedures/RMTObject/set_RMTObject_RMPObject_Open.sql,
 * MySQL/Procedures/RMTObject/set_RMTObject_RMTObject_Close.sql,
 * MySQL/Procedures/RMTObject/set_RMTObject_RMTObject_Open.sql,
 * MySQL/Procedures/RMTObject/set_RMTObject_Resource.sql, MySQL/Procedures/RMTObject/set_RMTObject_Transform.sql,
 * MySQL/Procedures/RMTObject/set_RMTObject_Type.sql.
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
# The stock procedures of `RMTObject`.

Each stock routine the service's actions reach, as a value of the syntax of `StockSql`: the same name,
the same parameters, and the same statements in the same order. Nothing is repaired: a call with too few
arguments, two cells read in exchanged order, a variable left NULL and then tested, are all here as the
stock text has them. Comments and layout are not carried over.

The text below was written by a reader of the SQL, kept outside this tree, that stops at any construct it
does not know. It is not to be edited by hand: a change here is a change to what stock is said to do.
-/
namespace SpatialFabric.Stock

set_option maxRecDepth 4096

def call_RMTObject_Delete_Descendants : Routine :=
  { name := "call_RMTObject_Delete_Descendants", kind := .procedure,
    parameters := [input "twRMTObjectIx" .bigint, output "bError" .int],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["nCount"] .int none
      , .if_
          [ ( is_null (v "twRMTObjectIx")
            , [ .insert
                  "TObject"
                  ["ObjectHead_Self_twObjectIx"]
                  (.query
                    (recursive
                      "Tree"
                      (select
                        [(col "oa" "ObjectHead_Self_twObjectIx", none)]
                        (source := some (table "CObject" (some "p")))
                        (joins :=
                            [ ( table "RMTObject" (some "oa")
                              , and_
                                  (eq (col "oa" "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMCOBJECT"))
                                  (eq
                                    (col "oa" "ObjectHead_Parent_twObjectIx")
                                    (col "p" "ObjectHead_Self_twObjectIx"))) ]))
                      (select
                        [(col "ob" "ObjectHead_Self_twObjectIx", none)]
                        (source := some (table "Tree" (some "t")))
                        (joins :=
                            [ ( table "RMTObject" (some "ob")
                              , and_
                                  (eq (col "ob" "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMTOBJECT"))
                                  (eq
                                    (col "ob" "ObjectHead_Parent_twObjectIx")
                                    (col "t" "ObjectHead_Self_twObjectIx"))) ]))
                      (select [(v "ObjectHead_Self_twObjectIx", none)] (source := some (table "Tree" none)))))
              , .set "bError" (int 0)
              , .set "nCount" (int 0) ]) ]
          [ .insert
              "TObject"
              ["ObjectHead_Self_twObjectIx"]
              (.query
                (recursive
                  "Tree"
                  (select
                    [(col "oa" "ObjectHead_Self_twObjectIx", none)]
                    (source := some (table "RMTObject" (some "oa")))
                    (condition :=
                        some
                          (and_
                            (eq (col "oa" "ObjectHead_Self_wClass") (v "SBO_CLASS_RMTOBJECT"))
                            (eq (col "oa" "ObjectHead_Self_twObjectIx") (v "twRMTObjectIx")))))
                  (select
                    [(col "ob" "ObjectHead_Self_twObjectIx", none)]
                    (source := some (table "Tree" (some "t")))
                    (joins :=
                        [ ( table "RMTObject" (some "ob")
                          , and_
                              (eq (col "ob" "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMTOBJECT"))
                              (eq (col "ob" "ObjectHead_Parent_twObjectIx") (col "t" "ObjectHead_Self_twObjectIx"))) ]))
                  (select [(v "ObjectHead_Self_twObjectIx", none)] (source := some (table "Tree" none)))))
          , .set "bError" (int 0)
          , .set "nCount" (int 1) ]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .delete
                  (some "m")
                  (table "TObject" (some "p"))
                  [ ( table "RMTMatrix" (some "m")
                    , or_
                        (eq (col "m" "bnMatrix") (col "p" "ObjectHead_Self_twObjectIx"))
                        (eq (col "m" "bnMatrix") (sub (int 0) (col "p" "ObjectHead_Self_twObjectIx")))) ]
                  none
              , .set "bError" (fn "IF" [ge (fn "ROW_COUNT" []) (v "nCount"), int 0, int 1])
              , .if_
                  [ ( eq (v "bError") (int 0)
                    , [ .delete
                          (some "s")
                          (table "TObject" (some "p"))
                          [ ( table "RMTSubsurface" (some "s")
                            , eq (col "s" "twRMTObjectIx") (col "p" "ObjectHead_Self_twObjectIx")) ]
                          none
                      , .set "bError" (fn "IF" [ge (fn "ROW_COUNT" []) (v "nCount"), int 0, int 1])
                      , .if_
                          [ ( eq (v "bError") (int 0)
                            , [ .delete
                                  (some "o")
                                  (table "TObject" (some "p"))
                                  [ ( table "RMTObject" (some "o")
                                    , eq
                                        (col "o" "ObjectHead_Self_twObjectIx")
                                        (col "p" "ObjectHead_Self_twObjectIx")) ]
                                  none
                              , .set "bError" (fn "IF" [ge (fn "ROW_COUNT" []) (v "nCount"), int 0, int 1]) ]) ]
                          [] ]) ]
                  [] ]) ]
          [] ] }

def call_RMTObject_Event : Routine :=
  { name := "call_RMTObject_Event", kind := .procedure,
    parameters := [input "twRMTObjectIx" .bigint, output "twEventIz" .bigint, output "bError" .int],
    returns := none,
    body :=
      [ .select_into
          (plain
            (select
              [(v "ObjectHead_twEventIz", none)]
              (source := some (table "RMTObject" none))
              (condition := some (eq (v "ObjectHead_Self_twObjectIx") (v "twRMTObjectIx")))))
          ["twEventIz"]
      , .update
          (table "RMTObject" none)
          []
          [("ObjectHead_twEventIz", add (v "ObjectHead_twEventIz") (int 1))]
          (some (eq (v "ObjectHead_Self_twObjectIx") (v "twRMTObjectIx")))
      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ] }

def call_RMTObject_Event_Bound : Routine :=
  { name := "call_RMTObject_Event_Bound", kind := .procedure,
    parameters :=
      [ input "twRMTObjectIx" .bigint
      , input "Bound_dX" .double
      , input "Bound_dY" .double
      , input "Bound_dZ" .double
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_NULL"] .int (some (int 0))
      , .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL"] .int (some (int 16))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMTObject_Event" [v "twRMTObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .update
                  (table "RMTObject" (some "o"))
                  []
                  [("Bound_dX", v "Bound_dX"), ("Bound_dY", v "Bound_dY"), ("Bound_dZ", v "Bound_dZ")]
                  (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMTObjectIx")))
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
                                , (v "SBO_CLASS_RMTOBJECT", none)
                                , (v "twRMTObjectIx", none)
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

def call_RMTObject_Event_Name : Routine :=
  { name := "call_RMTObject_Event_Name", kind := .procedure,
    parameters := [input "twRMTObjectIx" .bigint, input "Name_wsRMTObjectId" (.varchar 48), output "bError" .int],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_NULL"] .int (some (int 0))
      , .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL"] .int (some (int 16))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMTObject_Event" [v "twRMTObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .update
                  (table "RMTObject" (some "o"))
                  []
                  [("Name_wsRMTObjectId", v "Name_wsRMTObjectId")]
                  (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMTObjectIx")))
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
                                , (v "SBO_CLASS_RMTOBJECT", none)
                                , (v "twRMTObjectIx", none)
                                , (v "SBO_CLASS_NULL", none)
                                , (int 0, none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL", none)
                                , (v "twEventIz", none)
                                , (fn "Format_Change" [fn "Format_Name" [v "Name_wsRMTObjectId"]], none)
                                , (text "{ }", none)
                                , (text "{ }", none) ])))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMTObject_Event_Owner : Routine :=
  { name := "call_RMTObject_Event_Owner", kind := .procedure,
    parameters := [input "twRMTObjectIx" .bigint, input "Owner_twRPersonaIx" .bigint, output "bError" .int],
    returns := none,
    body :=
      [ .update
          (table "RMTObject" (some "o"))
          []
          [("Owner_twRPersonaIx", v "Owner_twRPersonaIx")]
          (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMTObjectIx")))
      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ] }

def call_RMTObject_Event_Properties : Routine :=
  { name := "call_RMTObject_Event_Properties", kind := .procedure,
    parameters :=
      [ input "twRMTObjectIx" .bigint
      , input "Properties_bLockToGround" .tinyint_unsigned
      , input "Properties_bYouth" .tinyint_unsigned
      , input "Properties_bAdult" .tinyint_unsigned
      , input "Properties_bAvatar" .tinyint_unsigned
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_NULL"] .int (some (int 0))
      , .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL"] .int (some (int 16))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMTObject_Event" [v "twRMTObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .update
                  (table "RMTObject" (some "o"))
                  []
                  [ ("Properties_bLockToGround", v "Properties_bLockToGround")
                  , ("Properties_bYouth", v "Properties_bYouth")
                  , ("Properties_bAdult", v "Properties_bAdult")
                  , ("Properties_bAvatar", v "Properties_bAvatar") ]
                  (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMTObjectIx")))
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
                                , (v "SBO_CLASS_RMTOBJECT", none)
                                , (v "twRMTObjectIx", none)
                                , (v "SBO_CLASS_NULL", none)
                                , (int 0, none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL", none)
                                , (v "twEventIz", none)
                                , ( fn
                                      "Format_Change"
                                      [ fn
                                          "Format_Properties_T"
                                          [ v "Properties_bLockToGround"
                                          , v "Properties_bYouth"
                                          , v "Properties_bAdult"
                                          , v "Properties_bAvatar" ] ]
                                  , none)
                                , (text "{ }", none)
                                , (text "{ }", none) ])))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMTObject_Event_RMPObject_Close : Routine :=
  { name := "call_RMTObject_Event_RMPObject_Close", kind := .procedure,
    parameters :=
      [ input "twRMTObjectIx" .bigint
      , input "twRMPObjectIx_Close" .bigint
      , output "bError" .int
      , input "bReparent" .tinyint_unsigned ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["SBO_CLASS_RMPOBJECT"] .int (some (int 73))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_CLOSE"] .int (some (int 2))
      , .declare ["twEventIz"] .bigint none
      , .create_temporary "PObject" [column "ObjectHead_Self_twObjectIx" .bigint (not_null := true)]
      , .call "call_RMTObject_Event" [v "twRMTObjectIx", v "twEventIz", v "bError"]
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
                        , (v "SBO_CLASS_RMTOBJECT", none)
                        , (v "twRMTObjectIx", none)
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

def call_RMTObject_Event_RMPObject_Open : Routine :=
  { name := "call_RMTObject_Event_RMPObject_Open", kind := .procedure,
    parameters :=
      [ input "twRMTObjectIx" .bigint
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
      [ .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["SBO_CLASS_RMPOBJECT"] .int (some (int 73))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_OPEN"] .int (some (int 1))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMTObject_Event" [v "twRMTObjectIx", v "twEventIz", v "bError"]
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
                            [ [ v "SBO_CLASS_RMTOBJECT"
                              , v "twRMTObjectIx"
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
                                , (v "SBO_CLASS_RMTOBJECT", none)
                                , (v "twRMTObjectIx", none)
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

def call_RMTObject_Event_RMTObject_Close : Routine :=
  { name := "call_RMTObject_Event_RMTObject_Close", kind := .procedure,
    parameters := [input "twRMTObjectIx" .bigint, input "twRMTObjectIx_Close" .bigint, output "bError" .int],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_CLOSE"] .int (some (int 2))
      , .declare ["twEventIz"] .bigint none
      , .declare ["nCount"] .int (some (int 0))
      , .create_temporary "TObject" [column "ObjectHead_Self_twObjectIx" .bigint (not_null := true)]
      , .create_temporary "PObject" [column "ObjectHead_Self_twObjectIx" .bigint (not_null := true)]
      , .call "call_RMTObject_Event" [v "twRMTObjectIx", v "twEventIz", v "bError"]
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
                        , (v "SBO_CLASS_RMTOBJECT", none)
                        , (v "twRMTObjectIx", none)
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

def call_RMTObject_Event_RMTObject_Open : Routine :=
  { name := "call_RMTObject_Event_RMTObject_Open", kind := .procedure,
    parameters :=
      [ input "twRMTObjectIx" .bigint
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
      , output "twRMTObjectIx_Open" .bigint
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_OPEN"] .int (some (int 1))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMTObject_Event" [v "twRMTObjectIx", v "twEventIz", v "bError"]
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
                    [ [ v "SBO_CLASS_RMTOBJECT"
                      , v "twRMTObjectIx"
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
                    , [ .set "twRMTObjectIx_Open" (fn "LAST_INSERT_ID" [])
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
                                , (v "SBO_CLASS_RMTOBJECT", none)
                                , (v "twRMTObjectIx", none)
                                , (v "SBO_CLASS_RMTOBJECT", none)
                                , (v "twRMTObjectIx_Open", none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_OPEN", none)
                                , (v "twEventIz", none)
                                , (text "{ }", none)
                                , (fn "Format_Change" [fn "Format_RMTObject" [v "twRMTObjectIx_Open"]], none)
                                , (text "{ }", none) ])))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMTObject_Event_Resource : Routine :=
  { name := "call_RMTObject_Event_Resource", kind := .procedure,
    parameters :=
      [ input "twRMTObjectIx" .bigint
      , input "Resource_qwResource" .bigint
      , input "Resource_sName" (.varchar 48)
      , input "Resource_sReference" (.varchar 128)
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_NULL"] .int (some (int 0))
      , .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL"] .int (some (int 16))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMTObject_Event" [v "twRMTObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .update
                  (table "RMTObject" (some "o"))
                  []
                  [ ("Resource_qwResource", v "Resource_qwResource")
                  , ("Resource_sName", v "Resource_sName")
                  , ("Resource_sReference", v "Resource_sReference") ]
                  (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMTObjectIx")))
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
                                , (v "SBO_CLASS_RMTOBJECT", none)
                                , (v "twRMTObjectIx", none)
                                , (v "SBO_CLASS_NULL", none)
                                , (int 0, none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL", none)
                                , (v "twEventIz", none)
                                , ( fn
                                      "Format_Change"
                                      [ fn
                                          "Format_Resource"
                                          [ col "t" "Type_bSubtype"
                                          , v "Resource_qwResource"
                                          , v "Resource_sName"
                                          , v "Resource_sReference" ] ]
                                  , none)
                                , (text "{ }", none)
                                , (text "{ }", none) ]
                                (source := some (table "RMTObject" (some "t")))
                                (condition := some (eq (col "t" "ObjectHead_Self_twObjectIx") (v "twRMTObjectIx"))))))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMTObject_Event_Transform : Routine :=
  { name := "call_RMTObject_Event_Transform", kind := .procedure,
    parameters :=
      [ input "twRMTObjectIx" .bigint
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
      , .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL"] .int (some (int 16))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMTObject_Event" [v "twRMTObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .update
                  (table "RMTObject" (some "o"))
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
                  (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMTObjectIx")))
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
                                , (v "SBO_CLASS_RMTOBJECT", none)
                                , (v "twRMTObjectIx", none)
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

def call_RMTObject_Event_Type : Routine :=
  { name := "call_RMTObject_Event_Type", kind := .procedure,
    parameters :=
      [ input "twRMTObjectIx" .bigint
      , input "Type_bType" .tinyint_unsigned
      , input "Type_bSubtype" .tinyint_unsigned
      , input "Type_bFiction" .tinyint_unsigned
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_NULL"] .int (some (int 0))
      , .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL"] .int (some (int 16))
      , .declare ["twEventIz"] .bigint none
      , .call "call_RMTObject_Event" [v "twRMTObjectIx", v "twEventIz", v "bError"]
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .update
                  (table "RMTObject" (some "o"))
                  []
                  [ ("Type_bType", v "Type_bType")
                  , ("Type_bSubtype", v "Type_bSubtype")
                  , ("Type_bFiction", v "Type_bFiction") ]
                  (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMTObjectIx")))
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
                                , (v "SBO_CLASS_RMTOBJECT", none)
                                , (v "twRMTObjectIx", none)
                                , (v "SBO_CLASS_NULL", none)
                                , (int 0, none)
                                , (v "SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL", none)
                                , (v "twEventIz", none)
                                , ( fn
                                      "Format_Change"
                                      [fn "Format_Type_T" [v "Type_bType", v "Type_bSubtype", v "Type_bFiction"]]
                                  , none)
                                , (text "{ }", none)
                                , (text "{ }", none) ])))
                      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ]) ]
                  [] ]) ]
          [] ] }

def call_RMTObject_Log : Routine :=
  { name := "call_RMTObject_Log", kind := .procedure,
    parameters :=
      [ input "bOp" .tinyint_unsigned
      , input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMTObjectIx" .bigint
      , output "bError" .int ],
    returns := none,
    body :=
      [ .declare ["dwIPAddress"] (.binary 4) (some (fn "IPstob" [v "sIPAddress"]))
      , .insert
          "RMTObjectLog"
          ["bOp", "dwIPAddress", "twRPersonaIx", "twRMTObjectIx"]
          (.rows [[v "bOp", v "dwIPAddress", v "twRPersonaIx", v "twRMTObjectIx"]])
      , .set "bError" (fn "IF" [eq (fn "ROW_COUNT" []) (int 1), int 0, int 1]) ] }

def call_RMTObject_Select : Routine :=
  { name := "call_RMTObject_Select", kind := .procedure,
    parameters := [input "nResultSet" .int],
    returns := none,
    body :=
      [ .declare ["OBJECTHEAD_FLAG_SUBSCRIBE_PARTIAL"] .int (some (int 16))
      , .declare ["OBJECTHEAD_FLAG_SUBSCRIBE_FULL"] .int (some (int 32))
      , .select
          (plain
            (select
              [ ( fn
                    "Json_RMTObject"
                    [ col "x" "ObjectHead_Self_twObjectIx"
                    , fn
                        "IF"
                        [ eq (v "nResultSet") (int 0)
                        , v "OBJECTHEAD_FLAG_SUBSCRIBE_FULL"
                        , v "OBJECTHEAD_FLAG_SUBSCRIBE_PARTIAL" ] ]
                , some "Object") ]
              (source := some (table "Results" (some "x")))
              (condition := some (eq (col "x" "nResultSet") (v "nResultSet"))))) ] }

def call_RMTObject_Validate : Routine :=
  { name := "call_RMTObject_Validate", kind := .procedure,
    parameters :=
      [ input "twRPersonaIx" .bigint
      , input "twRMTObjectIx" .bigint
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
              (source := some (table "RMTObject" (some "o")))
              (condition := some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMTObjectIx")))))
          ["ObjectHead_Parent_wClass", "ObjectHead_Parent_twObjectIx"]
      , .set "nCount" (fn "ROW_COUNT" [])
      , .if_
          [ (le (v "twRPersonaIx") (int 0), [.call "call_Error" [int 1, text "twRPersonaIx is invalid", v "nError"]])
          , ( le (v "twRMTObjectIx") (int 0)
            , [.call "call_Error" [int 2, text "twRMTObjectIx is invalid", v "nError"]])
          , (ne (v "nCount") (int 1), [.call "call_Error" [int 3, text "twRMTObjectIx is unknown", v "nError"]])
          , (eq (v "bAdmin") (int 0), [.call "call_Error" [int 4, text "Invalid rights", v "nError"]]) ]
          [] ] }

def call_RMTObject_Validate_Bound : Routine :=
  { name := "call_RMTObject_Validate_Bound", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMTObjectIx" .bigint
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

def call_RMTObject_Validate_Coord_Car : Routine :=
  { name := "call_RMTObject_Validate_Coord_Car", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMTObjectIx" .bigint
      , input "dX" .double
      , input "dY" .double
      , input "dZ" .double
      , both "nError" .int ],
    returns := none,
    body :=
      [ .if_
          [ ( or_ (is_null (v "dX")) (ne (v "dX") (v "dX"))
            , [.call "call_Error" [int 21, text "dX is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "dY")) (ne (v "dY") (v "dY"))
            , [.call "call_Error" [int 21, text "dY is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "dZ")) (ne (v "dZ") (v "dZ"))
            , [.call "call_Error" [int 21, text "dZ is NULL or NaN", v "nError"]]) ]
          []
      , .if_ [(eq (v "nError") (int 0), [.set "nError" (v "nError")])] [] ] }

def call_RMTObject_Validate_Coord_Cyl : Routine :=
  { name := "call_RMTObject_Validate_Coord_Cyl", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMTObjectIx" .bigint
      , input "dTheta" .double
      , input "dY" .double
      , input "dRadius" .double
      , both "nError" .int ],
    returns := none,
    body :=
      [ .if_
          [ ( or_ (is_null (v "dTheta")) (ne (v "dTheta") (v "dTheta"))
            , [.call "call_Error" [int 21, text "dTheta is NULL or NaN", v "nError"]])
          , ( not_ (between (v "dTheta") (neg (int 180)) (int 180))
            , [.call "call_Error" [int 21, text "dTheta is invalid", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "dY")) (ne (v "dY") (v "dY"))
            , [.call "call_Error" [int 21, text "dY is NULL or NaN", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "dRadius")) (ne (v "dRadius") (v "dRadius"))
            , [.call "call_Error" [int 21, text "dRadius is NULL or NaN", v "nError"]])
          , (eq (v "dRadius") (int 0), [.call "call_Error" [int 21, text "dRadius is invalid", v "nError"]]) ]
          []
      , .if_ [(eq (v "nError") (int 0), [.set "nError" (v "nError")])] [] ] }

def call_RMTObject_Validate_Coord_Geo : Routine :=
  { name := "call_RMTObject_Validate_Coord_Geo", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMTObjectIx" .bigint
      , input "dLatitude" .double
      , input "dLongitude" .double
      , input "dRadius" .double
      , both "nError" .int ],
    returns := none,
    body :=
      [ .if_
          [ ( or_ (is_null (v "dLatitude")) (ne (v "dLatitude") (v "dLatitude"))
            , [.call "call_Error" [int 21, text "dLatitude is NULL or NaN", v "nError"]])
          , ( not_ (between (v "dLatitude") (neg (int 180)) (int 180))
            , [.call "call_Error" [int 21, text "dLatitude is invalid", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "dLongitude")) (ne (v "dLongitude") (v "dLongitude"))
            , [.call "call_Error" [int 21, text "dLongitude is NULL or NaN", v "nError"]])
          , ( not_ (between (v "dLongitude") (neg (int 180)) (int 180))
            , [.call "call_Error" [int 21, text "dLongitude is invalid", v "nError"]]) ]
          []
      , .if_
          [ ( or_ (is_null (v "dRadius")) (ne (v "dRadius") (v "dRadius"))
            , [.call "call_Error" [int 21, text "dRadius is NULL or NaN", v "nError"]])
          , (eq (v "dRadius") (int 0), [.call "call_Error" [int 21, text "dRadius is invalid", v "nError"]]) ]
          []
      , .if_ [(eq (v "nError") (int 0), [.set "nError" (v "nError")])] [] ] }

def call_RMTObject_Validate_Coord_Nul : Routine :=
  { name := "call_RMTObject_Validate_Coord_Nul", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMTObjectIx" .bigint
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

def call_RMTObject_Validate_Name : Routine :=
  { name := "call_RMTObject_Validate_Name", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMTObjectIx" .bigint
      , input "Name_wsRMTObjectId" (.varchar 48)
      , both "nError" .int ],
    returns := none,
    body :=
      [ .if_
          [ ( is_null (v "Name_wsRMTObjectId")
            , [.call "call_Error" [int 21, text "Name_wsRMTObjectId is NULL", v "nError"]]) ]
          [] ] }

def call_RMTObject_Validate_Owner : Routine :=
  { name := "call_RMTObject_Validate_Owner", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMTObjectIx" .bigint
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

def call_RMTObject_Validate_Properties : Routine :=
  { name := "call_RMTObject_Validate_Properties", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMTObjectIx" .bigint
      , input "Properties_bLockToGround" .tinyint_unsigned
      , input "Properties_bYouth" .tinyint_unsigned
      , input "Properties_bAdult" .tinyint_unsigned
      , input "Properties_bAvatar" .tinyint_unsigned
      , both "nError" .int ],
    returns := none,
    body :=
      [ .if_
          [ ( is_null (v "Properties_bLockToGround")
            , [.call "call_Error" [int 21, text "Properties_bLockToGround is NULL", v "nError"]])
          , ( not_ (between (v "Properties_bLockToGround") (int 0) (int 1))
            , [.call "call_Error" [int 21, text "Properties_bLockToGround is invalid", v "nError"]]) ]
          []
      , .if_
          [ ( is_null (v "Properties_bYouth")
            , [.call "call_Error" [int 21, text "Properties_bYouth is NULL", v "nError"]])
          , ( not_ (between (v "Properties_bYouth") (int 0) (int 1))
            , [.call "call_Error" [int 21, text "Properties_bYouth is invalid", v "nError"]]) ]
          []
      , .if_
          [ ( is_null (v "Properties_bAdult")
            , [.call "call_Error" [int 21, text "Properties_bAdult is NULL", v "nError"]])
          , ( not_ (between (v "Properties_bAdult") (int 0) (int 1))
            , [.call "call_Error" [int 21, text "Properties_bAdult is invalid", v "nError"]]) ]
          []
      , .if_
          [ ( is_null (v "Properties_bAvatar")
            , [.call "call_Error" [int 21, text "Properties_bAvatar is NULL", v "nError"]])
          , ( not_ (between (v "Properties_bAvatar") (int 0) (int 1))
            , [.call "call_Error" [int 21, text "Properties_bAvatar is invalid", v "nError"]]) ]
          [] ] }

def call_RMTObject_Validate_Resource : Routine :=
  { name := "call_RMTObject_Validate_Resource", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMTObjectIx" .bigint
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

def call_RMTObject_Validate_Type : Routine :=
  { name := "call_RMTObject_Validate_Type", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMTObjectIx" .bigint
      , input "Type_bType" .tinyint_unsigned
      , input "Type_bSubtype" .tinyint_unsigned
      , input "Type_bFiction" .tinyint_unsigned
      , both "nError" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMCOBJECT"] .int (some (int 71))
      , .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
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
                      [(col "o" "Type_bType", none)]
                      (source := some (table "RMCObject" (some "o")))
                      (condition :=
                          some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "ObjectHead_Parent_twObjectIx")))))
                  ["Parent_bType"] ])
          , ( eq (v "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMTOBJECT")
            , [ .select_into
                  (plain
                    (select
                      [(col "o" "Type_bType", none), (col "o" "Type_bSubtype", none)]
                      (source := some (table "RMTObject" (some "o")))
                      (condition :=
                          some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "ObjectHead_Parent_twObjectIx")))))
                  ["Parent_bType", "Parent_bSubtype"] ]) ]
          []
      , .if_
          [ ( gt (v "twRMTObjectIx") (int 0)
            , [ .select_into
                  (plain
                    (select
                      [(col "o" "Type_bType", none), (col "o" "Type_bSubtype", none)]
                      (source := some (table "RMTObject" (some "o")))
                      (condition := some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMTObjectIx")))))
                  ["Self_bType", "Self_bSubtype"] ]) ]
          []
      , .if_ [(is_null (v "Type_bType"), [.call "call_Error" [int 21, text "Type_bType is NULL", v "nError"]])] []
      , .if_
          [ (is_null (v "Type_bSubtype"), [.call "call_Error" [int 21, text "Type_bSubtype is NULL", v "nError"]])
          , ( and_
                (gt (v "twRMTObjectIx") (int 0))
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
                (ne (v "Parent_bType") (v "MVO_RMCOBJECT_TYPE_SURFACE"))
            , [ .call
                  "call_Error"
                  [ int 21
                  , text "Parent's Type_bType must be equal to SURFACE when its parent's class is RMCOBJECT"
                  , v "nError" ] ])
          , ( and_
                (eq (v "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMTOBJECT"))
                (lt (v "Type_bType") (v "Parent_bType"))
            , [ .call
                  "call_Error"
                  [int 21, text "Type_bType must be greater than or equal to its parent's Type_bType", v "nError"] ])
          , ( and_
                (and_
                  (eq (v "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMTOBJECT"))
                  (eq (v "Type_bType") (v "Parent_bType")))
                (le (v "Type_bSubtype") (v "Parent_bSubtype"))
            , [ .call
                  "call_Error"
                  [int 21, text "Type_bSubtype must be greater than its parent's Type_bType", v "nError"] ]) ]
          [] ] }

def get_RMTObject_Update : Routine :=
  { name := "get_RMTObject_Update", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMTObjectIx" .bigint
      , output "nResult" .bigint ],
    returns := none,
    body :=
      [ .declare ["MVO_RMTOBJECT_TYPE_PARCEL"] .int (some (int 11))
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
      , .set "twRMTObjectIx" (fn "IFNULL" [v "twRMTObjectIx", int 0])
      , .if_ [(lt (v "twRPersonaIx") (int 0), [.call "call_Error" [int 1, text "Session is invalid", v "nError"]])] []
      , .if_
          [(le (v "twRMTObjectIx") (int 0), [.call "call_Error" [int 2, text "TObject is invalid", v "nError"]])]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .select_into
                  (plain
                    (select
                      [(col "t" "Type_bType", none)]
                      (source := some (table "RMTObject" (some "t")))
                      (condition := some (eq (col "t" "ObjectHead_Self_twObjectIx") (v "twRMTObjectIx")))))
                  ["bType"]
              , .insert
                  "Results"
                  []
                  (.query
                    (plain
                      (select
                        [(int 0, none), (col "t" "ObjectHead_Self_twObjectIx", none)]
                        (source := some (table "RMTObject" (some "t")))
                        (condition := some (eq (col "t" "ObjectHead_Self_twObjectIx") (v "twRMTObjectIx"))))))
              , .if_
                  [ ( and_ (eq (fn "ROW_COUNT" []) (int 1)) (is_not_null (v "bType"))
                    , [ .if_
                          [ ( ne (v "bType") (v "MVO_RMTOBJECT_TYPE_PARCEL")
                            , [ .insert
                                  "Results"
                                  []
                                  (.query
                                    (plain
                                      (select
                                        [(int 1, none), (col "x" "ObjectHead_Self_twObjectIx", none)]
                                        (source := some (table "RMTObject" (some "t")))
                                        (joins :=
                                            [ ( table "RMTObject" (some "x")
                                              , and_
                                                  (eq
                                                    (col "x" "ObjectHead_Parent_wClass")
                                                    (col "t" "ObjectHead_Self_wClass"))
                                                  (eq
                                                    (col "x" "ObjectHead_Parent_twObjectIx")
                                                    (col "t" "ObjectHead_Self_twObjectIx"))) ])
                                        (condition :=
                                            some (eq (col "t" "ObjectHead_Self_twObjectIx") (v "twRMTObjectIx")))
                                        (order := [(col "x" "ObjectHead_Self_twObjectIx", false)])))) ]) ]
                          [ .insert
                              "Results"
                              []
                              (.query
                                (plain
                                  (select
                                    [(int 1, none), (col "p" "ObjectHead_Self_twObjectIx", none)]
                                    (source := some (table "RMTObject" (some "t")))
                                    (joins :=
                                        [ ( table "RMPObject" (some "p")
                                          , and_
                                              (eq
                                                (col "p" "ObjectHead_Parent_wClass")
                                                (col "t" "ObjectHead_Self_wClass"))
                                              (eq
                                                (col "p" "ObjectHead_Parent_twObjectIx")
                                                (col "t" "ObjectHead_Self_twObjectIx"))) ])
                                    (condition :=
                                        some (eq (col "t" "ObjectHead_Self_twObjectIx") (v "twRMTObjectIx")))
                                    (order := [(col "p" "ObjectHead_Self_twObjectIx", false)])))) ]
                      , .call "call_RMTObject_Select" [int 0]
                      , .if_
                          [(ne (v "bType") (v "MVO_RMTOBJECT_TYPE_PARCEL"), [.call "call_RMTObject_Select" [int 1]])]
                          [.call "call_RMPObject_Select" [int 1]]
                      , .set "bCommit" (int 1) ]) ]
                  [.call "call_Error" [int 3, text "TObject does not exist", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 0)
            , [ .select
                  (plain (select [(v "dwError", none), (v "sError", none)] (source := some (table "Error" none)))) ]) ]
          []
      , .drop_temporary "Error"
      , .drop_temporary "Results"
      , .set "nResult" (sub (sub (v "bCommit") (int 1)) (v "nError")) ] }

def search_RMTObject : Routine :=
  { name := "search_RMTObject", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMTObjectIx" .bigint
      , input "dX" .double
      , input "dY" .double
      , input "dZ" .double
      , input "sText" (.varchar 48) ],
    returns := none,
    body :=
      [ .declare ["MVO_RMTOBJECT_TYPE_COMMUNITY"] .int (some (int 9))
      , .declare ["bError"] .int none
      , .declare ["bCommit"] .int (some (int 0))
      , .declare ["nError"] .int none
      , .declare ["bType"] .tinyint_unsigned none
      , .declare ["dRange"] .double none
      , .declare ["nCount"] .int (some (int 0))
      , .declare ["dRadius"] .double (some (int 6371000))
      , .declare
          ["dHeight"]
          .double
          (some (fn "SQRT" [add (add (mul (v "dX") (v "dX")) (mul (v "dY") (v "dY"))) (mul (v "dZ") (v "dZ"))]))
      , .declare
          ["dNormal"]
          .double
          (some (fn "IF" [gt (v "dHeight") (int 0), div (v "dRadius") (v "dHeight"), dec "1.0"]))
      , .create_temporary
          "Error"
          [ column "nOrder" .int (not_null := true) (auto_increment := true) (primary_key := true)
          , column "dwError" .int (not_null := true)
          , column "sError" (.varchar 255) (not_null := true) ]
      , .create_temporary
          "Result"
          [ column "nOrder" .int (auto_increment := true) (primary_key := true)
          , column "ObjectHead_Self_twObjectIx" .bigint
          , column "dFactor" .double
          , column "dDistance" .double ]
      , .select_into
          (plain
            (select
              [(v "Type_bType", none)]
              (source := some (table "RMTObject" none))
              (condition := some (eq (v "ObjectHead_Self_twObjectIx") (v "twRMTObjectIx")))))
          ["bType"]
      , .if_ [(is_null (v "bType"), [.set "bError" (int 1)])] []
      , .if_
          [ ( eq (v "bError") (int 0)
            , [ .set "sText" (trim .both none (fn "IFNULL" [v "sText", text ""]))
              , .if_
                  [ ( ne (v "sText") (text "")
                    , [ .set "dX" (mul (v "dX") (v "dNormal"))
                      , .set "dY" (mul (v "dY") (v "dNormal"))
                      , .set "dZ" (mul (v "dZ") (v "dNormal"))
                      , .insert
                          "Result"
                          ["ObjectHead_Self_twObjectIx", "dFactor", "dDistance"]
                          (.query
                            (plain
                              (select
                                [ (col "o" "ObjectHead_Self_twObjectIx", none)
                                , (fn "POW" [dec "4.0", sub (col "o" "Type_bType") (int 7)], some "dFactor")
                                , ( fn
                                      "IF"
                                      [ gt (v "dHeight") (int 0)
                                      , v "dRadius"
                                      , fn
                                          "ArcLength"
                                          [ v "dRadius"
                                          , v "dX"
                                          , v "dY"
                                          , v "dZ"
                                          , col "m" "d03"
                                          , col "m" "d13"
                                          , col "m" "d23" ] ]
                                  , some "dDistance") ]
                                (source := some (table "RMTObject" (some "o")))
                                (joins :=
                                    [ ( table "RMTMatrix" (some "m")
                                      , eq (col "m" "bnMatrix") (col "o" "ObjectHead_Self_twObjectIx")) ])
                                (condition :=
                                    some
                                      (and_
                                        (like (col "o" "Name_wsRMTObjectId") (fn "CONCAT" [v "sText", text "%"]))
                                        (between
                                          (col "o" "Type_bType")
                                          (add (v "bType") (int 1))
                                          (v "MVO_RMTOBJECT_TYPE_COMMUNITY"))))
                                (order :=
                                    [ ( mul
                                          (fn "POW" [dec "4.0", sub (col "o" "Type_bType") (int 7)])
                                          (fn
                                            "ArcLength"
                                            [ v "dRadius"
                                            , v "dX"
                                            , v "dY"
                                            , v "dZ"
                                            , col "m" "d03"
                                            , col "m" "d13"
                                            , col "m" "d23" ])
                                      , false)
                                    , (col "o" "Name_wsRMTObjectId", false) ])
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
                              , (col "o" "Name_wsRMTObjectId", none)
                              , (col "o" "Type_bType", none)
                              , (col "o" "Type_bSubtype", none)
                              , (col "o" "Type_bFiction", none)
                              , (col "r" "nOrder", none)
                              , (col "r" "dFactor", none)
                              , (col "r" "dDistance", none) ]
                              (source := some (table "RMTObject" (some "o")))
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
                              (source := some (table "RMTObject" (some "oa")))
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
                              (source := some (table "RMTObject" (some "ob")))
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
                              , (col "o" "Name_wsRMTObjectId", none)
                              , (col "o" "Type_bType", none)
                              , (col "o" "Type_bSubtype", none)
                              , (col "o" "Type_bFiction", none)
                              , (col "x" "nOrder", none)
                              , (col "x" "nAncestor", none) ]
                              (source := some (table "RMTObject" (some "o")))
                              (joins :=
                                  [ ( table "Tree" (some "x")
                                    , eq
                                        (col "x" "ObjectHead_Self_twObjectIx")
                                        (col "o" "ObjectHead_Self_twObjectIx")) ])
                              (condition := some (gt (col "x" "nAncestor") (int 0)))
                              (order := [(col "x" "nOrder", false), (col "x" "nAncestor", false)]))) ]) ]
                  [ .select (plain (select [(null, some "Unused")] (limit := some 0)))
                  , .select (plain (select [(null, some "Unused")] (limit := some 0))) ]
              , .set "bCommit" (int 1) ]) ]
          [.call "call_Error" [int 1, text "twRMTObjectIx is invalid", v "nError"]]
      , .if_
          [ ( eq (v "bCommit") (int 0)
            , [ .select
                  (plain (select [(v "dwError", none), (v "sError", none)] (source := some (table "Error" none)))) ]) ]
          []
      , .drop_temporary "Error"
      , .drop_temporary "Result" ] }

def set_RMTObject_Bound : Routine :=
  { name := "set_RMTObject_Bound", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMTObjectIx" .bigint
      , input "Bound_dX" .double
      , input "Bound_dY" .double
      , input "Bound_dZ" .double
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMTOBJECT_OP_BOUND"] .int (some (int 8))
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
      , .set "twRMTObjectIx" (fn "IFNULL" [v "twRMTObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMTObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMTObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMTObject_Validate_Bound"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMTObjectIx"
                  , v "Bound_dX"
                  , v "Bound_dY"
                  , v "Bound_dZ"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMTObject_Event_Bound"
                  [v "twRMTObjectIx", v "Bound_dX", v "Bound_dY", v "Bound_dZ", v "bError"]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMTObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMTObject_Log"
                  [v "RMTOBJECT_OP_BOUND", v "sIPAddress", v "twRPersonaIx", v "twRMTObjectIx", v "bError"]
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

def set_RMTObject_Name : Routine :=
  { name := "set_RMTObject_Name", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMTObjectIx" .bigint
      , input "Name_wsRMTObjectId" (.varchar 48)
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMTOBJECT_OP_NAME"] .int (some (int 1))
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
      , .set "twRMTObjectIx" (fn "IFNULL" [v "twRMTObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMTObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMTObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMTObject_Validate_Name"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMTObjectIx"
                  , v "Name_wsRMTObjectId"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call "call_RMTObject_Event_Name" [v "twRMTObjectIx", v "Name_wsRMTObjectId", v "bError"]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMTObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMTObject_Log"
                  [v "RMTOBJECT_OP_NAME", v "sIPAddress", v "twRPersonaIx", v "twRMTObjectIx", v "bError"]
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

def set_RMTObject_Owner : Routine :=
  { name := "set_RMTObject_Owner", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMTObjectIx" .bigint
      , input "Owner_twRPersonaIx" .bigint
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMTOBJECT_OP_OWNER"] .int (some (int 3))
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
      , .set "twRMTObjectIx" (fn "IFNULL" [v "twRMTObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMTObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMTObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMTObject_Validate_Owner"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMTObjectIx"
                  , v "Owner_twRPersonaIx"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call "call_RMTObject_Event_Owner" [v "twRMTObjectIx", v "Owner_twRPersonaIx", v "bError"]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMTObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMTObject_Log"
                  [v "RMTOBJECT_OP_OWNER", v "sIPAddress", v "twRPersonaIx", v "twRMTObjectIx", v "bError"]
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

def set_RMTObject_Properties : Routine :=
  { name := "set_RMTObject_Properties", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMTObjectIx" .bigint
      , input "Properties_bLockToGround" .tinyint_unsigned
      , input "Properties_bYouth" .tinyint_unsigned
      , input "Properties_bAdult" .tinyint_unsigned
      , input "Properties_bAvatar" .tinyint_unsigned
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMTOBJECT_OP_PROPERTIES"] .int (some (int 9))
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
      , .set "twRMTObjectIx" (fn "IFNULL" [v "twRMTObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMTObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMTObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMTObject_Validate_Properties"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMTObjectIx"
                  , v "Properties_bLockToGround"
                  , v "Properties_bYouth"
                  , v "Properties_bAdult"
                  , v "Properties_bAvatar"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMTObject_Event_Properties"
                  [ v "twRMTObjectIx"
                  , v "Properties_bLockToGround"
                  , v "Properties_bYouth"
                  , v "Properties_bAdult"
                  , v "Properties_bAvatar"
                  , v "bError" ]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMTObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMTObject_Log"
                  [v "RMTOBJECT_OP_PROPERTIES", v "sIPAddress", v "twRPersonaIx", v "twRMTObjectIx", v "bError"]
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

def set_RMTObject_RMPObject_Close : Routine :=
  { name := "set_RMTObject_RMPObject_Close", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMTObjectIx" .bigint
      , input "twRMPObjectIx_Close" .bigint
      , input "bDeleteAll" .tinyint_unsigned
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMPOBJECT"] .int (some (int 73))
      , .declare ["RMTOBJECT_OP_RMPOBJECT_CLOSE"] .int (some (int 17))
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
      , .set "twRMTObjectIx" (fn "IFNULL" [v "twRMTObjectIx", int 0])
      , .set "twRMPObjectIx_Close" (fn "IFNULL" [v "twRMPObjectIx_Close", int 0])
      , .set "bDeleteAll" (fn "IFNULL" [v "bDeleteAll", int 0])
      , .start_transaction
      , .call
          "call_RMTObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMTObjectIx"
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
                  "call_RMTObject_Event_RMPObject_Close"
                  [v "twRMTObjectIx", v "twRMPObjectIx_Close", v "bError", int 0]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMTObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMTObject_Log"
                  [v "RMTOBJECT_OP_RMPOBJECT_CLOSE", v "sIPAddress", v "twRPersonaIx", v "twRMTObjectIx", v "bError"]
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

def set_RMTObject_RMPObject_Open : Routine :=
  { name := "set_RMTObject_RMPObject_Open", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMTObjectIx" .bigint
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
      [ .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["RMTOBJECT_OP_RMPOBJECT_OPEN"] .int (some (int 16))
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
      , .set "twRMTObjectIx" (fn "IFNULL" [v "twRMTObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMTObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMTObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMPObject_Validate_Name"
                  [v "SBO_CLASS_RMTOBJECT", v "twRMTObjectIx", int 0, v "Name_wsRMPObjectId", v "nError"]
              , .call
                  "call_RMPObject_Validate_Type"
                  [ v "SBO_CLASS_RMTOBJECT"
                  , v "twRMTObjectIx"
                  , int 0
                  , v "Type_bType"
                  , v "Type_bSubtype"
                  , v "Type_bFiction"
                  , v "Type_bMovable"
                  , v "nError" ]
              , .call
                  "call_RMPObject_Validate_Owner"
                  [v "SBO_CLASS_RMTOBJECT", v "twRMTObjectIx", int 0, v "Owner_twRPersonaIx", v "nError"]
              , .call
                  "call_RMPObject_Validate_Resource"
                  [ v "SBO_CLASS_RMTOBJECT"
                  , v "twRMTObjectIx"
                  , int 0
                  , v "Resource_qwResource"
                  , v "Resource_sName"
                  , v "Resource_sReference"
                  , v "nError" ]
              , .call
                  "call_RMPObject_Validate_Transform"
                  [ v "SBO_CLASS_RMTOBJECT"
                  , v "twRMTObjectIx"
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
                  [ v "SBO_CLASS_RMTOBJECT"
                  , v "twRMTObjectIx"
                  , int 0
                  , v "Bound_dX"
                  , v "Bound_dY"
                  , v "Bound_dZ"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMTObject_Event_RMPObject_Open"
                  [ v "twRMTObjectIx"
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
                  "call_RMTObject_Log"
                  [v "RMTOBJECT_OP_RMPOBJECT_OPEN", v "sIPAddress", v "twRPersonaIx", v "twRMTObjectIx", v "bError"]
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

def set_RMTObject_RMTObject_Close : Routine :=
  { name := "set_RMTObject_RMTObject_Close", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMTObjectIx" .bigint
      , input "twRMTObjectIx_Close" .bigint
      , input "bDeleteAll" .tinyint_unsigned
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["RMTOBJECT_OP_RMTOBJECT_CLOSE"] .int (some (int 15))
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
      , .set "twRMTObjectIx" (fn "IFNULL" [v "twRMTObjectIx", int 0])
      , .set "twRMTObjectIx_Close" (fn "IFNULL" [v "twRMTObjectIx_Close", int 0])
      , .set "bDeleteAll" (fn "IFNULL" [v "bDeleteAll", int 0])
      , .start_transaction
      , .call
          "call_RMTObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMTObjectIx"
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
            , [ .call "call_RMTObject_Event_RMTObject_Close" [v "twRMTObjectIx", v "twRMTObjectIx_Close", v "bError"]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to delete RMTObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMTObject_Log"
                  [v "RMTOBJECT_OP_RMTOBJECT_CLOSE", v "sIPAddress", v "twRPersonaIx", v "twRMTObjectIx", v "bError"]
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

def set_RMTObject_RMTObject_Open : Routine :=
  { name := "set_RMTObject_RMTObject_Open", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMTObjectIx" .bigint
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
      [ .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["RMTOBJECT_OP_RMTOBJECT_OPEN"] .int (some (int 14))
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
      , .set "twRMTObjectIx" (fn "IFNULL" [v "twRMTObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMTObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMTObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMTObject_Validate_Name"
                  [v "SBO_CLASS_RMTOBJECT", v "twRMTObjectIx", int 0, v "Name_wsRMTObjectId", v "nError"]
              , .call
                  "call_RMTObject_Validate_Type"
                  [ v "SBO_CLASS_RMTOBJECT"
                  , v "twRMTObjectIx"
                  , int 0
                  , v "Type_bType"
                  , v "Type_bSubtype"
                  , v "Type_bFiction"
                  , v "nError" ]
              , .call
                  "call_RMTObject_Validate_Owner"
                  [v "SBO_CLASS_RMTOBJECT", v "twRMTObjectIx", int 0, v "Owner_twRPersonaIx", v "nError"]
              , .call
                  "call_RMTObject_Validate_Resource"
                  [ v "SBO_CLASS_RMTOBJECT"
                  , v "twRMTObjectIx"
                  , int 0
                  , v "Resource_qwResource"
                  , v "Resource_sName"
                  , v "Resource_sReference"
                  , v "nError" ]
              , .call
                  "call_RMTObject_Validate_Bound"
                  [ v "SBO_CLASS_RMTOBJECT"
                  , v "twRMTObjectIx"
                  , int 0
                  , v "Bound_dX"
                  , v "Bound_dY"
                  , v "Bound_dZ"
                  , v "nError" ]
              , .call
                  "call_RMTObject_Validate_Properties"
                  [ v "SBO_CLASS_RMTOBJECT"
                  , v "twRMTObjectIx"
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
                          [ v "SBO_CLASS_RMTOBJECT"
                          , v "twRMTObjectIx"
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
                          [v "SBO_CLASS_RMTOBJECT", v "twRMTObjectIx", int 0, v "dA", v "dB", v "dC", v "nError"] ])
                  , ( eq (v "bCoord") (v "RMTMATRIX_COORD_CYL")
                    , [ .call
                          "call_RMTObject_Validate_Coord_Cyl"
                          [v "SBO_CLASS_RMTOBJECT", v "twRMTObjectIx", int 0, v "dA", v "dB", v "dC", v "nError"] ])
                  , ( eq (v "bCoord") (v "RMTMATRIX_COORD_GEO")
                    , [ .call
                          "call_RMTObject_Validate_Coord_Geo"
                          [v "SBO_CLASS_RMTOBJECT", v "twRMTObjectIx", int 0, v "dA", v "dB", v "dC", v "nError"] ]) ]
                  [.call "call_Error" [int 99, text "bCoord is invalid", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMTObject_Event_RMTObject_Open"
                  [ v "twRMTObjectIx"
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
                                  [ v "SBO_CLASS_RMTOBJECT"
                                  , v "twRMTObjectIx"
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
                          [v "SBO_CLASS_RMTOBJECT", v "twRMTObjectIx", v "twRMTObjectIx_Open"]
                      , .select (plain (select [(v "twRMTObjectIx_Open", some "twRMTObjectIx")]))
                      , .set "bCommit" (int 1) ]) ]
                  [.call "call_Error" [neg (int 1), text "Failed to insert RMTObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMTObject_Log"
                  [v "RMTOBJECT_OP_RMTOBJECT_OPEN", v "sIPAddress", v "twRPersonaIx", v "twRMTObjectIx", v "bError"]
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

def set_RMTObject_Resource : Routine :=
  { name := "set_RMTObject_Resource", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMTObjectIx" .bigint
      , input "Resource_qwResource" .bigint
      , input "Resource_sName" (.varchar 48)
      , input "Resource_sReference" (.varchar 128)
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMTOBJECT_OP_RESOURCE"] .int (some (int 4))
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
      , .set "twRMTObjectIx" (fn "IFNULL" [v "twRMTObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMTObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMTObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMTObject_Validate_Resource"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMTObjectIx"
                  , v "Resource_qwResource"
                  , v "Resource_sName"
                  , v "Resource_sReference"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMTObject_Event_Resource"
                  [ v "twRMTObjectIx"
                  , v "Resource_qwResource"
                  , v "Resource_sName"
                  , v "Resource_sReference"
                  , v "bError" ]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMTObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMTObject_Log"
                  [v "RMTOBJECT_OP_RESOURCE", v "sIPAddress", v "twRPersonaIx", v "twRMTObjectIx", v "bError"]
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

def set_RMTObject_Transform : Routine :=
  { name := "set_RMTObject_Transform", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMTObjectIx" .bigint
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
      , input "bCoord" .tinyint_unsigned
      , input "dA" .double
      , input "dB" .double
      , input "dC" .double
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMTOBJECT_OP_TRANSFORM"] .int (some (int 5))
      , .declare ["RMTMATRIX_COORD_NUL"] .int (some (int 0))
      , .declare ["RMTMATRIX_COORD_CAR"] .int (some (int 1))
      , .declare ["RMTMATRIX_COORD_CYL"] .int (some (int 2))
      , .declare ["RMTMATRIX_COORD_GEO"] .int (some (int 3))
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
      , .set "twRMTObjectIx" (fn "IFNULL" [v "twRMTObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMTObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMTObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .if_
                  [ ( eq (v "bCoord") (v "RMTMATRIX_COORD_NUL")
                    , [ .call
                          "call_RMTObject_Validate_Coord_Nul"
                          [ v "ObjectHead_Parent_wClass"
                          , v "ObjectHead_Parent_twObjectIx"
                          , v "twRMTObjectIx"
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
                          [ v "ObjectHead_Parent_wClass"
                          , v "ObjectHead_Parent_twObjectIx"
                          , v "twRMTObjectIx"
                          , v "dA"
                          , v "dB"
                          , v "dC"
                          , v "nError" ] ])
                  , ( eq (v "bCoord") (v "RMTMATRIX_COORD_CYL")
                    , [ .call
                          "call_RMTObject_Validate_Coord_Cyl"
                          [ v "ObjectHead_Parent_wClass"
                          , v "ObjectHead_Parent_twObjectIx"
                          , v "twRMTObjectIx"
                          , v "dA"
                          , v "dB"
                          , v "dC"
                          , v "nError" ] ])
                  , ( eq (v "bCoord") (v "RMTMATRIX_COORD_GEO")
                    , [ .call
                          "call_RMTObject_Validate_Coord_Geo"
                          [ v "ObjectHead_Parent_wClass"
                          , v "ObjectHead_Parent_twObjectIx"
                          , v "twRMTObjectIx"
                          , v "dA"
                          , v "dB"
                          , v "dC"
                          , v "nError" ] ]) ]
                  [.call "call_Error" [int 99, text "bCoord is invalid", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMTObject_Event_Transform"
                  [ v "twRMTObjectIx"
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
                  [ ( eq (v "bError") (int 0)
                    , [ .delete
                          none
                          (table "RMTMatrix" (some "m"))
                          []
                          (some
                            (or_
                              (eq (col "m" "bnMatrix") (v "twRMTObjectIx"))
                              (eq (col "m" "bnMatrix") (sub (int 0) (v "twRMTObjectIx")))))
                      , .delete
                          none
                          (table "RMTSubsurface" (some "s"))
                          []
                          (some (eq (col "s" "twRMTObjectIx") (v "twRMTObjectIx")))
                      , .if_
                          [ ( eq (v "bCoord") (v "RMTMATRIX_COORD_NUL")
                            , [ .call
                                  "call_RMTMatrix_Nul"
                                  [ v "ObjectHead_Parent_wClass"
                                  , v "ObjectHead_Parent_twObjectIx"
                                  , v "twRMTObjectIx"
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
                            , [.call "call_RMTMatrix_Car" [v "twRMTObjectIx", v "dA", v "dB", v "dC", v "nResult"]])
                          , ( eq (v "bCoord") (v "RMTMATRIX_COORD_CYL")
                            , [.call "call_RMTMatrix_Cyl" [v "twRMTObjectIx", v "dA", v "dB", v "dC", v "nResult"]])
                          , ( eq (v "bCoord") (v "RMTMATRIX_COORD_GEO")
                            , [.call "call_RMTMatrix_Geo" [v "twRMTObjectIx", v "dA", v "dB", v "dC", v "nResult"]]) ]
                          []
                      , .call
                          "call_RMTMatrix_Relative"
                          [v "ObjectHead_Parent_wClass", v "ObjectHead_Parent_twObjectIx", v "twRMTObjectIx"]
                      , .set "bCommit" (int 1) ]) ]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMTObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMTObject_Log"
                  [v "RMTOBJECT_OP_TRANSFORM", v "sIPAddress", v "twRPersonaIx", v "twRMTObjectIx", v "bError"]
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

def set_RMTObject_Type : Routine :=
  { name := "set_RMTObject_Type", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMTObjectIx" .bigint
      , input "Type_bType" .tinyint_unsigned
      , input "Type_bSubtype" .tinyint_unsigned
      , input "Type_bFiction" .tinyint_unsigned
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMTOBJECT_OP_TYPE"] .int (some (int 2))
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
      , .set "twRMTObjectIx" (fn "IFNULL" [v "twRMTObjectIx", int 0])
      , .start_transaction
      , .call
          "call_RMTObject_Validate"
          [ v "twRPersonaIx"
          , v "twRMTObjectIx"
          , v "ObjectHead_Parent_wClass"
          , v "ObjectHead_Parent_twObjectIx"
          , v "nError" ]
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMTObject_Validate_Type"
                  [ v "ObjectHead_Parent_wClass"
                  , v "ObjectHead_Parent_twObjectIx"
                  , v "twRMTObjectIx"
                  , v "Type_bType"
                  , v "Type_bSubtype"
                  , v "Type_bFiction"
                  , v "nError" ] ]) ]
          []
      , .if_
          [ ( eq (v "nError") (int 0)
            , [ .call
                  "call_RMTObject_Event_Type"
                  [v "twRMTObjectIx", v "Type_bType", v "Type_bSubtype", v "Type_bFiction", v "bError"]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to update RMTObject", v "nError"]] ]) ]
          []
      , .if_
          [ ( eq (v "bCommit") (int 1)
            , [ .set "bCommit" (int 0)
              , .call
                  "call_RMTObject_Log"
                  [v "RMTOBJECT_OP_TYPE", v "sIPAddress", v "twRPersonaIx", v "twRMTObjectIx", v "bError"]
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

def terrestrial_routines : List Routine :=
  [ call_RMTObject_Delete_Descendants
  , call_RMTObject_Event
  , call_RMTObject_Event_Bound
  , call_RMTObject_Event_Name
  , call_RMTObject_Event_Owner
  , call_RMTObject_Event_Properties
  , call_RMTObject_Event_RMPObject_Close
  , call_RMTObject_Event_RMPObject_Open
  , call_RMTObject_Event_RMTObject_Close
  , call_RMTObject_Event_RMTObject_Open
  , call_RMTObject_Event_Resource
  , call_RMTObject_Event_Transform
  , call_RMTObject_Event_Type
  , call_RMTObject_Log
  , call_RMTObject_Select
  , call_RMTObject_Validate
  , call_RMTObject_Validate_Bound
  , call_RMTObject_Validate_Coord_Car
  , call_RMTObject_Validate_Coord_Cyl
  , call_RMTObject_Validate_Coord_Geo
  , call_RMTObject_Validate_Coord_Nul
  , call_RMTObject_Validate_Name
  , call_RMTObject_Validate_Owner
  , call_RMTObject_Validate_Properties
  , call_RMTObject_Validate_Resource
  , call_RMTObject_Validate_Type
  , get_RMTObject_Update
  , search_RMTObject
  , set_RMTObject_Bound
  , set_RMTObject_Name
  , set_RMTObject_Owner
  , set_RMTObject_Properties
  , set_RMTObject_RMPObject_Close
  , set_RMTObject_RMPObject_Open
  , set_RMTObject_RMTObject_Close
  , set_RMTObject_RMTObject_Open
  , set_RMTObject_Resource
  , set_RMTObject_Transform
  , set_RMTObject_Type ]

end SpatialFabric.Stock
