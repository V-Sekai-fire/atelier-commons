/-
 * StockMatrix.lean
 *
 * This source file is part of the V-Sekai fork of FoundationDB.
 *
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 *
 * Transcribed from MetaversalCorp/MSF_Map_Db at commit 8fd13614cf66a068da11f2593d7a855050b74df7,
 * Copyright 2025 Metaversal Corporation, licensed under the Apache License, Version 2.0. The SQL files
 * transcribed:
 * MySQL/Procedures/RMTMatrix/call_RMTMatrix_Car.sql, MySQL/Procedures/RMTMatrix/call_RMTMatrix_Cyl.sql,
 * MySQL/Procedures/RMTMatrix/call_RMTMatrix_Geo.sql, MySQL/Procedures/RMTMatrix/call_RMTMatrix_Inverse.sql,
 * MySQL/Procedures/RMTMatrix/call_RMTMatrix_Mult.sql, MySQL/Procedures/RMTMatrix/call_RMTMatrix_Nul.sql,
 * MySQL/Procedures/RMTMatrix/call_RMTMatrix_Relative.sql, MySQL/Procedures/RMTMatrix/call_RMTMatrix_Rotate.sql,
 * MySQL/Procedures/RMTMatrix/call_RMTMatrix_Scale.sql, MySQL/Procedures/RMTMatrix/call_RMTMatrix_Translate.sql.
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
# The stock procedures of `RMTMatrix`.

Each stock routine the service's actions reach, as a value of the syntax of `StockSql`: the same name,
the same parameters, and the same statements in the same order. Nothing is repaired: a call with too few
arguments, two cells read in exchanged order, a variable left NULL and then tested, are all here as the
stock text has them. Comments and layout are not carried over.

The text below was written by a reader of the SQL, kept outside this tree, that stops at any construct it
does not know. It is not to be edited by hand: a change here is a change to what stock is said to do.
-/
namespace SpatialFabric.Stock

set_option maxRecDepth 4096

def call_RMTMatrix_Car : Routine :=
  { name := "call_RMTMatrix_Car", kind := .procedure,
    parameters :=
      [ input "twRMTObjectIx" .bigint
      , input "dX" .double
      , input "dY" .double
      , input "dZ" .double
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMTMATRIX_COORD_CAR"] .int (some (int 1))
      , .insert
          "RMTSubsurface"
          ["twRMTObjectIx", "tnGeometry", "dA", "dB", "dC"]
          (.rows [[v "twRMTObjectIx", v "RMTMATRIX_COORD_CAR", v "dX", v "dY", v "dZ"]])
      , .insert
          "RMTMatrix"
          [ "bnMatrix"
          , "d00"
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
          , "d33" ]
          (.rows
            [ [ v "twRMTObjectIx"
              , int 1
              , int 0
              , int 0
              , v "dX"
              , int 0
              , int 1
              , int 0
              , v "dY"
              , int 0
              , int 0
              , int 1
              , v "dZ"
              , int 0
              , int 0
              , int 0
              , int 1 ] ])
      , .insert "RMTMatrix" ["bnMatrix"] (.rows [[sub (int 0) (v "twRMTObjectIx")]])
      , .call "call_RMTMatrix_Inverse" [v "twRMTObjectIx", v "nResult"] ] }

def call_RMTMatrix_Cyl : Routine :=
  { name := "call_RMTMatrix_Cyl", kind := .procedure,
    parameters :=
      [ input "twRMTObjectIx" .bigint
      , input "dTheta" .double
      , input "dHeight" .double
      , input "dRadius" .double
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMTMATRIX_COORD_CYL"] .int (some (int 2))
      , .declare ["dThe"] .double (some (fn "RADIANS" [v "dTheta"]))
      , .declare ["dRad"] .double (some (v "dRadius"))
      , .declare ["dOI"] .double (some (int 1))
      , .declare ["dCThe"] .double (some (fn "COS" [v "dThe"]))
      , .declare ["dSThe"] .double (some (fn "SIN" [v "dThe"]))
      , .if_
          [ ( lt (v "dRad") (int 0)
            , [.set "dRad" (mul (v "dRad") (neg (int 1))), .set "dOI" (mul (v "dOI") (neg (int 1)))]) ]
          []
      , .set "nResult" (int 0)
      , .insert
          "RMTSubsurface"
          ["twRMTObjectIx", "tnGeometry", "dA", "dB", "dC"]
          (.rows [[v "twRMTObjectIx", v "RMTMATRIX_COORD_CYL", v "dTheta", v "dHeight", v "dRadius"]])
      , .insert
          "RMTMatrix"
          [ "bnMatrix"
          , "d00"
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
          , "d33" ]
          (.rows
            [ [ v "twRMTObjectIx"
              , mul (v "dOI") (neg (v "dSThe"))
              , int 0
              , mul (v "dOI") (v "dCThe")
              , mul (v "dRad") (v "dCThe")
              , mul (v "dOI") (v "dCThe")
              , int 0
              , mul (v "dOI") (v "dSThe")
              , mul (v "dRad") (v "dSThe")
              , int 0
              , int 1
              , int 0
              , v "dHeight"
              , int 0
              , int 0
              , int 0
              , int 1 ] ])
      , .insert "RMTMatrix" ["bnMatrix"] (.rows [[sub (int 0) (v "twRMTObjectIx")]])
      , .call "call_RMTMatrix_Inverse" [v "twRMTObjectIx", v "nResult"] ] }

def call_RMTMatrix_Geo : Routine :=
  { name := "call_RMTMatrix_Geo", kind := .procedure,
    parameters :=
      [ input "twRMTObjectIx" .bigint
      , input "dLatitude" .double
      , input "dLongitude" .double
      , input "dRadius" .double
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["RMTMATRIX_COORD_GEO"] .int (some (int 3))
      , .declare ["dLat"] .double (some (fn "RADIANS" [v "dLatitude"]))
      , .declare ["dLon"] .double (some (fn "RADIANS" [v "dLongitude"]))
      , .declare ["dRad"] .double (some (v "dRadius"))
      , .declare ["dOI"] .double (some (int 1))
      , .declare ["dCLat"] .double (some (fn "COS" [v "dLat"]))
      , .declare ["dSLat"] .double (some (fn "SIN" [v "dLat"]))
      , .declare ["dCLon"] .double (some (fn "COS" [v "dLon"]))
      , .declare ["dSLon"] .double (some (fn "SIN" [v "dLon"]))
      , .if_
          [ ( lt (v "dRad") (int 0)
            , [.set "dRad" (mul (v "dRad") (neg (int 1))), .set "dOI" (mul (v "dOI") (neg (int 1)))]) ]
          []
      , .set "nResult" (int 0)
      , .insert
          "RMTSubsurface"
          ["twRMTObjectIx", "tnGeometry", "dA", "dB", "dC"]
          (.rows [[v "twRMTObjectIx", v "RMTMATRIX_COORD_GEO", v "dLatitude", v "dLongitude", v "dRadius"]])
      , .insert
          "RMTMatrix"
          [ "bnMatrix"
          , "d00"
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
          , "d33" ]
          (.rows
            [ [ v "twRMTObjectIx"
              , mul (v "dOI") (neg (v "dSLon"))
              , mul (neg (v "dSLat")) (v "dCLon")
              , mul (mul (v "dOI") (v "dCLat")) (v "dCLon")
              , mul (mul (v "dRad") (v "dCLat")) (v "dCLon")
              , mul (v "dOI") (v "dCLon")
              , mul (neg (v "dSLat")) (v "dSLon")
              , mul (mul (v "dOI") (v "dCLat")) (v "dSLon")
              , mul (mul (v "dRad") (v "dCLat")) (v "dSLon")
              , int 0
              , v "dCLat"
              , mul (v "dOI") (v "dSLat")
              , mul (v "dRad") (v "dSLat")
              , int 0
              , int 0
              , int 0
              , int 1 ] ])
      , .insert "RMTMatrix" ["bnMatrix"] (.rows [[sub (int 0) (v "twRMTObjectIx")]])
      , .call "call_RMTMatrix_Inverse" [v "twRMTObjectIx", v "nResult"] ] }

def call_RMTMatrix_Inverse : Routine :=
  { name := "call_RMTMatrix_Inverse", kind := .procedure,
    parameters := [input "bnMatrix" .bigint, output "nResult" .int],
    returns := none,
    body :=
      [ .declare ["d00"] .double none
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
      , .declare ["s0"] .double none
      , .declare ["s1"] .double none
      , .declare ["s2"] .double none
      , .declare ["s3"] .double none
      , .declare ["s4"] .double none
      , .declare ["s5"] .double none
      , .declare ["c0"] .double none
      , .declare ["c1"] .double none
      , .declare ["c2"] .double none
      , .declare ["c3"] .double none
      , .declare ["c4"] .double none
      , .declare ["c5"] .double none
      , .declare ["dDeterminant"] .double none
      , .declare ["dDeterminant_"] .double none
      , .set "nResult" (int 0)
      , .select_into
          (plain
            (select
              [ (col "m" "d00", none)
              , (col "m" "d01", none)
              , (col "m" "d02", none)
              , (col "m" "d03", none)
              , (col "m" "d10", none)
              , (col "m" "d11", none)
              , (col "m" "d12", none)
              , (col "m" "d13", none)
              , (col "m" "d20", none)
              , (col "m" "d21", none)
              , (col "m" "d22", none)
              , (col "m" "d23", none)
              , (col "m" "d30", none)
              , (col "m" "d31", none)
              , (col "m" "d32", none)
              , (col "m" "d33", none) ]
              (source := some (table "RMTMatrix" (some "m")))
              (condition := some (eq (col "m" "bnMatrix") (v "bnMatrix")))))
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
          , "d33" ]
      , .set "s0" (sub (mul (v "d00") (v "d11")) (mul (v "d10") (v "d01")))
      , .set "s1" (sub (mul (v "d00") (v "d12")) (mul (v "d10") (v "d02")))
      , .set "s2" (sub (mul (v "d00") (v "d13")) (mul (v "d10") (v "d03")))
      , .set "s3" (sub (mul (v "d01") (v "d12")) (mul (v "d11") (v "d02")))
      , .set "s4" (sub (mul (v "d01") (v "d13")) (mul (v "d11") (v "d03")))
      , .set "s5" (sub (mul (v "d02") (v "d13")) (mul (v "d12") (v "d03")))
      , .set "c5" (sub (mul (v "d22") (v "d33")) (mul (v "d32") (v "d23")))
      , .set "c4" (sub (mul (v "d21") (v "d33")) (mul (v "d31") (v "d23")))
      , .set "c3" (sub (mul (v "d21") (v "d32")) (mul (v "d31") (v "d22")))
      , .set "c2" (sub (mul (v "d20") (v "d33")) (mul (v "d30") (v "d23")))
      , .set "c1" (sub (mul (v "d20") (v "d32")) (mul (v "d30") (v "d22")))
      , .set "c0" (sub (mul (v "d20") (v "d31")) (mul (v "d30") (v "d21")))
      , .set
          "dDeterminant"
          (add
            (sub
              (add
                (add (sub (mul (v "s0") (v "c5")) (mul (v "s1") (v "c4"))) (mul (v "s2") (v "c3")))
                (mul (v "s3") (v "c2")))
              (mul (v "s4") (v "c1")))
            (mul (v "s5") (v "c0")))
      , .if_
          [ ( ne (v "dDeterminant") (int 0)
            , [ .set "dDeterminant_" (div (int 1) (v "dDeterminant"))
              , .update
                  (table "RMTMatrix" (some "m"))
                  []
                  [ ( "d00"
                    , mul
                        (add (sub (mul (v "d11") (v "c5")) (mul (v "d12") (v "c4"))) (mul (v "d13") (v "c3")))
                        (v "dDeterminant_"))
                  , ( "d01"
                    , mul
                        (sub (add (mul (neg (v "d01")) (v "c5")) (mul (v "d02") (v "c4"))) (mul (v "d03") (v "c3")))
                        (v "dDeterminant_"))
                  , ( "d02"
                    , mul
                        (add (sub (mul (v "d31") (v "s5")) (mul (v "d32") (v "s4"))) (mul (v "d33") (v "s3")))
                        (v "dDeterminant_"))
                  , ( "d03"
                    , mul
                        (sub (add (mul (neg (v "d21")) (v "s5")) (mul (v "d22") (v "s4"))) (mul (v "d23") (v "s3")))
                        (v "dDeterminant_"))
                  , ( "d10"
                    , mul
                        (sub (add (mul (neg (v "d10")) (v "c5")) (mul (v "d12") (v "c2"))) (mul (v "d13") (v "c1")))
                        (v "dDeterminant_"))
                  , ( "d11"
                    , mul
                        (add (sub (mul (v "d00") (v "c5")) (mul (v "d02") (v "c2"))) (mul (v "d03") (v "c1")))
                        (v "dDeterminant_"))
                  , ( "d12"
                    , mul
                        (sub (add (mul (neg (v "d30")) (v "s5")) (mul (v "d32") (v "s2"))) (mul (v "d33") (v "s1")))
                        (v "dDeterminant_"))
                  , ( "d13"
                    , mul
                        (add (sub (mul (v "d20") (v "s5")) (mul (v "d22") (v "s2"))) (mul (v "d23") (v "s1")))
                        (v "dDeterminant_"))
                  , ( "d20"
                    , mul
                        (add (sub (mul (v "d10") (v "c4")) (mul (v "d11") (v "c2"))) (mul (v "d13") (v "c0")))
                        (v "dDeterminant_"))
                  , ( "d21"
                    , mul
                        (sub (add (mul (neg (v "d00")) (v "c4")) (mul (v "d01") (v "c2"))) (mul (v "d03") (v "c0")))
                        (v "dDeterminant_"))
                  , ( "d22"
                    , mul
                        (add (sub (mul (v "d30") (v "s4")) (mul (v "d31") (v "s2"))) (mul (v "d33") (v "s0")))
                        (v "dDeterminant_"))
                  , ( "d23"
                    , mul
                        (sub (add (mul (neg (v "d20")) (v "s4")) (mul (v "d21") (v "s2"))) (mul (v "d23") (v "s0")))
                        (v "dDeterminant_"))
                  , ( "d30"
                    , mul
                        (sub (add (mul (neg (v "d10")) (v "c3")) (mul (v "d11") (v "c1"))) (mul (v "d12") (v "c0")))
                        (v "dDeterminant_"))
                  , ( "d31"
                    , mul
                        (add (sub (mul (v "d00") (v "c3")) (mul (v "d01") (v "c1"))) (mul (v "d02") (v "c0")))
                        (v "dDeterminant_"))
                  , ( "d32"
                    , mul
                        (sub (add (mul (neg (v "d30")) (v "s3")) (mul (v "d31") (v "s1"))) (mul (v "d32") (v "s0")))
                        (v "dDeterminant_"))
                  , ( "d33"
                    , mul
                        (add (sub (mul (v "d20") (v "s3")) (mul (v "d21") (v "s1"))) (mul (v "d22") (v "s0")))
                        (v "dDeterminant_")) ]
                  (some (eq (col "m" "bnMatrix") (sub (int 0) (v "bnMatrix"))))
              , .set "nResult" (int 1) ]) ]
          [] ] }

def call_RMTMatrix_Mult : Routine :=
  { name := "call_RMTMatrix_Mult", kind := .procedure,
    parameters := [input "bnMatrix_R" .bigint, input "bnMatrix_L" .bigint],
    returns := none,
    body :=
      [ .declare ["r00", "r01", "r02", "r03"] .double none
      , .declare ["r10", "r11", "r12", "r13"] .double none
      , .declare ["r20", "r21", "r22", "r23"] .double none
      , .declare ["r30", "r31", "r32", "r33"] .double none
      , .select_into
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
              (condition := some (eq (col "mr" "bnMatrix") (v "bnMatrix_R")))))
          [ "r00"
          , "r01"
          , "r02"
          , "r03"
          , "r10"
          , "r11"
          , "r12"
          , "r13"
          , "r20"
          , "r21"
          , "r22"
          , "r23"
          , "r30"
          , "r31"
          , "r32"
          , "r33" ]
      , .update
          (table "RMTMatrix" (some "mr"))
          [(table "RMTMatrix" (some "ml"), eq (col "ml" "bnMatrix") (v "bnMatrix_L"))]
          [ ( "d00"
            , add
                (add
                  (add (mul (col "ml" "d00") (v "r00")) (mul (col "ml" "d01") (v "r10")))
                  (mul (col "ml" "d02") (v "r20")))
                (mul (col "ml" "d03") (v "r30")))
          , ( "d01"
            , add
                (add
                  (add (mul (col "ml" "d00") (v "r01")) (mul (col "ml" "d01") (v "r11")))
                  (mul (col "ml" "d02") (v "r21")))
                (mul (col "ml" "d03") (v "r31")))
          , ( "d02"
            , add
                (add
                  (add (mul (col "ml" "d00") (v "r02")) (mul (col "ml" "d01") (v "r12")))
                  (mul (col "ml" "d02") (v "r22")))
                (mul (col "ml" "d03") (v "r32")))
          , ( "d03"
            , add
                (add
                  (add (mul (col "ml" "d00") (v "r03")) (mul (col "ml" "d01") (v "r13")))
                  (mul (col "ml" "d02") (v "r23")))
                (mul (col "ml" "d03") (v "r33")))
          , ( "d10"
            , add
                (add
                  (add (mul (col "ml" "d10") (v "r00")) (mul (col "ml" "d11") (v "r10")))
                  (mul (col "ml" "d12") (v "r20")))
                (mul (col "ml" "d13") (v "r30")))
          , ( "d11"
            , add
                (add
                  (add (mul (col "ml" "d10") (v "r01")) (mul (col "ml" "d11") (v "r11")))
                  (mul (col "ml" "d12") (v "r21")))
                (mul (col "ml" "d13") (v "r31")))
          , ( "d12"
            , add
                (add
                  (add (mul (col "ml" "d10") (v "r02")) (mul (col "ml" "d11") (v "r12")))
                  (mul (col "ml" "d12") (v "r22")))
                (mul (col "ml" "d13") (v "r32")))
          , ( "d13"
            , add
                (add
                  (add (mul (col "ml" "d10") (v "r03")) (mul (col "ml" "d11") (v "r13")))
                  (mul (col "ml" "d12") (v "r23")))
                (mul (col "ml" "d13") (v "r33")))
          , ( "d20"
            , add
                (add
                  (add (mul (col "ml" "d20") (v "r00")) (mul (col "ml" "d21") (v "r10")))
                  (mul (col "ml" "d22") (v "r20")))
                (mul (col "ml" "d23") (v "r30")))
          , ( "d21"
            , add
                (add
                  (add (mul (col "ml" "d20") (v "r01")) (mul (col "ml" "d21") (v "r11")))
                  (mul (col "ml" "d22") (v "r21")))
                (mul (col "ml" "d23") (v "r31")))
          , ( "d22"
            , add
                (add
                  (add (mul (col "ml" "d20") (v "r02")) (mul (col "ml" "d21") (v "r12")))
                  (mul (col "ml" "d22") (v "r22")))
                (mul (col "ml" "d23") (v "r32")))
          , ( "d23"
            , add
                (add
                  (add (mul (col "ml" "d20") (v "r03")) (mul (col "ml" "d21") (v "r13")))
                  (mul (col "ml" "d22") (v "r23")))
                (mul (col "ml" "d23") (v "r33")))
          , ( "d30"
            , add
                (add
                  (add (mul (col "ml" "d30") (v "r00")) (mul (col "ml" "d31") (v "r10")))
                  (mul (col "ml" "d32") (v "r20")))
                (mul (col "ml" "d33") (v "r30")))
          , ( "d31"
            , add
                (add
                  (add (mul (col "ml" "d30") (v "r01")) (mul (col "ml" "d31") (v "r11")))
                  (mul (col "ml" "d32") (v "r21")))
                (mul (col "ml" "d33") (v "r31")))
          , ( "d32"
            , add
                (add
                  (add (mul (col "ml" "d30") (v "r02")) (mul (col "ml" "d31") (v "r12")))
                  (mul (col "ml" "d32") (v "r22")))
                (mul (col "ml" "d33") (v "r32")))
          , ( "d33"
            , add
                (add
                  (add (mul (col "ml" "d30") (v "r03")) (mul (col "ml" "d31") (v "r13")))
                  (mul (col "ml" "d32") (v "r23")))
                (mul (col "ml" "d33") (v "r33"))) ]
          (some (eq (col "mr" "bnMatrix") (v "bnMatrix_R"))) ] }

def call_RMTMatrix_Nul : Routine :=
  { name := "call_RMTMatrix_Nul", kind := .procedure,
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
      , output "nResult" .int ],
    returns := none,
    body :=
      [ .declare ["SBO_CLASS_RMTOBJECT"] .int (some (int 72))
      , .declare ["RMTMATRIX_COORD_NUL"] .int (some (int 0))
      , .insert
          "RMTSubsurface"
          ["twRMTObjectIx", "tnGeometry", "dA", "dB", "dC"]
          (.rows [[v "twRMTObjectIx", v "RMTMATRIX_COORD_NUL", int 0, int 0, int 0]])
      , .insert "RMTMatrix" ["bnMatrix"] (.rows [[v "twRMTObjectIx"]])
      , .if_
          [ ( and_
                (eq (v "ObjectHead_Parent_wClass") (v "SBO_CLASS_RMTOBJECT"))
                (ne (v "ObjectHead_Parent_twObjectIx") (int 0))
            , [.call "call_RMTMatrix_Mult" [v "twRMTObjectIx", v "ObjectHead_Parent_twObjectIx"]]) ]
          []
      , .call
          "call_RMTMatrix_Translate"
          [v "twRMTObjectIx", v "Transform_Position_dX", v "Transform_Position_dY", v "Transform_Position_dZ"]
      , .call
          "call_RMTMatrix_Rotate"
          [ v "twRMTObjectIx"
          , v "Transform_Rotation_dX"
          , v "Transform_Rotation_dY"
          , v "Transform_Rotation_dZ"
          , v "Transform_Rotation_dW" ]
      , .call
          "call_RMTMatrix_Scale"
          [v "twRMTObjectIx", v "Transform_Scale_dX", v "Transform_Scale_dY", v "Transform_Scale_dZ"]
      , .insert "RMTMatrix" ["bnMatrix"] (.rows [[sub (int 0) (v "twRMTObjectIx")]])
      , .call "call_RMTMatrix_Inverse" [v "twRMTObjectIx", v "nResult"] ] }

def call_RMTMatrix_Relative : Routine :=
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
                  , (col "mr" "d23", none)
                  , (col "mr" "d22", none)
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

def call_RMTMatrix_Rotate : Routine :=
  { name := "call_RMTMatrix_Rotate", kind := .procedure,
    parameters :=
      [input "bnMatrix_L" .bigint, input "dX" .double, input "dY" .double, input "dZ" .double, input "dW" .double],
    returns := none,
    body :=
      [ .declare
          ["d00"]
          .double
          (some (sub (sub (int 1) (mul (mul (int 2) (v "dY")) (v "dY"))) (mul (mul (int 2) (v "dZ")) (v "dZ"))))
      , .declare
          ["d01"]
          .double
          (some (sub (mul (mul (int 2) (v "dX")) (v "dY")) (mul (mul (int 2) (v "dZ")) (v "dW"))))
      , .declare
          ["d02"]
          .double
          (some (add (mul (mul (int 2) (v "dX")) (v "dZ")) (mul (mul (int 2) (v "dY")) (v "dW"))))
      , .declare ["d03"] .double (some (int 0))
      , .declare
          ["d10"]
          .double
          (some (add (mul (mul (int 2) (v "dX")) (v "dY")) (mul (mul (int 2) (v "dZ")) (v "dW"))))
      , .declare
          ["d11"]
          .double
          (some (sub (sub (int 1) (mul (mul (int 2) (v "dX")) (v "dX"))) (mul (mul (int 2) (v "dZ")) (v "dZ"))))
      , .declare
          ["d12"]
          .double
          (some (sub (mul (mul (int 2) (v "dY")) (v "dZ")) (mul (mul (int 2) (v "dX")) (v "dW"))))
      , .declare ["d13"] .double (some (int 0))
      , .declare
          ["d20"]
          .double
          (some (sub (mul (mul (int 2) (v "dX")) (v "dZ")) (mul (mul (int 2) (v "dY")) (v "dW"))))
      , .declare
          ["d21"]
          .double
          (some (add (mul (mul (int 2) (v "dY")) (v "dZ")) (mul (mul (int 2) (v "dX")) (v "dW"))))
      , .declare
          ["d22"]
          .double
          (some (sub (sub (int 1) (mul (mul (int 2) (v "dX")) (v "dX"))) (mul (mul (int 2) (v "dY")) (v "dY"))))
      , .declare ["d23"] .double (some (int 0))
      , .declare ["d30"] .double (some (int 0))
      , .declare ["d31"] .double (some (int 0))
      , .declare ["d32"] .double (some (int 0))
      , .declare ["d33"] .double (some (int 1))
      , .declare ["l00", "l01", "l02", "l03"] .double none
      , .declare ["l10", "l11", "l12", "l13"] .double none
      , .declare ["l20", "l21", "l22", "l23"] .double none
      , .declare ["l30", "l31", "l32", "l33"] .double none
      , .select_into
          (plain
            (select
              [ (col "ml" "d00", none)
              , (col "ml" "d01", none)
              , (col "ml" "d02", none)
              , (col "ml" "d03", none)
              , (col "ml" "d10", none)
              , (col "ml" "d11", none)
              , (col "ml" "d12", none)
              , (col "ml" "d13", none)
              , (col "ml" "d20", none)
              , (col "ml" "d21", none)
              , (col "ml" "d22", none)
              , (col "ml" "d23", none)
              , (col "ml" "d30", none)
              , (col "ml" "d31", none)
              , (col "ml" "d32", none)
              , (col "ml" "d33", none) ]
              (source := some (table "RMTMatrix" (some "ml")))
              (condition := some (eq (col "ml" "bnMatrix") (v "bnMatrix_L")))))
          [ "l00"
          , "l01"
          , "l02"
          , "l03"
          , "l10"
          , "l11"
          , "l12"
          , "l13"
          , "l20"
          , "l21"
          , "l22"
          , "l23"
          , "l30"
          , "l31"
          , "l32"
          , "l33" ]
      , .update
          (table "RMTMatrix" (some "ml"))
          []
          [ ( "d00"
            , add
                (add (add (mul (v "l00") (v "d00")) (mul (v "l01") (v "d10"))) (mul (v "l02") (v "d20")))
                (mul (v "l03") (v "d30")))
          , ( "d01"
            , add
                (add (add (mul (v "l00") (v "d01")) (mul (v "l01") (v "d11"))) (mul (v "l02") (v "d21")))
                (mul (v "l03") (v "d31")))
          , ( "d02"
            , add
                (add (add (mul (v "l00") (v "d02")) (mul (v "l01") (v "d12"))) (mul (v "l02") (v "d22")))
                (mul (v "l03") (v "d32")))
          , ( "d03"
            , add
                (add (add (mul (v "l00") (v "d03")) (mul (v "l01") (v "d13"))) (mul (v "l02") (v "d23")))
                (mul (v "l03") (v "d33")))
          , ( "d10"
            , add
                (add (add (mul (v "l10") (v "d00")) (mul (v "l11") (v "d10"))) (mul (v "l12") (v "d20")))
                (mul (v "l13") (v "d30")))
          , ( "d11"
            , add
                (add (add (mul (v "l10") (v "d01")) (mul (v "l11") (v "d11"))) (mul (v "l12") (v "d21")))
                (mul (v "l13") (v "d31")))
          , ( "d12"
            , add
                (add (add (mul (v "l10") (v "d02")) (mul (v "l11") (v "d12"))) (mul (v "l12") (v "d22")))
                (mul (v "l13") (v "d32")))
          , ( "d13"
            , add
                (add (add (mul (v "l10") (v "d03")) (mul (v "l11") (v "d13"))) (mul (v "l12") (v "d23")))
                (mul (v "l13") (v "d33")))
          , ( "d20"
            , add
                (add (add (mul (v "l20") (v "d00")) (mul (v "l21") (v "d10"))) (mul (v "l22") (v "d20")))
                (mul (v "l23") (v "d30")))
          , ( "d21"
            , add
                (add (add (mul (v "l20") (v "d01")) (mul (v "l21") (v "d11"))) (mul (v "l22") (v "d21")))
                (mul (v "l23") (v "d31")))
          , ( "d22"
            , add
                (add (add (mul (v "l20") (v "d02")) (mul (v "l21") (v "d12"))) (mul (v "l22") (v "d22")))
                (mul (v "l23") (v "d32")))
          , ( "d23"
            , add
                (add (add (mul (v "l20") (v "d03")) (mul (v "l21") (v "d13"))) (mul (v "l22") (v "d23")))
                (mul (v "l23") (v "d33")))
          , ( "d30"
            , add
                (add (add (mul (v "l30") (v "d00")) (mul (v "l31") (v "d10"))) (mul (v "l32") (v "d20")))
                (mul (v "l33") (v "d30")))
          , ( "d31"
            , add
                (add (add (mul (v "l30") (v "d01")) (mul (v "l31") (v "d11"))) (mul (v "l32") (v "d21")))
                (mul (v "l33") (v "d31")))
          , ( "d32"
            , add
                (add (add (mul (v "l30") (v "d02")) (mul (v "l31") (v "d12"))) (mul (v "l32") (v "d22")))
                (mul (v "l33") (v "d32")))
          , ( "d33"
            , add
                (add (add (mul (v "l30") (v "d03")) (mul (v "l31") (v "d13"))) (mul (v "l32") (v "d23")))
                (mul (v "l33") (v "d33"))) ]
          (some (eq (col "ml" "bnMatrix") (v "bnMatrix_L"))) ] }

def call_RMTMatrix_Scale : Routine :=
  { name := "call_RMTMatrix_Scale", kind := .procedure,
    parameters := [input "bnMatrix_L" .bigint, input "dX" .double, input "dY" .double, input "dZ" .double],
    returns := none,
    body :=
      [ .declare ["d00"] .double (some (v "dX"))
      , .declare ["d01"] .double (some (int 0))
      , .declare ["d02"] .double (some (int 0))
      , .declare ["d03"] .double (some (int 0))
      , .declare ["d10"] .double (some (int 0))
      , .declare ["d11"] .double (some (v "dY"))
      , .declare ["d12"] .double (some (int 0))
      , .declare ["d13"] .double (some (int 0))
      , .declare ["d20"] .double (some (int 0))
      , .declare ["d21"] .double (some (int 0))
      , .declare ["d22"] .double (some (v "dZ"))
      , .declare ["d23"] .double (some (int 0))
      , .declare ["d30"] .double (some (int 0))
      , .declare ["d31"] .double (some (int 0))
      , .declare ["d32"] .double (some (int 0))
      , .declare ["d33"] .double (some (int 1))
      , .update
          (table "RMTMatrix" (some "ml"))
          []
          [ ( "d00"
            , add
                (add
                  (add (mul (col "ml" "d00") (v "d00")) (mul (col "ml" "d01") (v "d10")))
                  (mul (col "ml" "d02") (v "d20")))
                (mul (col "ml" "d03") (v "d30")))
          , ( "d01"
            , add
                (add
                  (add (mul (col "ml" "d00") (v "d01")) (mul (col "ml" "d01") (v "d11")))
                  (mul (col "ml" "d02") (v "d21")))
                (mul (col "ml" "d03") (v "d31")))
          , ( "d02"
            , add
                (add
                  (add (mul (col "ml" "d00") (v "d02")) (mul (col "ml" "d01") (v "d12")))
                  (mul (col "ml" "d02") (v "d22")))
                (mul (col "ml" "d03") (v "d32")))
          , ( "d03"
            , add
                (add
                  (add (mul (col "ml" "d00") (v "d03")) (mul (col "ml" "d01") (v "d13")))
                  (mul (col "ml" "d02") (v "d23")))
                (mul (col "ml" "d03") (v "d33")))
          , ( "d10"
            , add
                (add
                  (add (mul (col "ml" "d10") (v "d00")) (mul (col "ml" "d11") (v "d10")))
                  (mul (col "ml" "d12") (v "d20")))
                (mul (col "ml" "d13") (v "d30")))
          , ( "d11"
            , add
                (add
                  (add (mul (col "ml" "d10") (v "d01")) (mul (col "ml" "d11") (v "d11")))
                  (mul (col "ml" "d12") (v "d21")))
                (mul (col "ml" "d13") (v "d31")))
          , ( "d12"
            , add
                (add
                  (add (mul (col "ml" "d10") (v "d02")) (mul (col "ml" "d11") (v "d12")))
                  (mul (col "ml" "d12") (v "d22")))
                (mul (col "ml" "d13") (v "d32")))
          , ( "d13"
            , add
                (add
                  (add (mul (col "ml" "d10") (v "d03")) (mul (col "ml" "d11") (v "d13")))
                  (mul (col "ml" "d12") (v "d23")))
                (mul (col "ml" "d13") (v "d33")))
          , ( "d20"
            , add
                (add
                  (add (mul (col "ml" "d20") (v "d00")) (mul (col "ml" "d21") (v "d10")))
                  (mul (col "ml" "d22") (v "d20")))
                (mul (col "ml" "d23") (v "d30")))
          , ( "d21"
            , add
                (add
                  (add (mul (col "ml" "d20") (v "d01")) (mul (col "ml" "d21") (v "d11")))
                  (mul (col "ml" "d22") (v "d21")))
                (mul (col "ml" "d23") (v "d31")))
          , ( "d22"
            , add
                (add
                  (add (mul (col "ml" "d20") (v "d02")) (mul (col "ml" "d21") (v "d12")))
                  (mul (col "ml" "d22") (v "d22")))
                (mul (col "ml" "d23") (v "d32")))
          , ( "d23"
            , add
                (add
                  (add (mul (col "ml" "d20") (v "d03")) (mul (col "ml" "d21") (v "d13")))
                  (mul (col "ml" "d22") (v "d23")))
                (mul (col "ml" "d23") (v "d33")))
          , ( "d30"
            , add
                (add
                  (add (mul (col "ml" "d30") (v "d00")) (mul (col "ml" "d31") (v "d10")))
                  (mul (col "ml" "d32") (v "d20")))
                (mul (col "ml" "d33") (v "d30")))
          , ( "d31"
            , add
                (add
                  (add (mul (col "ml" "d30") (v "d01")) (mul (col "ml" "d31") (v "d11")))
                  (mul (col "ml" "d32") (v "d21")))
                (mul (col "ml" "d33") (v "d31")))
          , ( "d32"
            , add
                (add
                  (add (mul (col "ml" "d30") (v "d02")) (mul (col "ml" "d31") (v "d12")))
                  (mul (col "ml" "d32") (v "d22")))
                (mul (col "ml" "d33") (v "d32")))
          , ( "d33"
            , add
                (add
                  (add (mul (col "ml" "d30") (v "d03")) (mul (col "ml" "d31") (v "d13")))
                  (mul (col "ml" "d32") (v "d23")))
                (mul (col "ml" "d33") (v "d33"))) ]
          (some (eq (col "ml" "bnMatrix") (v "bnMatrix_L"))) ] }

def call_RMTMatrix_Translate : Routine :=
  { name := "call_RMTMatrix_Translate", kind := .procedure,
    parameters := [input "bnMatrix_L" .bigint, input "dX" .double, input "dY" .double, input "dZ" .double],
    returns := none,
    body :=
      [ .declare ["d00"] .double (some (int 1))
      , .declare ["d01"] .double (some (int 0))
      , .declare ["d02"] .double (some (int 0))
      , .declare ["d03"] .double (some (v "dX"))
      , .declare ["d10"] .double (some (int 0))
      , .declare ["d11"] .double (some (int 1))
      , .declare ["d12"] .double (some (int 0))
      , .declare ["d13"] .double (some (v "dY"))
      , .declare ["d20"] .double (some (int 0))
      , .declare ["d21"] .double (some (int 0))
      , .declare ["d22"] .double (some (int 1))
      , .declare ["d23"] .double (some (v "dZ"))
      , .declare ["d30"] .double (some (int 0))
      , .declare ["d31"] .double (some (int 0))
      , .declare ["d32"] .double (some (int 0))
      , .declare ["d33"] .double (some (int 1))
      , .update
          (table "RMTMatrix" (some "ml"))
          []
          [ ( "d00"
            , add
                (add
                  (add (mul (col "ml" "d00") (v "d00")) (mul (col "ml" "d01") (v "d10")))
                  (mul (col "ml" "d02") (v "d20")))
                (mul (col "ml" "d03") (v "d30")))
          , ( "d01"
            , add
                (add
                  (add (mul (col "ml" "d00") (v "d01")) (mul (col "ml" "d01") (v "d11")))
                  (mul (col "ml" "d02") (v "d21")))
                (mul (col "ml" "d03") (v "d31")))
          , ( "d02"
            , add
                (add
                  (add (mul (col "ml" "d00") (v "d02")) (mul (col "ml" "d01") (v "d12")))
                  (mul (col "ml" "d02") (v "d22")))
                (mul (col "ml" "d03") (v "d32")))
          , ( "d03"
            , add
                (add
                  (add (mul (col "ml" "d00") (v "d03")) (mul (col "ml" "d01") (v "d13")))
                  (mul (col "ml" "d02") (v "d23")))
                (mul (col "ml" "d03") (v "d33")))
          , ( "d10"
            , add
                (add
                  (add (mul (col "ml" "d10") (v "d00")) (mul (col "ml" "d11") (v "d10")))
                  (mul (col "ml" "d12") (v "d20")))
                (mul (col "ml" "d13") (v "d30")))
          , ( "d11"
            , add
                (add
                  (add (mul (col "ml" "d10") (v "d01")) (mul (col "ml" "d11") (v "d11")))
                  (mul (col "ml" "d12") (v "d21")))
                (mul (col "ml" "d13") (v "d31")))
          , ( "d12"
            , add
                (add
                  (add (mul (col "ml" "d10") (v "d02")) (mul (col "ml" "d11") (v "d12")))
                  (mul (col "ml" "d12") (v "d22")))
                (mul (col "ml" "d13") (v "d32")))
          , ( "d13"
            , add
                (add
                  (add (mul (col "ml" "d10") (v "d03")) (mul (col "ml" "d11") (v "d13")))
                  (mul (col "ml" "d12") (v "d23")))
                (mul (col "ml" "d13") (v "d33")))
          , ( "d20"
            , add
                (add
                  (add (mul (col "ml" "d20") (v "d00")) (mul (col "ml" "d21") (v "d10")))
                  (mul (col "ml" "d22") (v "d20")))
                (mul (col "ml" "d23") (v "d30")))
          , ( "d21"
            , add
                (add
                  (add (mul (col "ml" "d20") (v "d01")) (mul (col "ml" "d21") (v "d11")))
                  (mul (col "ml" "d22") (v "d21")))
                (mul (col "ml" "d23") (v "d31")))
          , ( "d22"
            , add
                (add
                  (add (mul (col "ml" "d20") (v "d02")) (mul (col "ml" "d21") (v "d12")))
                  (mul (col "ml" "d22") (v "d22")))
                (mul (col "ml" "d23") (v "d32")))
          , ( "d23"
            , add
                (add
                  (add (mul (col "ml" "d20") (v "d03")) (mul (col "ml" "d21") (v "d13")))
                  (mul (col "ml" "d22") (v "d23")))
                (mul (col "ml" "d23") (v "d33")))
          , ( "d30"
            , add
                (add
                  (add (mul (col "ml" "d30") (v "d00")) (mul (col "ml" "d31") (v "d10")))
                  (mul (col "ml" "d32") (v "d20")))
                (mul (col "ml" "d33") (v "d30")))
          , ( "d31"
            , add
                (add
                  (add (mul (col "ml" "d30") (v "d01")) (mul (col "ml" "d31") (v "d11")))
                  (mul (col "ml" "d32") (v "d21")))
                (mul (col "ml" "d33") (v "d31")))
          , ( "d32"
            , add
                (add
                  (add (mul (col "ml" "d30") (v "d02")) (mul (col "ml" "d31") (v "d12")))
                  (mul (col "ml" "d32") (v "d22")))
                (mul (col "ml" "d33") (v "d32")))
          , ( "d33"
            , add
                (add
                  (add (mul (col "ml" "d30") (v "d03")) (mul (col "ml" "d31") (v "d13")))
                  (mul (col "ml" "d32") (v "d23")))
                (mul (col "ml" "d33") (v "d33"))) ]
          (some (eq (col "ml" "bnMatrix") (v "bnMatrix_L"))) ] }

def matrix_routines : List Routine :=
  [ call_RMTMatrix_Car
  , call_RMTMatrix_Cyl
  , call_RMTMatrix_Geo
  , call_RMTMatrix_Inverse
  , call_RMTMatrix_Mult
  , call_RMTMatrix_Nul
  , call_RMTMatrix_Relative
  , call_RMTMatrix_Rotate
  , call_RMTMatrix_Scale
  , call_RMTMatrix_Translate ]

end SpatialFabric.Stock
