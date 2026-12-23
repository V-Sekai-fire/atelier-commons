/-
 * StockTables.lean
 *
 * This source file is part of the V-Sekai fork of FoundationDB.
 *
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 *
 * Transcribed from MetaversalCorp/MSF_Map_Db at commit 8fd13614cf66a068da11f2593d7a855050b74df7,
 * Copyright 2025 Metaversal Corporation, licensed under the Apache License, Version 2.0. The SQL files
 * transcribed:
 * MySQL/Tables/Admin.sql, MySQL/Tables/RMCObject.sql, MySQL/Tables/RMEvent.sql, MySQL/Tables/RMPObject.sql,
 * MySQL/Tables/RMRoot.sql, MySQL/Tables/RMTMatrix.sql, MySQL/Tables/RMTObject.sql, MySQL/Tables/Version.sql,
 * MySQL/Version/000-Initialize_database.sql, MySQL/Version/002-Rename_tmStart_to_tmOrigin.sql,
 * MySQL/Version/003-Convert_to_Z_up.sql.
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
# The stock tables

The tables the reached routines read and write, as `Tables/` declares them and the three version scripts
leave them: `RMCObject`'s `Orbit_Spin_tmPeriod` and `Orbit_Spin_tmStart` are `Orbit_Spin_dttxPeriod` and
`Orbit_Spin_dttxOrigin` after versions 2 and 3. Secondary indexes are left out: nothing here reads through
one. A `DATETIME` column that defaults to the time of the insert holds the text of its default instead.

`seed` is what the version scripts put in an empty database, as far as these tables go: persona 1 in
`Admin`, and root 1.
-/
namespace SpatialFabric.Stock

def Admin_table : String × Table :=
  ( "Admin"
  , { columns :=
        [ column "twRPersonaIx" .bigint (not_null := true) (primary_key := true) ] } )

def RMCObject_table : String × Table :=
  ( "RMCObject"
  , { columns :=
        [ column "ObjectHead_Parent_wClass" .smallint (not_null := true)
        , column "ObjectHead_Parent_twObjectIx" .bigint (not_null := true)
        , column "ObjectHead_Self_wClass" .smallint (not_null := true)
        , column "ObjectHead_Self_twObjectIx" .bigint (not_null := true) (auto_increment := true) (primary_key := true)
        , column "ObjectHead_twEventIz" .bigint (not_null := true)
        , column "ObjectHead_wFlags" .smallint (not_null := true)
        , column "Name_wsRMCObjectId" (.varchar 48) (not_null := true)
        , column "Type_bType" .tinyint_unsigned (not_null := true)
        , column "Type_bSubtype" .tinyint_unsigned (not_null := true)
        , column "Type_bFiction" .tinyint_unsigned (not_null := true)
        , column "Owner_twRPersonaIx" .bigint (not_null := true)
        , column "Resource_qwResource" .bigint (not_null := true)
        , column "Resource_sName" (.varchar 48) (not_null := true) (default := some "")
        , column "Resource_sReference" (.varchar 128) (not_null := true) (default := some "")
        , column "Transform_Position_dX" .double (not_null := true)
        , column "Transform_Position_dY" .double (not_null := true)
        , column "Transform_Position_dZ" .double (not_null := true)
        , column "Transform_Rotation_dX" .double (not_null := true)
        , column "Transform_Rotation_dY" .double (not_null := true)
        , column "Transform_Rotation_dZ" .double (not_null := true)
        , column "Transform_Rotation_dW" .double (not_null := true)
        , column "Transform_Scale_dX" .double (not_null := true)
        , column "Transform_Scale_dY" .double (not_null := true)
        , column "Transform_Scale_dZ" .double (not_null := true)
        , column "Orbit_Spin_dttxPeriod" .bigint (not_null := true)
        , column "Orbit_Spin_dttxOrigin" .bigint (not_null := true)
        , column "Orbit_Spin_dA" .double (not_null := true)
        , column "Orbit_Spin_dB" .double (not_null := true)
        , column "Bound_dX" .double (not_null := true)
        , column "Bound_dY" .double (not_null := true)
        , column "Bound_dZ" .double (not_null := true)
        , column "Properties_fMass" .float (not_null := true)
        , column "Properties_fGravity" .float (not_null := true)
        , column "Properties_fColor" .float (not_null := true)
        , column "Properties_fBrightness" .float (not_null := true)
        , column "Properties_fReflectivity" .float (not_null := true) ] } )

def RMCObjectLog_table : String × Table :=
  ( "RMCObjectLog"
  , { columns :=
        [ column "dtCreated" .datetime (not_null := true) (default := some "CURRENT_TIMESTAMP")
        , column "twLogIx" .bigint (not_null := true) (auto_increment := true) (primary_key := true)
        , column "bOp" .tinyint_unsigned (not_null := true)
        , column "dwIPAddress" (.binary 4) (not_null := true)
        , column "twRPersonaIx" .bigint (not_null := true)
        , column "twRMCObjectIx" .bigint (not_null := true) ] } )

def RMEvent_table : String × Table :=
  ( "RMEvent"
  , { columns :=
        [ column "twEventIx" .bigint (not_null := true) (auto_increment := true) (primary_key := true)
        , column "sType" (.varchar 32) (not_null := true)
        , column "Self_wClass" .tinyint_unsigned (not_null := true)
        , column "Self_twObjectIx" .bigint (not_null := true)
        , column "Child_wClass" .tinyint_unsigned (not_null := true)
        , column "Child_twObjectIx" .bigint (not_null := true)
        , column "wFlags" .smallint (not_null := true)
        , column "twEventIz" .bigint (not_null := true)
        , column "sJSON_Object" .text (not_null := true)
        , column "sJSON_Child" .text (not_null := true)
        , column "sJSON_Change" .text (not_null := true) ] } )

def RMPObject_table : String × Table :=
  ( "RMPObject"
  , { columns :=
        [ column "ObjectHead_Parent_wClass" .smallint (not_null := true)
        , column "ObjectHead_Parent_twObjectIx" .bigint (not_null := true)
        , column "ObjectHead_Self_wClass" .smallint (not_null := true)
        , column "ObjectHead_Self_twObjectIx" .bigint (not_null := true) (auto_increment := true) (primary_key := true)
        , column "ObjectHead_twEventIz" .bigint (not_null := true)
        , column "ObjectHead_wFlags" .smallint (not_null := true)
        , column "Name_wsRMPObjectId" (.varchar 48) (not_null := true) (default := some "")
        , column "Type_bType" .tinyint_unsigned (not_null := true)
        , column "Type_bSubtype" .tinyint_unsigned (not_null := true)
        , column "Type_bFiction" .tinyint_unsigned (not_null := true)
        , column "Type_bMovable" .tinyint_unsigned (not_null := true)
        , column "Owner_twRPersonaIx" .bigint (not_null := true)
        , column "Resource_qwResource" .bigint (not_null := true)
        , column "Resource_sName" (.varchar 48) (not_null := true) (default := some "")
        , column "Resource_sReference" (.varchar 128) (not_null := true) (default := some "")
        , column "Transform_Position_dX" .double (not_null := true)
        , column "Transform_Position_dY" .double (not_null := true)
        , column "Transform_Position_dZ" .double (not_null := true)
        , column "Transform_Rotation_dX" .double (not_null := true)
        , column "Transform_Rotation_dY" .double (not_null := true)
        , column "Transform_Rotation_dZ" .double (not_null := true)
        , column "Transform_Rotation_dW" .double (not_null := true)
        , column "Transform_Scale_dX" .double (not_null := true)
        , column "Transform_Scale_dY" .double (not_null := true)
        , column "Transform_Scale_dZ" .double (not_null := true)
        , column "Bound_dX" .double (not_null := true)
        , column "Bound_dY" .double (not_null := true)
        , column "Bound_dZ" .double (not_null := true) ] } )

def RMPObjectLog_table : String × Table :=
  ( "RMPObjectLog"
  , { columns :=
        [ column "dtCreated" .datetime (not_null := true) (default := some "CURRENT_TIMESTAMP")
        , column "twLogIx" .bigint (not_null := true) (auto_increment := true) (primary_key := true)
        , column "bOp" .tinyint_unsigned (not_null := true)
        , column "dwIPAddress" (.binary 4) (not_null := true)
        , column "twRPersonaIx" .bigint (not_null := true)
        , column "twRMPObjectIx" .bigint (not_null := true) ] } )

def RMRoot_table : String × Table :=
  ( "RMRoot"
  , { columns :=
        [ column "ObjectHead_Parent_wClass" .smallint (not_null := true)
        , column "ObjectHead_Parent_twObjectIx" .bigint (not_null := true)
        , column "ObjectHead_Self_wClass" .smallint (not_null := true)
        , column "ObjectHead_Self_twObjectIx" .bigint (not_null := true) (auto_increment := true) (primary_key := true)
        , column "ObjectHead_twEventIz" .bigint (not_null := true)
        , column "ObjectHead_wFlags" .smallint (not_null := true)
        , column "Name_wsRMRootId" (.varchar 48) (not_null := true)
        , column "Owner_twRPersonaIx" .bigint (not_null := true) ] } )

def RMRootLog_table : String × Table :=
  ( "RMRootLog"
  , { columns :=
        [ column "dtCreated" .datetime (not_null := true) (default := some "CURRENT_TIMESTAMP")
        , column "twLogIx" .bigint (not_null := true) (auto_increment := true) (primary_key := true)
        , column "bOp" .tinyint_unsigned (not_null := true)
        , column "dwIPAddress" (.binary 4) (not_null := true)
        , column "twRPersonaIx" .bigint (not_null := true)
        , column "twRMRootIx" .bigint (not_null := true) ] } )

def RMTSubsurface_table : String × Table :=
  ( "RMTSubsurface"
  , { columns :=
        [ column "twRMTObjectIx" .bigint (not_null := true) (primary_key := true)
        , column "tnGeometry" .tinyint_unsigned (not_null := true)
        , column "dA" .double (not_null := true)
        , column "dB" .double (not_null := true)
        , column "dC" .double (not_null := true) ] } )

def RMTMatrix_table : String × Table :=
  ( "RMTMatrix"
  , { columns :=
        [ column "bnMatrix" .bigint (not_null := true) (primary_key := true)
        , column "d00" .double (not_null := true) (default := some "1")
        , column "d01" .double (not_null := true) (default := some "0")
        , column "d02" .double (not_null := true) (default := some "0")
        , column "d03" .double (not_null := true) (default := some "0")
        , column "d10" .double (not_null := true) (default := some "0")
        , column "d11" .double (not_null := true) (default := some "1")
        , column "d12" .double (not_null := true) (default := some "0")
        , column "d13" .double (not_null := true) (default := some "0")
        , column "d20" .double (not_null := true) (default := some "0")
        , column "d21" .double (not_null := true) (default := some "0")
        , column "d22" .double (not_null := true) (default := some "1")
        , column "d23" .double (not_null := true) (default := some "0")
        , column "d30" .double (not_null := true) (default := some "0")
        , column "d31" .double (not_null := true) (default := some "0")
        , column "d32" .double (not_null := true) (default := some "0")
        , column "d33" .double (not_null := true) (default := some "1") ] } )

def RMTObject_table : String × Table :=
  ( "RMTObject"
  , { columns :=
        [ column "ObjectHead_Parent_wClass" .smallint (not_null := true)
        , column "ObjectHead_Parent_twObjectIx" .bigint (not_null := true)
        , column "ObjectHead_Self_wClass" .smallint (not_null := true)
        , column "ObjectHead_Self_twObjectIx" .bigint (not_null := true) (auto_increment := true) (primary_key := true)
        , column "ObjectHead_twEventIz" .bigint (not_null := true)
        , column "ObjectHead_wFlags" .smallint (not_null := true)
        , column "Name_wsRMTObjectId" (.varchar 48) (not_null := true)
        , column "Type_bType" .tinyint_unsigned (not_null := true)
        , column "Type_bSubtype" .tinyint_unsigned (not_null := true)
        , column "Type_bFiction" .tinyint_unsigned (not_null := true)
        , column "Owner_twRPersonaIx" .bigint (not_null := true)
        , column "Resource_qwResource" .bigint (not_null := true)
        , column "Resource_sName" (.varchar 48) (not_null := true) (default := some "")
        , column "Resource_sReference" (.varchar 128) (not_null := true) (default := some "")
        , column "Transform_Position_dX" .double (not_null := true)
        , column "Transform_Position_dY" .double (not_null := true)
        , column "Transform_Position_dZ" .double (not_null := true)
        , column "Transform_Rotation_dX" .double (not_null := true)
        , column "Transform_Rotation_dY" .double (not_null := true)
        , column "Transform_Rotation_dZ" .double (not_null := true)
        , column "Transform_Rotation_dW" .double (not_null := true)
        , column "Transform_Scale_dX" .double (not_null := true)
        , column "Transform_Scale_dY" .double (not_null := true)
        , column "Transform_Scale_dZ" .double (not_null := true)
        , column "Bound_dX" .double (not_null := true)
        , column "Bound_dY" .double (not_null := true)
        , column "Bound_dZ" .double (not_null := true)
        , column "Properties_bLockToGround" .tinyint_unsigned (not_null := true)
        , column "Properties_bYouth" .tinyint_unsigned (not_null := true)
        , column "Properties_bAdult" .tinyint_unsigned (not_null := true)
        , column "Properties_bAvatar" .tinyint_unsigned (not_null := true) ] } )

def RMTObjectLog_table : String × Table :=
  ( "RMTObjectLog"
  , { columns :=
        [ column "dtCreated" .datetime (not_null := true) (default := some "CURRENT_TIMESTAMP")
        , column "twLogIx" .bigint (not_null := true) (auto_increment := true) (primary_key := true)
        , column "bOp" .tinyint_unsigned (not_null := true)
        , column "dwIPAddress" (.binary 4) (not_null := true)
        , column "twRPersonaIx" .bigint (not_null := true)
        , column "twRMTObjectIx" .bigint (not_null := true) ] } )

def stock_tables : List (String × Table) :=
  [Admin_table, RMCObject_table, RMCObjectLog_table, RMEvent_table, RMPObject_table, RMPObjectLog_table, RMRoot_table, RMRootLog_table, RMTSubsurface_table, RMTMatrix_table, RMTObject_table, RMTObjectLog_table]

/-- What `Version/000-Initialize_database.sql` puts in these tables: persona 1 is an administrator, and root 1 is
named `Root`, owned by persona 1, under parent class 52, index 1, with its counter at 0 and its flags 32. -/
def seed : Database :=
  { tables := stock_tables.map fun (name, held) =>
      if name == "Admin" then (name, { held with rows := [[.int 1]] })
      else if name == "RMRoot" then
        (name, { held with
          rows := [[.int 52, .int 1, .int 70, .int 1, .int 0, .int 32, .str "Root", .int 1]], next := 2 })
      else (name, held) }

end SpatialFabric.Stock
