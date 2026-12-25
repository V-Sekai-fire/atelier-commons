#!/usr/bin/env python3
#
# stock_repairs.py
#
# This source file is part of the V-Sekai fork of FoundationDB.
#
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
#
# The SQL text quoted below is from MetaversalCorp/MSF_Map_Db at commit 8fd13614cf66a068da11f2593d7a855050b74df7,
# Copyright 2025 Metaversal Corporation, licensed under the Apache License, Version 2.0.
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
"""Copies the stock MySQL tree and applies the repairs the notes list under "Plainly broken" and the two places
where the vendor's documents overrule the code, so that a replay shows only what the engine itself decides.
Every replacement must match exactly once (or the stated number of times), or the script stops."""
import shutil
import sys
import pathlib

source, target = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
skip = set(sys.argv[3].split(",")) if len(sys.argv) > 3 and sys.argv[3] else set()
if target.exists():
    shutil.rmtree(target)
shutil.copytree(source, target, ignore=shutil.ignore_patterns(".git"))
applied = []


def repair(name, relative, old, new, count=1):
    if name in skip:
        return
    path = target / "MySQL" / relative
    text = path.read_text(encoding="utf-8").replace("\r\n", "\n")
    found = text.count(old)
    if found != count:
        sys.exit(
            f"{name}: expected {count} of the old text in {relative}, found {found}"
        )
    path.write_text(text.replace(old, new), encoding="utf-8", newline="\n")
    applied.append(name)


# root.md 9 B1: the owner of a root.
repair(
    "root_owner_test",
    "Procedures/RMRoot/set_RMRoot_Owner.sql",
    "CALL call_RMRoot_Event_Owner (twRMRootIx, Owner_twRPersonaIx, bError);\n                     IF bError > 0",
    "CALL call_RMRoot_Event_Owner (twRMRootIx, Owner_twRPersonaIx, bError);\n                     IF bError = 0",
)
# root.md 9 B2, celestial.md 6 C4, terrestrial.md 14 item 5, physical.md 8 B1: pushing no events succeeds.
repair(
    "push_nothing",
    "Procedures/ETL/call_Event_Push.sql",
    "SET bError = IF (ROW_COUNT () > 0, 0, 1);",
    "SET bError = 0;",
)
# root.md 9 B3: the close event's type.
repair(
    "close_event_type",
    "Procedures/RMRoot/call_RMRoot_Event_RMTObject_Close.sql",
    "'RMTOBJECT_Close'",
    "'RMTOBJECT_CLOSE'",
)
# root.md 9 B4, matrix.md 10 item 1: the two cells read into each other's place.
repair(
    "relative_cells",
    "Procedures/RMTMatrix/call_RMTMatrix_Relative.sql",
    "mr.d21,\n                        mr.d23,\n                        mr.d22,",
    "mr.d21,\n                        mr.d22,\n                        mr.d23,",
)
# terrestrial.md 14 items 6 and 10: the close of a physical object under a terrestrial one.
repair(
    "physical_close_count",
    "Procedures/RMTObject/set_RMTObject_RMPObject_Close.sql",
    "FROM RMTObject AS o\n                  WHERE o.ObjectHead_Parent_wClass     = SBO_CLASS_RMPOBJECT",
    "FROM RMPObject AS o\n                  WHERE o.ObjectHead_Parent_wClass     = SBO_CLASS_RMPOBJECT",
)
repair(
    "physical_close_message",
    "Procedures/RMTObject/set_RMTObject_RMPObject_Close.sql",
    "CALL call_Error (-1, 'Failed to update RMTObject', nError);",
    "CALL call_Error (-1, 'Failed to delete RMPObject', nError);",
)
# Rule 2 (root.md 11.3 item 1): a root's parent is 0, 0 in the documents.
repair(
    "root_parent",
    "Version/000-Initialize_database.sql",
    "VALUES ( 52,                       1,                            70,",
    "VALUES ( 0,                        0,                            70,",
)

# search.md 5 S1-S5, S8 for the celestial search: a result code, a starting value, the subtree, a signed exponent.
c = "Procedures/RMCObject/search_RMCObject.sql"
repair(
    "search_c_out",
    c,
    "IN    sText                        VARCHAR (48)\n)",
    "IN    sText                        VARCHAR (48),\n   OUT   nResult                      INT\n)",
)
repair("search_c_start", c, "DECLARE bError  INT;", "DECLARE bError  INT DEFAULT 0;")
repair(
    "search_c_exponent",
    c,
    "POW(4.0, o.Type_bType - 7)",
    "POW(4.0, CAST(o.Type_bType AS SIGNED) - 7)",
    2,
)
repair(
    "search_c_subtree",
    c,
    "AND o.Type_bType BETWEEN bType + 1 AND MVO_RMCOBJECT_TYPE_SATELLITE",
    "AND o.Type_bType BETWEEN bType + 1 AND MVO_RMCOBJECT_TYPE_SATELLITE\n                          AND Descendant_C (71, twRMCObjectIx, o.ObjectHead_Self_wClass, o.ObjectHead_Self_twObjectIx) = 1",
)
repair(
    "search_c_result",
    c,
    "SET nError = bCommit - bError - 1;",
    "SET nResult = bCommit - bError - 1;",
)
# The same for the terrestrial search, with S5 (sectors and parcels) and S6 (the distance the documents state).
t = "Procedures/RMTObject/search_RMTObject.sql"
repair(
    "search_t_out",
    t,
    "IN    sText                         VARCHAR (48)\n)",
    "IN    sText                         VARCHAR (48),\n   OUT   nResult                       INT\n)",
)
repair("search_t_start", t, "DECLARE bError  INT;", "DECLARE bError  INT DEFAULT 0;")
repair(
    "search_t_exponent",
    t,
    "POW (4.0, o.Type_bType - 7)",
    "POW (4.0, CAST(o.Type_bType AS SIGNED) - 7)",
    2,
)
repair(
    "search_t_distance",
    t,
    "IF (dHeight > 0, dRadius, ArcLength (dRadius, dX, dY, dZ, m.d03, m.d13, m.d23)) AS dDistance",
    "IF (dHeight > 0, ArcLength (dRadius, dX, dY, dZ, m.d03, m.d13, m.d23), dRadius) AS dDistance",
)
repair(
    "search_t_order",
    t,
    "* ArcLength (dRadius, dX, dY, dZ, m.d03, m.d13, m.d23), o.Name_wsRMTObjectId",
    "* IF (dHeight > 0, ArcLength (dRadius, dX, dY, dZ, m.d03, m.d13, m.d23), dRadius), o.Name_wsRMTObjectId",
)
repair(
    "search_t_filter",
    t,
    "AND o.Type_bType BETWEEN bType + 1 AND MVO_RMTOBJECT_TYPE_COMMUNITY",
    "AND (o.Type_bType BETWEEN bType + 1 AND MVO_RMTOBJECT_TYPE_COMMUNITY OR o.Type_bType = 11)\n"
    "                             AND Descendant_T (72, twRMTObjectIx, o.ObjectHead_Self_wClass, o.ObjectHead_Self_twObjectIx) = 1",
)
repair(
    "search_t_result",
    t,
    "          DROP TEMPORARY TABLE Error;",
    "          DROP TEMPORARY TABLE Error;\n           SET nResult = bCommit - bError - 1;",
)
# Found on the oracle: the parameter takes the database's collation (utf8mb4_0900_ai_ci on MySQL 8.0) and the
# column is utf8mb4_unicode_ci, so LIKE refuses the pair. The column's collation is the one meant.
repair(
    "search_c_collation",
    c,
    "LIKE CONCAT(sText, '%')",
    "LIKE CONCAT(sText, '%') COLLATE utf8mb4_unicode_ci",
)
repair(
    "search_t_collation",
    t,
    "LIKE CONCAT(sText, '%')",
    "LIKE CONCAT(sText, '%') COLLATE utf8mb4_unicode_ci",
)
# search.md 5 S9: the rows are numbered from 0, as the other dialect's IDENTITY (0, 1) numbers them.
repair(
    "search_t_order_base",
    t,
    "r.nOrder,\n                                 r.dFactor,",
    "r.nOrder - 1 AS nOrder,\n                                 r.dFactor,",
)
repair(
    "search_t_ancestor_base",
    t,
    "                                 x.nOrder,\n                                 x.nAncestor\n",
    "                                 x.nOrder - 1 AS nOrder,\n                                 x.nAncestor\n",
)
# Rule 2 (terrestrial.md D.1 item 4a): what is under the object, and not the object itself, which the stock
# Descendant_T counts as its own descendant.
repair(
    "search_t_not_itself",
    t,
    "AND Descendant_T (72, twRMTObjectIx, o.ObjectHead_Self_wClass, o.ObjectHead_Self_twObjectIx) = 1",
    "AND Descendant_T (72, twRMTObjectIx, o.ObjectHead_Self_wClass, o.ObjectHead_Self_twObjectIx) = 1\n                             AND o.ObjectHead_Self_twObjectIx <> twRMTObjectIx",
)
# Rules 1 and 7: Format_Double means the fewest digits that read back. As written it reads its own 15-digit text
# back first, and for the largest double that text is past the range: the server refuses it. Seventeen digits at
# once for a number that near the end of the range.
repair(
    "format_double_largest",
    "Functions/Format_Double.sql",
    "DECLARE sResult VARCHAR (32) DEFAULT Format_Digits (d, 15);",
    "DECLARE sResult VARCHAR (32) DEFAULT Format_Digits (d, IF (ABS (d) > 1.7976931348623e308, 17, 15));\n       IF ABS (d) > 1.7976931348623e308 THEN RETURN sResult; END IF;",
)
print("repairs applied:", " ".join(applied))
