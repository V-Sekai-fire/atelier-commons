/-
 * StockRepairs.lean
 *
 * This source file is part of the V-Sekai fork of FoundationDB.
 *
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 *
 * Transcribed from MetaversalCorp/MSF_Map_Db at commit 8fd13614cf66a068da11f2593d7a855050b74df7,
 * Copyright 2025 Metaversal Corporation, licensed under the Apache License, Version 2.0. The SQL files
 * transcribed:
 * MySQL/Functions/Format_Double.sql, MySQL/Procedures/ETL/call_Event_Push.sql,
 * MySQL/Procedures/RMCObject/search_RMCObject.sql, MySQL/Procedures/RMRoot/call_RMRoot_Event_RMTObject_Close.sql,
 * MySQL/Procedures/RMRoot/set_RMRoot_Owner.sql, MySQL/Procedures/RMTMatrix/call_RMTMatrix_Relative.sql,
 * MySQL/Procedures/RMTObject/search_RMTObject.sql, MySQL/Procedures/RMTObject/set_RMTObject_RMPObject_Close.sql.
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
import StockFunctions
import StockRoot
import StockCelestial
import StockMatrix
import StockTerrestrial
import StockPhysical

/-!
# The stock routines, repaired

Where the stock text plainly cannot do what it means to, `design/stock/README.md` has the model do what was
meant. Each such decision is a small change to the stock SQL, and `design/stock/measured.md` lists them. This
file holds the routines those changes touch, read from the changed SQL by the same reader as the rest:
`repaired_routines` has every change made, and `without` gives, for each group of changes, the routines as
they are with that one group left out. A routine a group returns to the stock text is the stock value itself.

The changes are the fork's own. They are not part of what stock is said to do; they are what the comparison
uses to lay each difference between stock and the model to the decision that made it.
-/
namespace SpatialFabric.Stock

set_option maxRecDepth 4096

def set_RMRoot_Owner_repaired : Routine :=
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
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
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

def call_Event_Push_repaired : Routine :=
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
      , .set "bError" (int 0) ] }

def call_RMRoot_Event_RMTObject_Close_repaired : Routine :=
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
                        [ (text "RMTOBJECT_CLOSE", none)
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

def call_RMTMatrix_Relative_repaired : Routine :=
  { name := "call_RMTMatrix_Relative", kind := .procedure,
    parameters :=
      [ input "ObjectHead_Parent_wClass" .smallint
      , input "ObjectHead_Parent_twObjectIx" .bigint
      , input "twRMTObjectIx" .bigint ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["d00"] .double none
      , .declare ["d01"] .double none
      , .declare ["d02"] .double none
      , .declare ["d03"] .double none
      , .declare ["d10"] .double none
      , .declare ["d11"] .double none
      , .declare ["d12"] .double none
      , .declare ["d13"] .double none
      , .declare ["d20"] .double none
      , .declare ["d21"] .double none
      , .declare ["d22"] .double none
      , .declare ["d23"] .double none
      , .declare ["d30"] .double none
      , .declare ["d31"] .double none
      , .declare ["d32"] .double none
      , .declare ["d33"] .double none
      , .declare ["dTX"] .double none
      , .declare ["dTY"] .double none
      , .declare ["dTZ"] .double none
      , .declare ["dRX"] .double none
      , .declare ["dRY"] .double none
      , .declare ["dRZ"] .double none
      , .declare ["dRW"] .double none
      , .declare ["dSX"] .double none
      , .declare ["dSY"] .double none
      , .declare ["dSZ"] .double none
      , .declare ["dTrace"] .double none
      , .declare ["dS"] .double none
      , .declare ["dN"] .double none
      , .if_
          [ ( and_
                (eq (v "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMTOBJECT"))
                (ne (v "ObjectHead_Parent_twObjectIx") (int 0))
            , [ .select_into
                  (plain
                    (select
                      [ ( add
                            (add
                              (add (mul (col "ml" "d00") (col "mr" "d00")) (mul (col "ml" "d01") (col "mr" "d10")))
                              (mul (col "ml" "d02") (col "mr" "d20")))
                            (mul (col "ml" "d03") (col "mr" "d30"))
                        , none)
                      , ( add
                            (add
                              (add (mul (col "ml" "d00") (col "mr" "d01")) (mul (col "ml" "d01") (col "mr" "d11")))
                              (mul (col "ml" "d02") (col "mr" "d21")))
                            (mul (col "ml" "d03") (col "mr" "d31"))
                        , none)
                      , ( add
                            (add
                              (add (mul (col "ml" "d00") (col "mr" "d02")) (mul (col "ml" "d01") (col "mr" "d12")))
                              (mul (col "ml" "d02") (col "mr" "d22")))
                            (mul (col "ml" "d03") (col "mr" "d32"))
                        , none)
                      , ( add
                            (add
                              (add (mul (col "ml" "d00") (col "mr" "d03")) (mul (col "ml" "d01") (col "mr" "d13")))
                              (mul (col "ml" "d02") (col "mr" "d23")))
                            (mul (col "ml" "d03") (col "mr" "d33"))
                        , none)
                      , ( add
                            (add
                              (add (mul (col "ml" "d10") (col "mr" "d00")) (mul (col "ml" "d11") (col "mr" "d10")))
                              (mul (col "ml" "d12") (col "mr" "d20")))
                            (mul (col "ml" "d13") (col "mr" "d30"))
                        , none)
                      , ( add
                            (add
                              (add (mul (col "ml" "d10") (col "mr" "d01")) (mul (col "ml" "d11") (col "mr" "d11")))
                              (mul (col "ml" "d12") (col "mr" "d21")))
                            (mul (col "ml" "d13") (col "mr" "d31"))
                        , none)
                      , ( add
                            (add
                              (add (mul (col "ml" "d10") (col "mr" "d02")) (mul (col "ml" "d11") (col "mr" "d12")))
                              (mul (col "ml" "d12") (col "mr" "d22")))
                            (mul (col "ml" "d13") (col "mr" "d32"))
                        , none)
                      , ( add
                            (add
                              (add (mul (col "ml" "d10") (col "mr" "d03")) (mul (col "ml" "d11") (col "mr" "d13")))
                              (mul (col "ml" "d12") (col "mr" "d23")))
                            (mul (col "ml" "d13") (col "mr" "d33"))
                        , none)
                      , ( add
                            (add
                              (add (mul (col "ml" "d20") (col "mr" "d00")) (mul (col "ml" "d21") (col "mr" "d10")))
                              (mul (col "ml" "d22") (col "mr" "d20")))
                            (mul (col "ml" "d23") (col "mr" "d30"))
                        , none)
                      , ( add
                            (add
                              (add (mul (col "ml" "d20") (col "mr" "d01")) (mul (col "ml" "d21") (col "mr" "d11")))
                              (mul (col "ml" "d22") (col "mr" "d21")))
                            (mul (col "ml" "d23") (col "mr" "d31"))
                        , none)
                      , ( add
                            (add
                              (add (mul (col "ml" "d20") (col "mr" "d02")) (mul (col "ml" "d21") (col "mr" "d12")))
                              (mul (col "ml" "d22") (col "mr" "d22")))
                            (mul (col "ml" "d23") (col "mr" "d32"))
                        , none)
                      , ( add
                            (add
                              (add (mul (col "ml" "d20") (col "mr" "d03")) (mul (col "ml" "d21") (col "mr" "d13")))
                              (mul (col "ml" "d22") (col "mr" "d23")))
                            (mul (col "ml" "d23") (col "mr" "d33"))
                        , none)
                      , ( add
                            (add
                              (add (mul (col "ml" "d30") (col "mr" "d00")) (mul (col "ml" "d31") (col "mr" "d10")))
                              (mul (col "ml" "d32") (col "mr" "d20")))
                            (mul (col "ml" "d33") (col "mr" "d30"))
                        , none)
                      , ( add
                            (add
                              (add (mul (col "ml" "d30") (col "mr" "d01")) (mul (col "ml" "d31") (col "mr" "d11")))
                              (mul (col "ml" "d32") (col "mr" "d21")))
                            (mul (col "ml" "d33") (col "mr" "d31"))
                        , none)
                      , ( add
                            (add
                              (add (mul (col "ml" "d30") (col "mr" "d02")) (mul (col "ml" "d31") (col "mr" "d12")))
                              (mul (col "ml" "d32") (col "mr" "d22")))
                            (mul (col "ml" "d33") (col "mr" "d32"))
                        , none)
                      , ( add
                            (add
                              (add (mul (col "ml" "d30") (col "mr" "d03")) (mul (col "ml" "d31") (col "mr" "d13")))
                              (mul (col "ml" "d32") (col "mr" "d23")))
                            (mul (col "ml" "d33") (col "mr" "d33"))
                        , none) ]
                      (source := some (table "RMTMatrix" (some "ml")))
                      (joins := [(table "RMTMatrix" (some "mr"), eq (col "mr" "bnMatrix") (v "twRMTObjectIx"))])
                      (condition := some (eq (col "ml" "bnMatrix") (sub (int 0) (v "ObjectHead_Parent_twObjectIx"))))))
                  [ "d00"
                  , "d01"
                  , "d02"
                  , "d03"
                  , "d10"
                  , "d11"
                  , "d12"
                  , "d13"
                  , "d20"
                  , "d21"
                  , "d22"
                  , "d23"
                  , "d30"
                  , "d31"
                  , "d32"
                  , "d33" ] ]) ]
          [ .select_into
              (plain
                (select
                  [ (col "mr" "d00", none)
                  , (col "mr" "d01", none)
                  , (col "mr" "d02", none)
                  , (col "mr" "d03", none)
                  , (col "mr" "d10", none)
                  , (col "mr" "d11", none)
                  , (col "mr" "d12", none)
                  , (col "mr" "d13", none)
                  , (col "mr" "d20", none)
                  , (col "mr" "d21", none)
                  , (col "mr" "d22", none)
                  , (col "mr" "d23", none)
                  , (col "mr" "d30", none)
                  , (col "mr" "d31", none)
                  , (col "mr" "d32", none)
                  , (col "mr" "d33", none) ]
                  (source := some (table "RMTMatrix" (some "mr")))
                  (condition := some (eq (col "mr" "bnMatrix") (v "twRMTObjectIx")))))
              [ "d00"
              , "d01"
              , "d02"
              , "d03"
              , "d10"
              , "d11"
              , "d12"
              , "d13"
              , "d20"
              , "d21"
              , "d22"
              , "d23"
              , "d30"
              , "d31"
              , "d32"
              , "d33" ] ]
      , .set "dTX" (v "d03")
      , .set "dTY" (v "d13")
      , .set "dTZ" (v "d23")
      , .set "dTrace" (add (add (v "d00") (v "d11")) (v "d22"))
      , .if_
          [ ( gt (v "dTrace") (int 0)
            , [ .set "dS" (div (int 1) (mul (fn "SQRT" [add (v "dTrace") (int 1)]) (int 2)))
              , .set "dRX" (mul (sub (v "d21") (v "d12")) (v "dS"))
              , .set "dRY" (mul (sub (v "d02") (v "d20")) (v "dS"))
              , .set "dRZ" (mul (sub (v "d10") (v "d01")) (v "dS"))
              , .set "dRW" (div (int 1) (mul (v "dS") (int 4))) ])
          , ( and_ (gt (v "d00") (v "d11")) (gt (v "d00") (v "d22"))
            , [ .set "dS" (mul (int 2) (fn "SQRT" [sub (sub (add (int 1) (v "d00")) (v "d11")) (v "d22")]))
              , .set "dRX" (div (v "dS") (int 4))
              , .set "dRY" (div (add (v "d01") (v "d10")) (v "dS"))
              , .set "dRZ" (div (add (v "d02") (v "d20")) (v "dS"))
              , .set "dRW" (div (sub (v "d21") (v "d12")) (v "dS")) ])
          , ( gt (v "d11") (v "d22")
            , [ .set "dS" (mul (int 2) (fn "SQRT" [sub (sub (add (int 1) (v "d11")) (v "d00")) (v "d22")]))
              , .set "dRX" (div (add (v "d01") (v "d10")) (v "dS"))
              , .set "dRY" (div (v "dS") (int 4))
              , .set "dRZ" (div (add (v "d12") (v "d21")) (v "dS"))
              , .set "dRW" (div (sub (v "d02") (v "d20")) (v "dS")) ]) ]
          [ .set "dS" (mul (int 2) (fn "SQRT" [sub (sub (add (int 1) (v "d22")) (v "d00")) (v "d11")]))
          , .set "dRX" (div (add (v "d02") (v "d20")) (v "dS"))
          , .set "dRY" (div (add (v "d12") (v "d21")) (v "dS"))
          , .set "dRZ" (div (v "dS") (int 4))
          , .set "dRW" (div (sub (v "d10") (v "d01")) (v "dS")) ]
      , .set
          "dN"
          (fn
            "SQRT"
            [ add
                (add (add (mul (v "dRX") (v "dRX")) (mul (v "dRY") (v "dRY"))) (mul (v "dRZ") (v "dRZ")))
                (mul (v "dRW") (v "dRW")) ])
      , .set "dRX" (div (v "dRX") (v "dN"))
      , .set "dRY" (div (v "dRY") (v "dN"))
      , .set "dRZ" (div (v "dRZ") (v "dN"))
      , .set "dRW" (div (v "dRW") (v "dN"))
      , .set
          "dSX"
          (fn "SQRT" [add (add (mul (v "d00") (v "d00")) (mul (v "d10") (v "d10"))) (mul (v "d20") (v "d20"))])
      , .set
          "dSY"
          (fn "SQRT" [add (add (mul (v "d01") (v "d01")) (mul (v "d11") (v "d11"))) (mul (v "d21") (v "d21"))])
      , .set
          "dSZ"
          (fn "SQRT" [add (add (mul (v "d02") (v "d02")) (mul (v "d12") (v "d12"))) (mul (v "d22") (v "d22"))])
      , .update
          (table "RMTObject" (some "o"))
          []
          [ ("Transform_Position_dX", v "dTX")
          , ("Transform_Position_dY", v "dTY")
          , ("Transform_Position_dZ", v "dTZ")
          , ("Transform_Rotation_dX", v "dRX")
          , ("Transform_Rotation_dY", v "dRY")
          , ("Transform_Rotation_dZ", v "dRZ")
          , ("Transform_Rotation_dW", v "dRW")
          , ("Transform_Scale_dX", v "dSX")
          , ("Transform_Scale_dY", v "dSY")
          , ("Transform_Scale_dZ", v "dSZ") ]
          (some (eq (col "o" "ObjectHead_Self_twObjectIx") (v "twRMTObjectIx"))) ] }

def set_RMTObject_RMPObject_Close_repaired : Routine :=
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
                  "call_RMTObject_Event_RMPObject_Close"
                  [v "twRMTObjectIx", v "twRMPObjectIx_Close", v "bError", int 0]
              , .if_
                  [(eq (v "bError") (int 0), [.set "bCommit" (int 1)])]
                  [.call "call_Error" [neg (int 1), text "Failed to delete RMPObject", v "nError"]] ]) ]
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

def search_RMCObject_repaired : Routine :=
  { name := "search_RMCObject", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "dX" .double
      , input "dY" .double
      , input "dZ" .double
      , input "sText" (.varchar 48)
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["MVO_RMCOBJECT_TYPE_SATELLITE"] .int (some (int 18))
      , .declare ["bError"] .int (some (int 0))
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
                                , ( fn "POW" [dec "4.0", sub (cast_ (col "o" "Type_bType") .signed) (int 7)]
                                  , some "dFactor")
                                , (neg (int 1), some "dDistance") ]
                                (source := some (table "RMCObject" (some "o")))
                                (condition :=
                                    some
                                      (and_
                                        (and_
                                          (like
                                            (col "o" "Name_wsRMCObjectId")
                                            (collate (fn "CONCAT" [v "sText", text "%"]) "utf8mb4_unicode_ci"))
                                          (between
                                            (col "o" "Type_bType")
                                            (add (v "bType") (int 1))
                                            (v "MVO_RMCOBJECT_TYPE_SATELLITE")))
                                        (eq
                                          (fn
                                            "Descendant_C"
                                            [ int 71
                                            , v "twRMCObjectIx"
                                            , col "o" "ObjectHead_Self_wClass"
                                            , col "o" "ObjectHead_Self_twObjectIx" ])
                                          (int 1))))
                                (order :=
                                    [ ( mul
                                          (fn "POW" [dec "4.0", sub (cast_ (col "o" "Type_bType") .signed) (int 7)])
                                          (neg (int 1))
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
      , .set "nResult" (sub (sub (v "bCommit") (v "bError")) (int 1)) ] }

def search_RMTObject_repaired : Routine :=
  { name := "search_RMTObject", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMTObjectIx" .bigint
      , input "dX" .double
      , input "dY" .double
      , input "dZ" .double
      , input "sText" (.varchar 48)
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["MVO_RMTOBJECT_TYPE_COMMUNITY"] .int (some (int 9))
      , .declare ["bError"] .int (some (int 0))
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
                                , ( fn "POW" [dec "4.0", sub (cast_ (col "o" "Type_bType") .signed) (int 7)]
                                  , some "dFactor")
                                , ( fn
                                      "IF"
                                      [ gt (v "dHeight") (int 0)
                                      , fn
                                          "ArcLength"
                                          [ v "dRadius"
                                          , v "dX"
                                          , v "dY"
                                          , v "dZ"
                                          , col "m" "d03"
                                          , col "m" "d13"
                                          , col "m" "d23" ]
                                      , v "dRadius" ]
                                  , some "dDistance") ]
                                (source := some (table "RMTObject" (some "o")))
                                (joins :=
                                    [ ( table "RMTMatrix" (some "m")
                                      , eq (col "m" "bnMatrix") (col "o" "ObjectHead_Self_twObjectIx")) ])
                                (condition :=
                                    some
                                      (and_
                                        (and_
                                          (and_
                                            (like
                                              (col "o" "Name_wsRMTObjectId")
                                              (collate (fn "CONCAT" [v "sText", text "%"]) "utf8mb4_unicode_ci"))
                                            (or_
                                              (between
                                                (col "o" "Type_bType")
                                                (add (v "bType") (int 1))
                                                (v "MVO_RMTOBJECT_TYPE_COMMUNITY"))
                                              (eq (col "o" "Type_bType") (int 11))))
                                          (eq
                                            (fn
                                              "Descendant_T"
                                              [ int 72
                                              , v "twRMTObjectIx"
                                              , col "o" "ObjectHead_Self_wClass"
                                              , col "o" "ObjectHead_Self_twObjectIx" ])
                                            (int 1)))
                                        (ne (col "o" "ObjectHead_Self_twObjectIx") (v "twRMTObjectIx"))))
                                (order :=
                                    [ ( mul
                                          (fn "POW" [dec "4.0", sub (cast_ (col "o" "Type_bType") .signed) (int 7)])
                                          (fn
                                            "IF"
                                            [ gt (v "dHeight") (int 0)
                                            , fn
                                                "ArcLength"
                                                [ v "dRadius"
                                                , v "dX"
                                                , v "dY"
                                                , v "dZ"
                                                , col "m" "d03"
                                                , col "m" "d13"
                                                , col "m" "d23" ]
                                            , v "dRadius" ])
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
                              , (sub (col "r" "nOrder") (int 1), some "nOrder")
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
                              , (sub (col "x" "nOrder") (int 1), some "nOrder")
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
      , .set "nResult" (sub (sub (v "bCommit") (v "bError")) (int 1))
      , .drop_temporary "Result" ] }

def Format_Double_repaired : Routine :=
  { name := "Format_Double", kind := .function,
    parameters := [input "d" .double],
    returns := some (.varchar 32),
    body :=
      [ .declare ["nDigit"] .int (some (int 15))
      , .declare
          ["sResult"]
          (.varchar 32)
          (some
            (fn "Format_Digits" [v "d", fn "IF" [gt (fn "ABS" [v "d"]) (real "1.7976931348623e308"), int 17, int 15]]))
      , .if_ [(gt (fn "ABS" [v "d"]) (real "1.7976931348623e308"), [.return_ (v "sResult")])] []
      , .while_
          (and_ (lt (v "nDigit") (int 17)) (ne (add (v "sResult") (int 0)) (v "d")))
          [.set "nDigit" (add (v "nDigit") (int 1)), .set "sResult" (fn "Format_Digits" [v "d", v "nDigit"])]
      , .return_ (v "sResult") ] }

/-- The routines that differ from stock with every decided change made. -/
def repaired_routines : List Routine :=
  [ set_RMRoot_Owner_repaired
  , call_Event_Push_repaired
  , call_RMRoot_Event_RMTObject_Close_repaired
  , call_RMTMatrix_Relative_repaired
  , set_RMTObject_RMPObject_Close_repaired
  , search_RMCObject_repaired
  , search_RMTObject_repaired
  , Format_Double_repaired ]

def search_RMCObject_without_search_collation : Routine :=
  { name := "search_RMCObject", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMCObjectIx" .bigint
      , input "dX" .double
      , input "dY" .double
      , input "dZ" .double
      , input "sText" (.varchar 48)
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["MVO_RMCOBJECT_TYPE_SATELLITE"] .int (some (int 18))
      , .declare ["bError"] .int (some (int 0))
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
                                , ( fn "POW" [dec "4.0", sub (cast_ (col "o" "Type_bType") .signed) (int 7)]
                                  , some "dFactor")
                                , (neg (int 1), some "dDistance") ]
                                (source := some (table "RMCObject" (some "o")))
                                (condition :=
                                    some
                                      (and_
                                        (and_
                                          (like (col "o" "Name_wsRMCObjectId") (fn "CONCAT" [v "sText", text "%"]))
                                          (between
                                            (col "o" "Type_bType")
                                            (add (v "bType") (int 1))
                                            (v "MVO_RMCOBJECT_TYPE_SATELLITE")))
                                        (eq
                                          (fn
                                            "Descendant_C"
                                            [ int 71
                                            , v "twRMCObjectIx"
                                            , col "o" "ObjectHead_Self_wClass"
                                            , col "o" "ObjectHead_Self_twObjectIx" ])
                                          (int 1))))
                                (order :=
                                    [ ( mul
                                          (fn "POW" [dec "4.0", sub (cast_ (col "o" "Type_bType") .signed) (int 7)])
                                          (neg (int 1))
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
      , .set "nResult" (sub (sub (v "bCommit") (v "bError")) (int 1)) ] }

def search_RMTObject_without_search_collation : Routine :=
  { name := "search_RMTObject", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMTObjectIx" .bigint
      , input "dX" .double
      , input "dY" .double
      , input "dZ" .double
      , input "sText" (.varchar 48)
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["MVO_RMTOBJECT_TYPE_COMMUNITY"] .int (some (int 9))
      , .declare ["bError"] .int (some (int 0))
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
                                , ( fn "POW" [dec "4.0", sub (cast_ (col "o" "Type_bType") .signed) (int 7)]
                                  , some "dFactor")
                                , ( fn
                                      "IF"
                                      [ gt (v "dHeight") (int 0)
                                      , fn
                                          "ArcLength"
                                          [ v "dRadius"
                                          , v "dX"
                                          , v "dY"
                                          , v "dZ"
                                          , col "m" "d03"
                                          , col "m" "d13"
                                          , col "m" "d23" ]
                                      , v "dRadius" ]
                                  , some "dDistance") ]
                                (source := some (table "RMTObject" (some "o")))
                                (joins :=
                                    [ ( table "RMTMatrix" (some "m")
                                      , eq (col "m" "bnMatrix") (col "o" "ObjectHead_Self_twObjectIx")) ])
                                (condition :=
                                    some
                                      (and_
                                        (and_
                                          (and_
                                            (like (col "o" "Name_wsRMTObjectId") (fn "CONCAT" [v "sText", text "%"]))
                                            (or_
                                              (between
                                                (col "o" "Type_bType")
                                                (add (v "bType") (int 1))
                                                (v "MVO_RMTOBJECT_TYPE_COMMUNITY"))
                                              (eq (col "o" "Type_bType") (int 11))))
                                          (eq
                                            (fn
                                              "Descendant_T"
                                              [ int 72
                                              , v "twRMTObjectIx"
                                              , col "o" "ObjectHead_Self_wClass"
                                              , col "o" "ObjectHead_Self_twObjectIx" ])
                                            (int 1)))
                                        (ne (col "o" "ObjectHead_Self_twObjectIx") (v "twRMTObjectIx"))))
                                (order :=
                                    [ ( mul
                                          (fn "POW" [dec "4.0", sub (cast_ (col "o" "Type_bType") .signed) (int 7)])
                                          (fn
                                            "IF"
                                            [ gt (v "dHeight") (int 0)
                                            , fn
                                                "ArcLength"
                                                [ v "dRadius"
                                                , v "dX"
                                                , v "dY"
                                                , v "dZ"
                                                , col "m" "d03"
                                                , col "m" "d13"
                                                , col "m" "d23" ]
                                            , v "dRadius" ])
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
                              , (sub (col "r" "nOrder") (int 1), some "nOrder")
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
                              , (sub (col "x" "nOrder") (int 1), some "nOrder")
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
      , .set "nResult" (sub (sub (v "bCommit") (v "bError")) (int 1))
      , .drop_temporary "Result" ] }

def search_RMTObject_without_search_order_base : Routine :=
  { name := "search_RMTObject", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMTObjectIx" .bigint
      , input "dX" .double
      , input "dY" .double
      , input "dZ" .double
      , input "sText" (.varchar 48)
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["MVO_RMTOBJECT_TYPE_COMMUNITY"] .int (some (int 9))
      , .declare ["bError"] .int (some (int 0))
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
                                , ( fn "POW" [dec "4.0", sub (cast_ (col "o" "Type_bType") .signed) (int 7)]
                                  , some "dFactor")
                                , ( fn
                                      "IF"
                                      [ gt (v "dHeight") (int 0)
                                      , fn
                                          "ArcLength"
                                          [ v "dRadius"
                                          , v "dX"
                                          , v "dY"
                                          , v "dZ"
                                          , col "m" "d03"
                                          , col "m" "d13"
                                          , col "m" "d23" ]
                                      , v "dRadius" ]
                                  , some "dDistance") ]
                                (source := some (table "RMTObject" (some "o")))
                                (joins :=
                                    [ ( table "RMTMatrix" (some "m")
                                      , eq (col "m" "bnMatrix") (col "o" "ObjectHead_Self_twObjectIx")) ])
                                (condition :=
                                    some
                                      (and_
                                        (and_
                                          (and_
                                            (like
                                              (col "o" "Name_wsRMTObjectId")
                                              (collate (fn "CONCAT" [v "sText", text "%"]) "utf8mb4_unicode_ci"))
                                            (or_
                                              (between
                                                (col "o" "Type_bType")
                                                (add (v "bType") (int 1))
                                                (v "MVO_RMTOBJECT_TYPE_COMMUNITY"))
                                              (eq (col "o" "Type_bType") (int 11))))
                                          (eq
                                            (fn
                                              "Descendant_T"
                                              [ int 72
                                              , v "twRMTObjectIx"
                                              , col "o" "ObjectHead_Self_wClass"
                                              , col "o" "ObjectHead_Self_twObjectIx" ])
                                            (int 1)))
                                        (ne (col "o" "ObjectHead_Self_twObjectIx") (v "twRMTObjectIx"))))
                                (order :=
                                    [ ( mul
                                          (fn "POW" [dec "4.0", sub (cast_ (col "o" "Type_bType") .signed) (int 7)])
                                          (fn
                                            "IF"
                                            [ gt (v "dHeight") (int 0)
                                            , fn
                                                "ArcLength"
                                                [ v "dRadius"
                                                , v "dX"
                                                , v "dY"
                                                , v "dZ"
                                                , col "m" "d03"
                                                , col "m" "d13"
                                                , col "m" "d23" ]
                                            , v "dRadius" ])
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
      , .set "nResult" (sub (sub (v "bCommit") (v "bError")) (int 1))
      , .drop_temporary "Result" ] }

def search_RMTObject_without_search_not_itself : Routine :=
  { name := "search_RMTObject", kind := .procedure,
    parameters :=
      [ input "sIPAddress" (.varchar 16)
      , input "twRPersonaIx" .bigint
      , input "twRMTObjectIx" .bigint
      , input "dX" .double
      , input "dY" .double
      , input "dZ" .double
      , input "sText" (.varchar 48)
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["MVO_RMTOBJECT_TYPE_COMMUNITY"] .int (some (int 9))
      , .declare ["bError"] .int (some (int 0))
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
                                , ( fn "POW" [dec "4.0", sub (cast_ (col "o" "Type_bType") .signed) (int 7)]
                                  , some "dFactor")
                                , ( fn
                                      "IF"
                                      [ gt (v "dHeight") (int 0)
                                      , fn
                                          "ArcLength"
                                          [ v "dRadius"
                                          , v "dX"
                                          , v "dY"
                                          , v "dZ"
                                          , col "m" "d03"
                                          , col "m" "d13"
                                          , col "m" "d23" ]
                                      , v "dRadius" ]
                                  , some "dDistance") ]
                                (source := some (table "RMTObject" (some "o")))
                                (joins :=
                                    [ ( table "RMTMatrix" (some "m")
                                      , eq (col "m" "bnMatrix") (col "o" "ObjectHead_Self_twObjectIx")) ])
                                (condition :=
                                    some
                                      (and_
                                        (and_
                                          (like
                                            (col "o" "Name_wsRMTObjectId")
                                            (collate (fn "CONCAT" [v "sText", text "%"]) "utf8mb4_unicode_ci"))
                                          (or_
                                            (between
                                              (col "o" "Type_bType")
                                              (add (v "bType") (int 1))
                                              (v "MVO_RMTOBJECT_TYPE_COMMUNITY"))
                                            (eq (col "o" "Type_bType") (int 11))))
                                        (eq
                                          (fn
                                            "Descendant_T"
                                            [ int 72
                                            , v "twRMTObjectIx"
                                            , col "o" "ObjectHead_Self_wClass"
                                            , col "o" "ObjectHead_Self_twObjectIx" ])
                                          (int 1))))
                                (order :=
                                    [ ( mul
                                          (fn "POW" [dec "4.0", sub (cast_ (col "o" "Type_bType") .signed) (int 7)])
                                          (fn
                                            "IF"
                                            [ gt (v "dHeight") (int 0)
                                            , fn
                                                "ArcLength"
                                                [ v "dRadius"
                                                , v "dX"
                                                , v "dY"
                                                , v "dZ"
                                                , col "m" "d03"
                                                , col "m" "d13"
                                                , col "m" "d23" ]
                                            , v "dRadius" ])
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
                              , (sub (col "r" "nOrder") (int 1), some "nOrder")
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
                              , (sub (col "x" "nOrder") (int 1), some "nOrder")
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
      , .set "nResult" (sub (sub (v "bCommit") (v "bError")) (int 1))
      , .drop_temporary "Result" ] }

/-- For each group of changes, the routines that differ from `repaired_routines` when it is left out. -/
def without : List (String × List Routine) :=
  [ ("owner", [set_RMRoot_Owner, call_Event_Push])
  , ("close_event_type", [call_RMRoot_Event_RMTObject_Close])
  , ("relative_cells", [call_RMTMatrix_Relative])
  , ("physical_close", [set_RMTObject_RMPObject_Close])
  , ("search", [search_RMCObject, search_RMTObject])
  , ("search_collation", [search_RMCObject_without_search_collation, search_RMTObject_without_search_collation])
  , ("search_order_base", [search_RMTObject_without_search_order_base])
  , ("search_not_itself", [search_RMTObject_without_search_not_itself])
  , ("format_double_largest", [Format_Double]) ]

end SpatialFabric.Stock
