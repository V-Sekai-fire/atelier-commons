# terrestrial.md — RMTObject specification, version-003

Sources read (nothing was executed):

* `MSF_Map_Db` at 8fd13614cf66a068da11f2593d7a855050b74df7: `MySQL/Procedures/RMTObject/*.sql` (52 files), the
  functions, tables, shared procedures and `Version/*.sql` they use, and the physical (`RMPObject`) routines the
  terrestrial actions call. `SQL_Server/...` and `Docs/...` were opened only to learn intent for section 14.
* `MSF_Map_Svc` at 315d1b0c91b29477ac640bae933dddad64f42273: `svc/Handlers/RMTObject.js`, `svc/utils.js`.
* The matrix arithmetic is in `matrix.md` (same directory).

Short paths: `T/` = `MySQL/Procedures/RMTObject/`, `M/` = `MySQL/Procedures/RMTMatrix/`,
`P/` = `MySQL/Procedures/RMPObject/`, `F/` = `MySQL/Functions/`, `SS/` = `SQL_Server/`. Line numbers are those of
the named file.

Markers. **inferred** = rests on MySQL server or driver behaviour that is not written in the two repositories.
**adapter** = taken from the npm package `@metaversalcorp/mvsql_mysql` 0.1.7
(`…\scratchpad\npm_mvsql\package\server.js`), which is where `Compose` and `Exec` live; it is not one of the named
sources and I did not verify that 0.1.7 is the version the version-003 service resolves (`package.json` asks for
`^0.1.0`).

Contents

0. Conventions and constants
1. Tables, seed rows, the version-3 migration
2. Functions (number format, string escape, object text)
3. Shared procedures (call_Error, call_Event_Push, etl_Events)
4. Service entry: the action list, value conversion, response shape
5. Core helpers (Validate, Event, Log, Select)
6. Validators
7. Event procedures
8. Delete descendants
9. The common skeleton of the set procedures
10. The actions, one by one
11. Result texts at a glance
12. search_RMTObject
13. Procedures in the folder that no handler action reaches (Compute, Parent_Geo, Campus, Fabric)
14. Plainly broken (literal versus intended)
15. Mathematical primitives
16. Changed since main
17. Not determinable from the sources
D. Against the vendor's documentation (added in a second pass; it settles several points of 14 and 17)
18. File checklist

---------------------------------------------------------------------------------------------------------------

## 0. Conventions and constants

### 0.1 Constants (each procedure declares the ones it uses)

| name | value | example of declaration |
|---|---|---|
| `SBO_CLASS_NULL` | 0 | `T/call_RMTObject_Event_Bound.sql:34` |
| RMRoot class | 70 | seed row, `Version/000-Initialize_database.sql:37` |
| `SBO_CLASS_RMCOBJECT` | 71 | `T/call_RMTObject_Validate_Type.sql:36` |
| `SBO_CLASS_RMTOBJECT` | 72 | `T/call_RMTObject_Validate_Type.sql:37` |
| `SBO_CLASS_RMPOBJECT` | 73 | `T/call_RMTObject_Event_RMPObject_Close.sql:34` |
| `SUBSCRIBE_REFRESH_EVENT_EX_FLAG_OPEN` | 0x01 | `T/call_RMTObject_Event_RMTObject_Open.sql:58` |
| `SUBSCRIBE_REFRESH_EVENT_EX_FLAG_CLOSE` | 0x02 | `T/call_RMTObject_Event_RMTObject_Close.sql:33` |
| `SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL` | 0x10 | `T/call_RMTObject_Event_Bound.sql:36` |
| `OBJECTHEAD_FLAG_SUBSCRIBE_PARTIAL` | 0x10 (16) | `T/call_RMTObject_Select.sql:30` |
| `OBJECTHEAD_FLAG_SUBSCRIBE_FULL` | 0x20 (32) | `T/call_RMTObject_Select.sql:31` |
| stored `ObjectHead_wFlags` of a new object | 32 (literal) | `T/call_RMTObject_Event_RMTObject_Open.sql:67`, `T/call_RMTObject_Event_RMPObject_Open.sql:68` |
| `MVO_RMCOBJECT_TYPE_SURFACE` | **20** | `T/call_RMTObject_Validate_Type.sql:38` |
| `MVO_RMTOBJECT_TYPE_COMMUNITY` | 9 | `T/search_RMTObject.sql:36` |
| `MVO_RMTOBJECT_TYPE_SECTOR` | 10 | `T/set_RMTObject_Campus_Open_Earth.sql:44` |
| `MVO_RMTOBJECT_TYPE_PARCEL` | 11 | `T/get_RMTObject_Update.sql:33`, `P/call_RMPObject_Validate_Type.sql:39` |
| attachment-point subtype | 255 (literal) | `F/Format_Resource.sql:54`, `T/call_RMTObject_Validate_Type.sql:80` |
| `RMTMATRIX_COORD_NUL / CAR / CYL / GEO` | 0 / 1 / 2 / 3 | `T/set_RMTObject_Transform.sql:48-51` |

Log operation codes (`bOp`) as the code uses them. They do not match the comment table in
`MySQL/Tables/RMTObject.sql:89-101`; the code is what is stored.

| constant | value | file:line |
|---|---|---|
| `RMTOBJECT_OP_NAME` | 1 | `T/set_RMTObject_Name.sql:34` |
| `RMTOBJECT_OP_TYPE` | 2 | `T/set_RMTObject_Type.sql:36` |
| `RMTOBJECT_OP_OWNER` | 3 | `T/set_RMTObject_Owner.sql:34` |
| `RMTOBJECT_OP_RESOURCE` | 4 | `T/set_RMTObject_Resource.sql:36` |
| `RMTOBJECT_OP_TRANSFORM` | 5 | `T/set_RMTObject_Transform.sql:47` |
| `RMTOBJECT_OP_BOUND` | 8 | `T/set_RMTObject_Bound.sql:36` |
| `RMTOBJECT_OP_PROPERTIES` | 9 | `T/set_RMTObject_Properties.sql:37` |
| `RMTOBJECT_OP_RMTOBJECT_OPEN` | 14 | `T/set_RMTObject_RMTObject_Open.sql:63` |
| `RMTOBJECT_OP_RMTOBJECT_CLOSE` | 15 | `T/set_RMTObject_RMTObject_Close.sql:36` |
| `RMTOBJECT_OP_RMPOBJECT_OPEN` | 16 | `T/set_RMTObject_RMPObject_Open.sql:56` |
| `RMTOBJECT_OP_RMPOBJECT_CLOSE` | 17 | `T/set_RMTObject_RMPObject_Close.sql:36` |
| `RMTOBJECT_OP_FABRIC_OPEN` | 18 | `T/set_RMTObject_Fabric_Open_Earth.sql:67` |
| `RMTOBJECT_OP_FABRIC_CLOSE` | 19 | `T/set_RMTObject_Fabric_Close.sql:37` |
| `RMTOBJECT_OP_FABRIC_CONFIGURE` | 20 | `T/set_RMTObject_Fabric_Configure.sql:46` |
| `RMTOBJECT_OP_CAMPUS_OPEN` | 21 | `T/set_RMTObject_Campus_Open_Earth.sql:45` |
| `RMTOBJECT_OP_CAMPUS_CLOSE` | 22 | `T/set_RMTObject_Campus_Close.sql:36` |
| `RMTOBJECT_OP_CAMPUS_CONFIGURE` | 23 | `T/set_RMTObject_Campus_Configure.sql:44` |

### 0.2 The Error list

Every public procedure creates a session temporary table (a list in insertion order in a port):

    Error ( nOrder INT NOT NULL AUTO_INCREMENT PRIMARY KEY, dwError INT NOT NULL, sError VARCHAR (255) NOT NULL )
                                                                              (e.g. T/set_RMTObject_Bound.sql:46-51)

`call_Error (code, 'message', nError)` appends `(code, message)` and adds 1 to `nError` (section 3.1). On failure
the procedure returns the result set `SELECT dwError, sError FROM Error` — two columns, no ORDER BY; the rows come
back in insertion order (**inferred**: a primary-key scan of the temporary table).

### 0.3 The Event list

Every `set_*` procedure creates (e.g. `T/set_RMTObject_Bound.sql:54-67`):

    Event ( nOrder INT NOT NULL AUTO_INCREMENT PRIMARY KEY, sType VARCHAR (50) NOT NULL,
            Self_wClass SMALLINT NOT NULL, Self_twObjectIx BIGINT NOT NULL,
            Child_wClass SMALLINT NOT NULL, Child_twObjectIx BIGINT NOT NULL,
            wFlags SMALLINT NOT NULL, twEventIz BIGINT NOT NULL,
            sJSON_Object TEXT NOT NULL, sJSON_Child TEXT NOT NULL, sJSON_Change TEXT NOT NULL )

The `call_*_Event_*` procedures append to it and `call_Event_Push` copies it into the permanent `RMEvent` table in
`nOrder` order (section 3.2).

### 0.4 nResult, transactions, failures

* Every `set_*` procedure and `get_RMTObject_Update` end with `SET nResult = bCommit - 1 - nError`
  (e.g. `T/set_RMTObject_Bound.sql:122`): success is `0`; failure is `-1 - (number of call_Error calls)`, so one
  error gives −2, two give −3. `get_RMTObject` ends with `SET nResult = bCommit - bError - 1`
  (`T/get_RMTObject.sql:105`): 0 or −2. `search_RMTObject` has no `nResult` (section 12).
* `set_*`: `START TRANSACTION` after the temporary tables and the IFNULL defaults; on failure the error result set
  then `ROLLBACK`; on success `COMMIT`; then both temporary tables are dropped (e.g. Bound lines 72, 110-120).
  The `get_*` and `search_*` procedures open no transaction.
* A result set that was already sent stays sent. `set_RMTObject_RMTObject_Open` and `…RMPObject_Open` send the
  new index before logging; if logging or pushing then fails the caller receives the index set **and** the error
  set, and the insert is rolled back.
* There is no SQL exception handler in any of these procedures. A raised SQL error (NOT NULL violation, value
  out of range for a parameter type, wrong argument count, duplicate key, DOUBLE overflow) aborts the call at that
  statement: no result for the caller, the transaction left open and the temporary tables left in place on that
  connection. Through the service this is the response `{ nResult: -1, aResultSet: [] }` (section 4.4).

### 0.5 Name resolution

Parameters and columns share names throughout (`twRMTObjectIx`, `Bound_dX`, …). The unqualified name is always
the parameter or local variable; a column is written with a table alias (`o.Bound_dX = Bound_dX`).

### 0.6 `ROW_COUNT ()` tests

* After `UPDATE`: `bError = IF (ROW_COUNT () = 1, 0, 1)`. MySQL reports rows **changed** unless the connection was
  opened with the `CLIENT_FOUND_ROWS` flag, in which case it reports rows **matched** (**inferred**). Section 14
  item 7 says which one to implement.
* After `SELECT … INTO` variables: 1 when a row was found, 0 when none (**inferred**); the variables keep their
  previous value (NULL) when no row is found. Used by `call_RMTObject_Validate` (line 47).
* After `INSERT`: rows inserted. After a multi-table `DELETE`: rows deleted.

### 0.7 Arithmetic

All DOUBLE arithmetic follows `matrix.md` section 2.4: binary64, one rounding per operator, the source's
parentheses, left-to-right association, `RADIANS (x) = x * 0.017453292519943295`. In addition
`DEGREES (x) = x * 57.29577951308232` (one multiplication by `180/π` rounded to double; **inferred**).

---------------------------------------------------------------------------------------------------------------

## 1. Tables, seed rows, migration

### 1.1 RMTType (`MySQL/Tables/RMTObject.sql:21-31`)

`bType TINYINT UNSIGNED NOT NULL PRIMARY KEY, sType VARCHAR (31) NOT NULL`. Seed rows
(`Version/000-Initialize_database.sql:61-74`), with row 1 renamed by `Version/003-Convert_to_Z_up.sql:135-137`:

| bType | sType | | bType | sType |
|---|---|---|---|---|
| 0 | '' | | 6 | State |
| 1 | Mantle (was Root before version 3) | | 7 | County |
| 2 | Water | | 8 | City |
| 3 | Land | | 9 | Community |
| 4 | Country | | 10 | Sector |
| 5 | Territory | | 11 | Parcel |

No procedure reads this table: `Type_bType` is not checked against it.

### 1.2 RMTObject (`MySQL/Tables/RMTObject.sql:35-85`)

| column | type |
|---|---|
| `ObjectHead_Parent_wClass` | SMALLINT NOT NULL |
| `ObjectHead_Parent_twObjectIx` | BIGINT NOT NULL |
| `ObjectHead_Self_wClass` | SMALLINT NOT NULL (always 72) |
| `ObjectHead_Self_twObjectIx` | BIGINT NOT NULL AUTO_INCREMENT, PRIMARY KEY |
| `ObjectHead_twEventIz` | BIGINT NOT NULL |
| `ObjectHead_wFlags` | SMALLINT NOT NULL |
| `Name_wsRMTObjectId` | VARCHAR (48) NOT NULL |
| `Type_bType`, `Type_bSubtype`, `Type_bFiction` | TINYINT UNSIGNED NOT NULL |
| `Owner_twRPersonaIx` | BIGINT NOT NULL |
| `Resource_qwResource` | BIGINT NOT NULL |
| `Resource_sName` | VARCHAR (48) NOT NULL DEFAULT '' |
| `Resource_sReference` | VARCHAR (128) NOT NULL DEFAULT '' |
| `Transform_Position_dX/dY/dZ`, `Transform_Rotation_dX/dY/dZ/dW`, `Transform_Scale_dX/dY/dZ` | DOUBLE NOT NULL |
| `Bound_dX/dY/dZ` | DOUBLE NOT NULL |
| `Properties_bLockToGround`, `_bYouth`, `_bAdult`, `_bAvatar` | TINYINT UNSIGNED NOT NULL |

Indexes on `ObjectHead_Parent_twObjectIx` and on `Name_wsRMTObjectId`. Table and columns are
`utf8mb4_unicode_ci` (line 85), so name comparison (`LIKE` in search) is case- and accent-insensitive.

The next index is the table's auto-increment counter: one more than the largest index ever inserted, including
inserts that were later rolled back (**inferred**: InnoDB does not return rolled-back values). No procedure seeds
or resets it. No terrestrial row is seeded by `Version/*.sql`.

### 1.3 RMTObjectLog (`MySQL/Tables/RMTObject.sql:103-118`)

`dtCreated DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP, twLogIx BIGINT NOT NULL AUTO_INCREMENT PRIMARY KEY,
bOp TINYINT UNSIGNED NOT NULL, dwIPAddress BINARY(4) NOT NULL, twRPersonaIx BIGINT NOT NULL, twRMTObjectIx BIGINT
NOT NULL`. Written once per successful `set_*` call (section 5.3); never read.

### 1.4 RMTSubsurface, RMTMatrix

`matrix.md` section 1.

### 1.5 Supporting tables

* **RMPObject** (`MySQL/Tables/RMPObject.sql:35-77`): the RMTObject columns with `Name_wsRMPObjectId VARCHAR (48)
  NOT NULL DEFAULT ''`, an extra `Type_bMovable TINYINT UNSIGNED NOT NULL` after `Type_bFiction`, and no
  `Properties_*` columns. Index on `ObjectHead_Parent_twObjectIx`.
* **RMPType** seed (`Version/000:76-80`): 0 '', 1 Transport, 2 Other. Not read.
* **RMEvent** (`MySQL/Tables/RMEvent.sql:21-43`): `twEventIx BIGINT AUTO_INCREMENT PRIMARY KEY, sType VARCHAR (32),
  Self_wClass TINYINT UNSIGNED, Self_twObjectIx BIGINT, Child_wClass TINYINT UNSIGNED, Child_twObjectIx BIGINT,
  wFlags SMALLINT, twEventIz BIGINT, sJSON_Object TEXT, sJSON_Child TEXT, sJSON_Change TEXT`, all NOT NULL.
* **Admin** (`MySQL/Tables/Admin.sql:25-34`): `twRPersonaIx BIGINT NOT NULL PRIMARY KEY`. Seed row: persona 1
  (`Version/000:31-33`). "anyone in this table is considered an admin" (line 22).
* **Version** (`MySQL/Tables/Version.sql:25-36`): rows 0 'Initialize Database', 1 'Copy data from old database',
  2 'Rename tmStart to tmOrigin', 3 'Convert to Z-up, rename tm to dttx, renumber celestial types'.
* **RMRoot** seed row (`Version/000:35-37`): parent (52, 1), self class 70, `twEventIz` 0, `wFlags` 32, name
  'Root', owner 1.
* **RMCType** after version 3 (`Version/003:109-133`): 0 '', 1 Universe, 2 Supercluster, 3 Galaxy Cluster,
  4 Galaxy, 5 Galaxy Sector, 6 Nebula, 7 Star Cluster, 8 Black Hole, 9 Star System, 10 Star, 11 Planet System,
  12 Planet, 13 Moon System, 14 Moon, 15 Debris System, 16 Debris, 17 Satellite System, 18 Satellite,
  19 Transport, **20 Surface**. Only the number 20 matters here (section 6.2).

### 1.6 The version files

* `Version/000-Initialize_database.sql`: the seed rows above, once (guarded by `Version.nVersion = 0`).
* `Version/001-Copy_data_from_old_database.sql:29-62`: if a schema `MVD_RP1_Map` exists, copies its RMCObject,
  RMTObject, RMTSubsurface, RMTMatrix and RMPObject rows (RMPObject only with index > 2).
* `Version/002-Rename_tmStart_to_tmOrigin.sql`: a celestial column rename.
* `Version/003-Convert_to_Z_up.sql`: converts existing rows from Y-up to Z-up, once, in one transaction
  (lines 107-418). A fresh database has nothing to convert. For data carried over, in file order:
  1. Refuses to run if any RMCObject has type 8 or above 17 (lines 95-98). Renames two celestial columns
     (100-105). Replaces RMCType (109-133), renames RMTType 1 to 'Mantle' (135-137).
  2. RMCObject (149-167): type 5→8, 13→14, 14→16, 15→18, 16→19, 17→20; position `(x, y, z) → (x, 0e0 − z, y)`;
     rotation `(qx, qy, qz, qw) → (qx, 0e0 − qz, qy, qw)`; scale `(x, y, z) → (x, z, y)`; bound `(x, y, z) →
     (x, z, y)`. RMPObject (181-190): the same four transform rules, no type change.
  3. Sets taken before any terrestrial change (197-239): `tmpRoot` = RMTObjects whose parent class is not 72;
     `tmpRootChild` = RMTObjects whose parent is in `tmpRoot` (class 72) with `tnGeometry IN (0, 2, 3)`;
     `tmpNul` = every Nul object with a class-72 parent, with its depth (longest chain of class-72 parents).
  4. RMTMatrix rows of objects that are neither Nul nor a root (246-290), from a copy `t` of the old cells:

         forward (bnMatrix > 0), Geo and Cyl:   row0 = ( t.d20, −t.d22,  t.d21,  t.d23)
                                                row1 = ( t.d00, −t.d02,  t.d01,  t.d03)
                                                row2 = ( t.d10, −t.d12,  t.d11,  t.d13)
         forward, Car:                          row0 = ( t.d00, −t.d02,  t.d01,  t.d03)
                                                row1 = (−t.d20,  t.d22, −t.d21, −t.d23)
                                                row2 = ( t.d10, −t.d12,  t.d11,  t.d13)
         inverse (bnMatrix < 0), Geo and Cyl:   row0 = ( t.d02,  t.d00,  t.d01,  t.d03)
                                                row1 = (−t.d22, −t.d20, −t.d21, −t.d23)
                                                row2 = ( t.d12,  t.d10,  t.d11,  t.d13)
         inverse, Car:                          the Car forward rule

     Every negation is written `0e0 - x` "so a zero never becomes -0" (line 40). Row 3 is not touched.
  5. Car subsurface parameters (296-304): `(dA, dB, dC) → (dA, 0e0 − dC, dB)`. Geo and Cyl parameters unchanged.
  6. RMTObject transforms and bounds (311-333), with `h = SQRT (0.5e0)`:
     not a root child: position `(x, 0e0 − z, y)`, rotation `(qx, 0e0 − qz, qy, qw)`;
     root child: position `(z, x, y)`, rotation `(h * (qx + qz), h * (qx − qz), h * (qy + qw), h * (qw − qy))`;
     always: scale `(x, z, y)`, bound `(x, z, y)`.
  7. Nul matrices rebuilt parents first (`ORDER BY nDepth, nIx`, 340-410): with `p` = the parent's forward row
     (identity if the parent is not class 72 or its index is 0; a missing parent row is an error, line 366) and
     the object's converted transform,

         a0j = R0j * s[j],  a1j = R1j * s[j],  a2j = R2j * s[j]              (R as in matrix.md 3.3; lines 370-378)
         M[i][j] = p[i][0] * a0j + p[i][1] * a1j + p[i][2] * a2j             (j = 0..2; lines 395-398)
         M[i][3] = p[i][0] * tx + p[i][1] * ty + p[i][2] * tz + p[i][3]

     then the subsurface row `(ix, 0, 0, 0, 0)`, an identity `-ix` row and `call_RMTMatrix_Inverse`. The scale is
     multiplied into the rotation **before** the parent product, unlike `call_RMTMatrix_Nul`
     (`matrix.md` 4.1), so migrated rows can differ in the last bit from rows the procedure builds.
  8. Roots keep their rows ("Roots stay identity", line 27).

---------------------------------------------------------------------------------------------------------------

## 2. Functions

`CONCAT` returns NULL if any argument is NULL; a NULL text then violates the NOT NULL of the Event columns
(an SQL error) or yields a NULL `Object` cell.

### 2.1 Format_Digits (`F/Format_Digits.sql:28-83`)

    Format_Digits (d DOUBLE, nDigit INT) RETURNS VARCHAR (32)

"d rounded to nDigit significant digits, as a JSON number: a mantissa from 1 to 10 without trailing zeros, then
e+n or e-n unless the exponent is 0" (lines 25-27). Algorithm as written:

    sNumber   = LOWER (CAST (ABS (d) AS CHAR))                    (36)   -- MySQL's text of |d|
    sSign     = IF (d < 0, '-', '')                               (37)
    nExponent = 0;  sResult = '0'                                 (44-45)

    nE = LOCATE ('e', sNumber)                                    (47)
    IF nE > 0:  nExponent = integer after the 'e';  sNumber = text before the 'e'           (48-52)
    nPoint = LOCATE ('.', sNumber);  IF nPoint = 0: nPoint = LENGTH (sNumber) + 1           (54-58)
    sDigit = sNumber without its '.'                              (61)
    nLead  = number of leading '0' characters of sDigit           (62)

    IF nLead < LENGTH (sDigit):                                   (64)   -- d is not zero
        sDigit    = first 17 characters of (sDigit without its leading zeros, followed by seventeen '0')   (66)
        nExponent = nExponent + nPoint - 2 - nLead                (67)   -- decimal exponent of the first digit
        dMantissa = ROUND (DECIMAL "D.DDDDDDDDDDDDDDDD" made of the 17 digits, nDigit - 1)   (69)
                    -- exact decimal arithmetic; rounds half away from zero at nDigit - 1 decimals
        IF dMantissa >= 10:  dMantissa = 1;  nExponent = nExponent + 1                      (71-75)
        sMantissa = dMantissa as text without trailing '0' and then without a trailing '.'  (77)
        sResult   = sSign + sMantissa + IF (nExponent = 0, '', 'e' + IF (nExponent > 0, '+', '') + nExponent)   (79)

    RETURN sResult                                                (82)

In words, with the digits `D1 D2 … Dk` (D1 ≠ 0) and decimal exponent `E` of MySQL's text of |d|
(|d| = D1.D2…Dk × 10^E):

1. zero (either sign) → `0`; NULL → `0` (every test on NULL is not true, so the default `'0'` is returned);
2. pad the digits to 17, round half up to `nDigit` significant digits; if the rounding carries out to 10, the
   mantissa becomes 1 and E grows by 1;
3. write: `-` if d < 0; the first digit; if any later digit is non-zero, `.` and the later digits with trailing
   zeros removed; then nothing if E = 0, else `e+E` for positive E, `e-|E|` for negative E. The exponent has no
   leading zeros and no padding.

MySQL's text of a DOUBLE (`CAST (ABS (d) AS CHAR)`) is the shortest decimal string that reads back as exactly d,
at most 17 significant digits, in plain or `e` notation (**inferred**: the server's `dtoa`-based conversion). The
algorithm only extracts digits and exponent from it, so whether MySQL chose plain or `e` notation does not matter.

### 2.2 Format_Double (`F/Format_Double.sql:26-43`)

    Format_Double (d DOUBLE) RETURNS VARCHAR (32)

"d with the fewest significant digits (15 to 17) that read back as exactly d" (line 25):

    nDigit = 15;  sResult = Format_Digits (d, 15)                 (33-34)
    WHILE nDigit < 17 AND sResult + 0 <> d:                       (36)   -- the text converted back to DOUBLE
        nDigit = nDigit + 1;  sResult = Format_Digits (d, nDigit) (38-39)
    RETURN sResult

Every DOUBLE in every text below goes through this function.

**Equivalent rule** (derived, and checked by me against a model of the algorithm above on 200 000 random
doubles with no mismatch; it depends on the *inferred* shortest-text property): `Format_Double (d)` is the
shortest round-trip decimal digits of d in the layout of 2.1 step 3. That is: take the digits and exponent that
JavaScript's `Number.prototype.toExponential ()` (no argument), Ryu, Grisu-exact or `repr` produce; write
`[-]D1[.D2…Dk][e±E]` with the exponent part omitted when E = 0.

Worked examples (value → text):

| value | text | | value | text |
|---|---|---|---|---|
| 0, −0, NULL | `0` | | 6371000 | `6.371e+6` |
| 1 | `1` | | 149598023000 | `1.49598023e+11` |
| −1 | `-1` | | 0.001 | `1e-3` |
| 2 | `2` | | 123.456 | `1.23456e+2` |
| 1.5 | `1.5` | | 1/3 | `3.333333333333333e-1` |
| 9.5 | `9.5` | | 2/3 | `6.666666666666666e-1` |
| 0.5 | `5e-1` | | 0.1 + 0.2 | `3.0000000000000004e-1` |
| 0.25 | `2.5e-1` | | SQRT (0.5) | `7.071067811865476e-1` |
| 0.1 | `1e-1` | | 99.99999999999999 | `9.999999999999999e+1` |
| 10 | `1e+1` | | 0.9999999999999999 | `9.999999999999999e-1` |
| 100 | `1e+2` | | 1e21 | `1e+21` |
| −90 | `-9e+1` | | 5e-324 | `5e-324` |
| 180 | `1.8e+2` | | 1.7976931348623157e308 | `1.7976931348623157e+308` |
| −122.4194 | `-1.224194e+2` | | 12345678.9 | `1.23456789e+7` |

The loop at work: 1/3 has the shortest text `0.3333333333333333` (16 digits). At 15 digits `Format_Digits` gives
`3.33333333333333e-1`, which does not read back as 1/3; at 16 digits `3.333333333333333e-1` does. For
0.9999999999999999, 15 digits rounds up and carries: `1`, which is not equal; 16 digits gives
`9.999999999999999e-1`.

### 2.3 Format_Float (`F/Format_Float.sql:26-47`)

    Format_Float (d FLOAT) RETURNS VARCHAR (32)

`nDigit = 6; sResult = Format_Digits (d, 6); fCheck (FLOAT) = sResult + 0; WHILE nDigit < 9 AND fCheck <> d:
nDigit = nDigit + 1; sResult = Format_Digits (d, nDigit); fCheck = sResult + 0`. The binary32 value is widened
to double for `Format_Digits`, whose digits are therefore those of the double (0.1f is `0.10000000149011612`);
they are rounded half up to 6, 7, 8 or 9 significant digits and the first text that converts back to the same
binary32 wins. Examples: 0.1f → `1e-1`; (1/3)f → `3.3333334e-1`; 16777216f → `1.6777216e+7`; 5778f → `5.778e+3`.
**No terrestrial or physical text uses it** (only the celestial formats do); it is listed because the request
names it.

### 2.4 Format_Double3 / Format_Double4 (`F/Format_Double3.sql:34`, `F/Format_Double4.sql:35`)

    Format_Double3 (dX, dY, dZ)     = '[' Format_Double(dX) ',' Format_Double(dY) ',' Format_Double(dZ) ']'
    Format_Double4 (dX, dY, dZ, dW) = '[' Format_Double(dX) ',' Format_Double(dY) ',' Format_Double(dZ) ',' Format_Double(dW) ']'

No spaces inside the brackets.

### 2.5 Format_Json_String (`F/Format_Json_String.sql:26-34`)

    Format_Json_String (s VARCHAR (512)) RETURNS VARCHAR (1024):   RETURN JSON_QUOTE (s)

"s as a JSON string: in quotes, with quotes, backslashes and control characters escaped" (line 25). `JSON_QUOTE`
(**inferred**, MySQL built-in): wrap in `"`; `"` → `\"`; `\` → `\\`; backspace, form feed, newline, carriage
return, tab → `\b`, `\f`, `\n`, `\r`, `\t`; any other character below U+0020 → `\u00XX` (four hex digits);
everything else, including `/`, U+007F and all non-ASCII characters, is copied unchanged. NULL in gives NULL out.
The case of the hex digits in `\u00XX` is not fixed by the sources (section 17).

### 2.6 The fragments

Every fragment except `Format_ObjectHead` starts with `, ` (comma, space) and has no trailing space.

| function | file:line | text |
|---|---|---|
| `Format_Type_T (bType, bSubtype, bFiction)` | `F/Format_Type_T.sql:34` | `, "bType": T, "bSubtype": S, "bFiction": F` |
| `Format_Type_P (bType, bSubtype, bFiction, bMovable)` | `F/Format_Type_P.sql:35` | `, "bType": T, "bSubtype": S, "bFiction": F, "bMovable": M` |
| `Format_Name (wsName VARCHAR (48))` | `F/Format_Name.sql:37` | `, "wsName": ` + Format_Json_String (wsName) |
| `Format_Position (dX, dY, dZ)` | `F/Format_Transform.sql:54` | `, "dp3Position": ` + Format_Double3 |
| `Format_Rotation (dX, dY, dZ, dW)` | `F/Format_Transform.sql:73` | `, "dq4Rotation": ` + Format_Double4 |
| `Format_Scale (dX, dY, dZ)` | `F/Format_Transform.sql:91` | `, "dd3Scale": ` + Format_Double3 |
| `Format_Bound (dX, dY, dZ)` | `F/Format_Bound.sql:34` | `, "dd3Bound": ` + Format_Double3 |
| `Format_Properties_T (bLockToGround, bYouth, bAdult, bAvatar)` | `F/Format_Properties_T.sql:35` | `, "bLockToGround": a, "bYouth": b, "bAdult": c, "bAvatar": d` |
| `Format_Resource (bSubtype, qwResource, sName, sReference)` | `F/Format_Resource.sql:28-66` | below |

Integers (`TINYINT`, `SMALLINT`, `BIGINT`) are written in plain decimal by `CAST (… AS CHAR)`.

**Format_Resource** (returns VARCHAR (2048)):

    sName_ = sName                                                           (41)   -- VARCHAR (128)
    IF SUBSTRING (sName, 1, 1) = '~':                                        (43)
        n = LOCATE (':', sName)                                              (45)   -- 1-based, 0 if none
        IF n > 0 AND LENGTH (sName) = n + 10:                                (46)   -- LENGTH counts bytes
            sName_ = 'https://' + SUBSTRING (sName, 2, n - 2) + '-cdn.rp1.com/sector/'
                   + SUBSTRING (sName, n + 1, 1) + '/' + SUBSTRING (sName, n + 2, 3) + '/'
                   + SUBSTRING (sName, n + 5, 3) + '/' + SUBSTRING (sName, n + 1, 10) + '.json'       (48)

    IF bSubtype = 255:   ', "sAttachment": ' + Format_Json_String (sReference)                        (54-55)
    ELSE:                ', "Resource": { "qwResource": ' + qwResource + ', "sName": ' + Format_Json_String (sName_)
                         + ', "sReference": ' + Format_Json_String (sReference) + ' }'               (56-64)

`SUBSTRING (s, pos, len)` is 1-based and counts characters. Example: `~abc:0123456789` → n = 5 → sName
`https://abc-cdn.rp1.com/sector/0/123/456/0123456789.json`. Only the text is rewritten; the stored
`Resource_sName` is not. For subtype 255 ("An attachment point (subtype 255) sends its reference as sAttachment",
line 27) `qwResource` and `sName` are not sent at all. Rendered:

    , "Resource": { "qwResource": 0, "sName": "", "sReference": "" }
    , "sAttachment": "campus.msf"

**Format_Change** (`F/Format_Change.sql:33`): `CONCAT (INSERT (sFragment, 1, 1, '{'), ' }')` — the fragment's
leading comma becomes `{` and ` }` is appended: `, "wsName": "x"` → `{ "wsName": "x" }`.

**Format_ObjectHead** (`F/Format_ObjectHead.sql:38-55`; arguments Parent_wClass, Parent_twObjectIx, Self_wClass,
Self_twObjectIx, wFlags, twEventIz) — no leading comma, and `twEventIz` is written **before** `wFlags`:

    "ObjectHead": { "Parent": { "wClass": PC, "twObjectIx": PI }, "Self": { "wClass": SC, "twObjectIx": SI }, "twEventIz": EZ, "wFlags": FL }

**Format_Control** (`F/Format_Control.sql:37-53`; Self_wClass, Self_twObjectIx, Child_wClass, Child_twObjectIx,
wFlags, twEventIz) — here `wFlags` comes before `twEventIz`:

    { "Self": { "wClass": SC, "twObjectIx": SI }, "Child": { "wClass": CC, "twObjectIx": CI }, "wFlags": FL, "twEventIz": EZ }

### 2.7 Format_RMTObject and Json_RMTObject (`F/Json_RMTObject.sql`)

`Format_RMTObject (twRMTObjectIx BIGINT) RETURNS TEXT` (lines 28-94): reads the row and concatenates, in this
order, `Format_Type_T`, `Format_Name`, `Format_Position`, `Format_Rotation`, `Format_Scale`, `Format_Bound`,
`Format_Resource (t.Type_bSubtype, …)`, `Format_Properties_T`. NULL when the row does not exist. The owner and the
stored `ObjectHead_wFlags` are not in it.

`Json_RMTObject (twRMTObjectIx BIGINT, wFlags SMALLINT) RETURNS TEXT` (lines 100-137):

    nChildren = (count of RMTObject rows with ObjectHead_Parent_wClass = 72 AND ObjectHead_Parent_twObjectIx = ix)
              + (count of RMPObject rows with ObjectHead_Parent_wClass = 72 AND ObjectHead_Parent_twObjectIx = ix)      (113-114)

    '{ ' + Format_ObjectHead (t.Parent_wClass, t.Parent_twObjectIx, t.Self_wClass, t.Self_twObjectIx, wFlags, t.ObjectHead_twEventIz)
         + Format_RMTObject (ix) + ', "nChildren": ' + nChildren + ' }'                                               (116-131)

`wFlags` is the argument, not the stored column. The whole text is one line. Template:

    { "ObjectHead": { "Parent": { "wClass": PC, "twObjectIx": PI }, "Self": { "wClass": 72, "twObjectIx": SI }, "twEventIz": EZ, "wFlags": FL }, "bType": T, "bSubtype": S, "bFiction": F, "wsName": "NAME", "dp3Position": [x,y,z], "dq4Rotation": [x,y,z,w], "dd3Scale": [x,y,z], "dd3Bound": [x,y,z], "Resource": { "qwResource": QW, "sName": "RN", "sReference": "RR" }, "bLockToGround": a, "bYouth": b, "bAdult": c, "bAvatar": d, "nChildren": N }

Example (parent 72/5, object 9, event counter 3, read as the subject of an update):

    { "ObjectHead": { "Parent": { "wClass": 72, "twObjectIx": 5 }, "Self": { "wClass": 72, "twObjectIx": 9 }, "twEventIz": 3, "wFlags": 32 }, "bType": 8, "bSubtype": 0, "bFiction": 0, "wsName": "San Francisco", "dp3Position": [-2.7061745e+6,-4.26105925e+6,3.88572575e+6], "dq4Rotation": [0,0,7.071067811865476e-1,7.071067811865476e-1], "dd3Scale": [1,1,1], "dd3Bound": [1.5e+4,1.2e+4,5e+2], "Resource": { "qwResource": 0, "sName": "", "sReference": "" }, "bLockToGround": 0, "bYouth": 0, "bAdult": 0, "bAvatar": 0, "nChildren": 2 }

With subtype 255 the `"Resource": { … }` member is replaced by `"sAttachment": "RR"`.

### 2.8 Format_RMPObject and Json_RMPObject (`F/Json_RMPObject.sql`)

`Format_RMPObject (twRMPObjectIx)` (lines 28-88): `Format_Type_P`, `Format_Name (p.Name_wsRMPObjectId)`,
`Format_Position`, `Format_Rotation`, `Format_Scale`, `Format_Bound`, `Format_Resource (p.Type_bSubtype, …)`. No
properties.

`Json_RMPObject (twRMPObjectIx, wFlags)` (lines 94-130): `nChildren` = count of RMPObject rows with parent class 73
and parent index = ix (line 107); text `'{ ' + Format_ObjectHead (…) + Format_RMPObject (ix) + ', "nChildren": ' +
nChildren + ' }'`. Template:

    { "ObjectHead": { "Parent": { "wClass": PC, "twObjectIx": PI }, "Self": { "wClass": 73, "twObjectIx": SI }, "twEventIz": EZ, "wFlags": FL }, "bType": T, "bSubtype": S, "bFiction": F, "bMovable": M, "wsName": "NAME", "dp3Position": [x,y,z], "dq4Rotation": [x,y,z,w], "dd3Scale": [x,y,z], "dd3Bound": [x,y,z], "Resource": { "qwResource": QW, "sName": "RN", "sReference": "RR" }, "nChildren": N }

### 2.9 ArcLength (`F/ArcLength.sql:25-56`)

    ArcLength (dRadius, dX0, dY0, dZ0, dX, dY, dZ — all DOUBLE) RETURNS DOUBLE

    dNormal = dRadius / SQRT ((dX * dX) + (dY * dY) + (dZ * dZ))          (45)
    dX = dX * dNormal;  dY = dY * dNormal;  dZ = dZ * dNormal             (47-49)
    dX = dX - dX0;      dY = dY - dY0;      dZ = dZ - dZ0                 (51-53)
    RETURN (2.0 * dRadius) * ASIN (SQRT ((dX * dX) + (dY * dY) + (dZ * dZ)) / (2.0 * dRadius))        (55)

"arc length = 2 * radius * arcsin (distance / (2 * radius))"; "This function assumes dX0, dY0, and dZ0 have
already been normalized to dRadius" (lines 40-43). `(dX, dY, dZ) = (0, 0, 0)` divides by zero; an `ASIN`
argument above 1 → NULL. Only caller: `search_RMTObject`. Measured (`measured.md`): the caller is an
`INSERT ... SELECT`, and under the default mode the division by zero there is an error, not NULL, so the search
answers -1.

### 2.10 IPstob (`F/IPstob.sql:25-33`)

`IPstob (sIPAddress VARCHAR (16)) RETURNS BINARY(4)`: `UNHEX (HEX (INET_ATON (sIPAddress)))` — dotted-quad text to
4 bytes, most significant first. `HEX` writes no leading zeros, so a first octet of 0 gives fewer than 4 bytes,
right-padded with 0x00 (octets shifted). Text that `INET_ATON` cannot parse (an IPv6 form such as
`::ffff:127.0.0.1`) gives NULL, and the log insert then fails on its NOT NULL column (**inferred**; section 14
item 9). `IPbtos` in the same file (lines 43-57) is unused.

### 2.11 Functions in the folder that the terrestrial procedures do not call

`Descendant_T` (`F/Descendant_T.sql:25-64`: 1 if the "ancestor" is the object or one of its RMTObject ancestors,
else 0) is called by no MySQL routine; the SQL Server search uses it (section 12). `Format_Float`,
`Format_Orbit_Spin` (`Format_Orbit`, `Format_Spin`, `Format_Ring`), `Format_Precession`, `Format_Placement_C`,
`Format_Properties_C`, `Format_Color_C`, `Format_Type_C`, `Descendant_C`, `IsBody_C`, `IsRing_C`, `Json_RMCObject`,
`Json_RMRoot`, the date and time functions: celestial or root only. `Table_Error.sql`, `Table_Event.sql`,
`Table_Object.sql`, `Table_Results.sql` contain only comments (the temporary-table shapes).

---------------------------------------------------------------------------------------------------------------

## 3. Shared procedures

### 3.1 call_Error (`MySQL/Procedures/call_Error.sql:25-39`)

    call_Error (IN dwError INT, IN sError VARCHAR (255), INOUT nError INT)
        nError = IFNULL (nError, 0);  INSERT Error (dwError, sError);  nError = nError + 1

### 3.2 call_Event_Push (`MySQL/Procedures/ETL/call_Event_Push.sql:29-41`)

    call_Event_Push (OUT bError INT)
        INSERT INTO RMEvent (sType, Self_wClass, Self_twObjectIx, Child_wClass, Child_twObjectIx, wFlags, twEventIz,
                             sJSON_Object, sJSON_Child, sJSON_Change)
        SELECT the same columns FROM Event ORDER BY nOrder ASC                (34-38)
        bError = IF (ROW_COUNT () > 0, 0, 1)                                  (40)

An empty Event list is reported as an error (section 14 item 5). `RMEvent.twEventIx` is assigned by
auto-increment in `nOrder` order.

### 3.3 etl_Events (`MySQL/Procedures/ETL/etl_Events.sql:29-75`) — how a pushed event reaches a client

`etl_Events (OUT bError INT)`: in one transaction takes the 100 RMEvent rows with the smallest `twEventIx`,
returns them as result set 0 (one column `Object`, ordered by `twEventIx`), deletes them, returns result set 1
`SELECT COUNT(*) AS nCount FROM RMEvent`, sets `bError = 0`. Text of each row (lines 48-57):

    { "sType": "TYPE", "pControl": CONTROL, "pObject": sJSON_Object, "pChild": sJSON_Child, "pChange": sJSON_Change }

with CONTROL = `Format_Control (Self_wClass, Self_twObjectIx, Child_wClass, Child_twObjectIx, wFlags, twEventIz)`.
`sType` is inserted between quotes without escaping. The service calls it once a second (plus a 100 ms timer),
parses each row and emits it as the event `refresh` to the room `GLOBALREFRESH`, repeating at once while
`nCount > 0` (`svc/utils.js:125-172`).

Example, a rename of object 9 whose counter was 3:

    { "sType": "NAME", "pControl": { "Self": { "wClass": 72, "twObjectIx": 9 }, "Child": { "wClass": 0, "twObjectIx": 0 }, "wFlags": 16, "twEventIz": 3 }, "pObject": { "wsName": "Mission" }, "pChild": { }, "pChange": { } }

---------------------------------------------------------------------------------------------------------------

## 4. Service entry

### 4.1 The action list (`svc/Handlers/RMTObject.js`)

The handler is constructed with the REST name `'rmtobject'`, a REST action map served by `RunQuery`, and a
Socket.IO action map served by `RunQuery2` (lines 30-193). `Param: 0/1` in each entry is not read by `utils.js`
(the test that used it is commented out, `utils.js:70`).

**Socket.IO: 14 actions** (13 call a procedure, 1 reads a file). The procedure receives, in this order: the
session's IP address, the session's persona index (or 0 when the session has none; `utils.js:72`), the `aData`
values in the order listed, and `@result` for the OUT parameter (**adapter**, `Compose` lines 60-120).

| # | event | lines | procedure | `aData`, in order |
|---|---|---|---|---|
| 1 | `RMTObject:update` | 51-57 | `get_RMTObject_Update` | `twRMTObjectIx` |
| 2 | `RMTObject:search` | 58-64 | `search_RMTObject` | `twRMTObjectIx`, `dX`, `dY`, `dZ`, `sText` |
| 3 | `RMTObject:info` | 65-67 | none: method `Info` (196-199) | reads `pData.sType`, `pData.twRMTObjectIx` |
| 4 | `RMTObject:bound` | 69-77 | `set_RMTObject_Bound` | `twRMTObjectIx`, `Bound_dX`, `Bound_dY`, `Bound_dZ` |
| 5 | `RMTObject:name` | 79-87 | `set_RMTObject_Name` | `twRMTObjectIx`, `Name_wsRMTObjectId` |
| 6 | `RMTObject:owner` | 89-97 | `set_RMTObject_Owner` | `twRMTObjectIx`, `Owner_twRPersonaIx` |
| 7 | `RMTObject:properties` | 99-107 | `set_RMTObject_Properties` | `twRMTObjectIx`, `Properties_bLockToGround`, `Properties_bYouth`, `Properties_bAdult`, `Properties_bAvatar` |
| 8 | `RMTObject:resource` | 109-117 | `set_RMTObject_Resource` | `twRMTObjectIx`, `Resource_qwResource`, `Resource_sName`, `Resource_sReference` |
| 9 | `RMTObject:rmpobject_close` | 119-127 | `set_RMTObject_RMPObject_Close` | `twRMTObjectIx`, `twRMPObjectIx_Close`, `bDeleteAll` |
| 10 | `RMTObject:rmpobject_open` | 129-142 | `set_RMTObject_RMPObject_Open` | `twRMTObjectIx`, `Name_wsRMPObjectId`, `Type_bType`, `Type_bSubtype`, `Type_bFiction`, `Type_bMovable`, `Owner_twRPersonaIx`, `Resource_qwResource`, `Resource_sName`, `Resource_sReference`, `Transform_Position_dX`, `Transform_Position_dY`, `Transform_Position_dZ`, `Transform_Rotation_dX`, `Transform_Rotation_dY`, `Transform_Rotation_dZ`, `Transform_Rotation_dW`, `Transform_Scale_dX`, `Transform_Scale_dY`, `Transform_Scale_dZ`, `Bound_dX`, `Bound_dY`, `Bound_dZ` |
| 11 | `RMTObject:rmtobject_close` | 144-152 | `set_RMTObject_RMTObject_Close` | `twRMTObjectIx`, `twRMTObjectIx_Close`, `bDeleteAll` |
| 12 | `RMTObject:rmtobject_open` | 154-169 | `set_RMTObject_RMTObject_Open` | `twRMTObjectIx`, `Name_wsRMTObjectId`, `Type_bType`, `Type_bSubtype`, `Type_bFiction`, `Owner_twRPersonaIx`, `Resource_qwResource`, `Resource_sName`, `Resource_sReference`, `Transform_Position_dX`, `Transform_Position_dY`, `Transform_Position_dZ`, `Transform_Rotation_dX`, `Transform_Rotation_dY`, `Transform_Rotation_dZ`, `Transform_Rotation_dW`, `Transform_Scale_dX`, `Transform_Scale_dY`, `Transform_Scale_dZ`, `Bound_dX`, `Bound_dY`, `Bound_dZ`, `Properties_bLockToGround`, `Properties_bYouth`, `Properties_bAdult`, `Properties_bAvatar`, `bCoord`, `dA`, `dB`, `dC` |
| 13 | `RMTObject:transform` | 171-180 | `set_RMTObject_Transform` | `twRMTObjectIx`, `Transform_Position_dX`, `Transform_Position_dY`, `Transform_Position_dZ`, `Transform_Rotation_dX`, `Transform_Rotation_dY`, `Transform_Rotation_dZ`, `Transform_Rotation_dW`, `Transform_Scale_dX`, `Transform_Scale_dY`, `Transform_Scale_dZ`, `bCoord`, `dA`, `dB`, `dC` |
| 14 | `RMTObject:type` | 182-190 | `set_RMTObject_Type` | `twRMTObjectIx`, `Type_bType`, `Type_bSubtype`, `Type_bFiction` |

**REST: 2 actions** (`POST <prefix>rmtobject/<action>`, **adapter** `mvsf/handler.js:33`). The procedure receives
the IP address, the `aData` values and `@result` — **no persona** (`utils.js:46`).

| action | lines | procedure | `aData` |
|---|---|---|---|
| `update` | 34-40 | `get_RMTObject` | `twRMTObjectIx` |
| `search` | 41-47 | `search_RMTObject` | `twRMTObjectIx`, `dX`, `dY`, `dZ`, `sText` |

No handler action reaches `set_RMTObject_Campus_*`, `set_RMTObject_Fabric_*`, `get_RMTObject_Compute`,
`call_RMTObject_Compute` or `call_RMTObject_Parent_Geo` (section 13).

### 4.2 `RMTObject:info` (`svc/utils.js:174-197`)

No database. If the service has no info table: `{ nResult: -2 }`. Otherwise `twRMTObjectIx` is written in decimal
and left-padded with `0` to 10 characters `d0…d9`, and the file
`<g_pInfo[sType]><sType>\<d0>\<d1d2d3>\<d4d5d6>\<d0…d9>.json` (backslash separators, lines 180-183) is read as
UTF-8. Read error: `{ nResult: -1 }`. Success: `{ nResult: 0, sData: <file text> }`.

### 4.3 Value conversion (**adapter**, `Compose` lines 96-114)

For each `aData` name, `pData[name]` is taken:

| JSON value | sent as |
|---|---|
| a finite number | that number |
| a string | the string after escaping (below), as a string |
| `null` | SQL NULL |
| anything else: missing, `true` / `false`, object, array, NaN, ±Infinity | the call is not made; response `{ nResult: -1, aResultSet: [] }` |

String escaping for Socket.IO actions (escape type 2): characters U+0000-U+001F and U+007F-U+009F are deleted,
then `'` → `''`, `\` → `\\`, `"` → `\"`. For REST actions (default type): no deletion, the same three
replacements. The escaped string is then bound as a statement parameter, so the database receives the escaped
form literally: a name `O'Neil` is stored as `O''Neil` (**inferred** from the adapter binding with `?` after
escaping by hand). Names are positional for the database: only the order of `aData` matters.

Conversion to the procedure's parameter types is MySQL's (**inferred**): a number or numeric string for a DOUBLE
parameter is converted to the nearest double; for BIGINT and TINYINT UNSIGNED it is rounded to an integer; a value
outside the type's range, a string longer than the VARCHAR length, or a non-numeric string for a numeric
parameter is an SQL error in strict mode (response `{ nResult: -1, aResultSet: [] }`).

### 4.4 Response shape (`svc/utils.js:42-119`; **adapter** `Exec` lines 122-156)

The statement is `CALL <proc>(?, …, @result); SELECT @result AS result;`. The response passed to the
acknowledgement is

    { nResult: <value of @result after the call>, aResultSet: [ <result set 0>, <result set 1>, … ] }

where each result set is an array of row objects keyed by column name, in the order the procedure produced them.
A compose failure or any SQL error gives `{ nResult: -1, aResultSet: [] }`. `RunQuery2` does not join rooms or
send `recover`. Row shapes used below:

    { "Object": "<object text>" }                 objects (section 2.7, 2.8)
    { "dwError": <int>, "sError": "<text>" }      errors
    { "twRMTObjectIx": <int> }                    new terrestrial child
    { "twRMPObjectIx": <int> }                    new physical child

---------------------------------------------------------------------------------------------------------------

## 5. Core helpers

### 5.1 call_RMTObject_Validate (`T/call_RMTObject_Validate.sql:25-62`)

    (IN twRPersonaIx BIGINT, IN twRMTObjectIx BIGINT, OUT ObjectHead_Parent_wClass SMALLINT,
     OUT ObjectHead_Parent_twObjectIx BIGINT, INOUT nError INT)

1. `bAdmin = 1` if a row of `Admin` has this `twRPersonaIx`, else 0 (lines 34-40).
2. Read the object's `ObjectHead_Parent_wClass`, `ObjectHead_Parent_twObjectIx` into the OUT parameters
   (42-45); `nCount` = 1 if the row exists, else 0 (47).
3. Exactly one of, first match wins (49-61):

| test | error |
|---|---|
| `twRPersonaIx <= 0` | 1, `twRPersonaIx is invalid` |
| `twRMTObjectIx <= 0` | 2, `twRMTObjectIx is invalid` |
| `nCount <> 1` | 3, `twRMTObjectIx is unknown` |
| `bAdmin = 0` | 4, `Invalid rights` |

### 5.2 call_RMTObject_Event (`T/call_RMTObject_Event.sql:25-44`)

`(IN twRMTObjectIx BIGINT, OUT twEventIz BIGINT, OUT bError INT)`: read the object's `ObjectHead_twEventIz` into
`twEventIz` (32-35); `UPDATE … SET ObjectHead_twEventIz = ObjectHead_twEventIz + 1` (39-41);
`bError = IF (ROW_COUNT () = 1, 0, 1)` (43). The event carries the counter value **before** the increment. A
missing object gives `bError = 1`.

### 5.3 call_RMTObject_Log (`T/call_RMTObject_Log.sql:25-41`)

`(IN bOp TINYINT UNSIGNED, IN sIPAddress VARCHAR (16), IN twRPersonaIx BIGINT, IN twRMTObjectIx BIGINT, OUT bError
INT)`: `INSERT INTO RMTObjectLog (bOp, dwIPAddress, twRPersonaIx, twRMTObjectIx) VALUES (bOp, IPstob (sIPAddress),
twRPersonaIx, twRMTObjectIx)`; `bError = IF (ROW_COUNT () = 1, 0, 1)`.

### 5.4 call_RMTObject_Select (`T/call_RMTObject_Select.sql:25-36`) and call_RMPObject_Select (`P/call_RMPObject_Select.sql:25-36`)

`(IN nResultSet INT)`. One result set, one column `Object`:

    SELECT Json_RMTObject (x.ObjectHead_Self_twObjectIx, IF (nResultSet = 0, 32, 16)) AS `Object`
      FROM Results AS x WHERE x.nResultSet = nResultSet

(`Json_RMPObject` in the physical one.) So the head's `wFlags` is 32 for result set 0 and 16 for any other. There
is no ORDER BY: rows come in the order they were inserted into `Results` (**inferred**: scan of a keyless
temporary table).

---------------------------------------------------------------------------------------------------------------

## 6. Validators

All take `(IN ObjectHead_Parent_wClass SMALLINT, IN ObjectHead_Parent_twObjectIx BIGINT, IN twRMTObjectIx BIGINT,
<fields>, INOUT nError INT)` and add error **21** for each failed test. Inside one validator the tests on
different fields are independent (they accumulate); `NULL` / `invalid` on the same field are IF / ELSEIF.
`x <> x` is the NaN test; MySQL has no NaN, so it never fires there, but it does in a port (keep the message).

### 6.1 Name (`T/call_RMTObject_Validate_Name.sql:34-37`)

`Name_wsRMTObjectId IS NULL` → `Name_wsRMTObjectId is NULL`. Nothing else: empty names and duplicates pass.

### 6.2 Type (`T/call_RMTObject_Validate_Type.sql:25-103`)

Fields `Type_bType`, `Type_bSubtype`, `Type_bFiction` (TINYINT UNSIGNED). Reads first (45-67):
parent class 71 → `Parent_bType` from RMCObject; parent class 72 → `Parent_bType`, `Parent_bSubtype` from
RMTObject; `twRMTObjectIx > 0` → `Self_bSubtype` from RMTObject. Then, in order:

| line | test | message |
|---|---|---|
| 71-74 | `Type_bType IS NULL` | `Type_bType is NULL` |
| 77-79 | `Type_bSubtype IS NULL` | `Type_bSubtype is NULL` |
| 80-83 | else `twRMTObjectIx > 0 AND (Type_bSubtype = 255) <> (Self_bSubtype = 255)` | `Type_bSubtype can't change to or from 255` |
| 85-87 | `Type_bFiction IS NULL` | `Type_bFiction is NULL` |
| 88-90 | else `Type_bFiction NOT BETWEEN 0 AND 1` | `Type_bFiction is invalid` |
| 93-95 | parent class = 71 `AND Parent_bType <> 20` | `Parent's Type_bType must be equal to SURFACE when its parent's class is RMCOBJECT` |
| 96-98 | else parent class = 72 `AND Type_bType < Parent_bType` | `Type_bType must be greater than or equal to its parent's Type_bType` |
| 99-101 | else parent class = 72 `AND Type_bType = Parent_bType AND Type_bSubtype <= Parent_bSubtype` | `Type_bSubtype must be greater than its parent's Type_bType` |

The last message names `Type_bType` where it means the subtype; reproduce it as written. A parent of class 70
(root) has no parent rule. There is no upper bound on `Type_bType` and no check against RMTType.

### 6.3 Owner (`T/call_RMTObject_Validate_Owner.sql:34-40`)

`Owner_twRPersonaIx IS NULL` → `Owner_twRPersonaIx is NULL`; else `NOT BETWEEN 1 AND 0x0000FFFFFFFFFFFC`
(281474976710652) → `Owner_twRPersonaIx is invalid`. The persona is not looked up anywhere.

### 6.4 Resource (`T/call_RMTObject_Validate_Resource.sql:36-47`)

Three independent tests: `Resource_qwResource is NULL`, `Resource_sName is NULL`, `Resource_sReference is NULL`.

### 6.5 Bound (`T/call_RMTObject_Validate_Bound.sql:36-58`)

For each of `Bound_dX`, `Bound_dY`, `Bound_dZ` in that order: `IS NULL OR x <> x` → `Bound_dX is NULL or NaN`;
else `< 0` → `Bound_dX is invalid` (and the same with `dY`, `dZ`). Zero is accepted.

### 6.6 Properties (`T/call_RMTObject_Validate_Properties.sql:37-67`)

For each of `Properties_bLockToGround`, `Properties_bYouth`, `Properties_bAdult`, `Properties_bAvatar` in that
order: `IS NULL` → `<name> is NULL`; else `NOT BETWEEN 0 AND 1` → `<name> is invalid`.

### 6.7 Transform (`T/call_RMTObject_Validate_Transform.sql:43-84`) and Coord_Nul (`T/call_RMTObject_Validate_Coord_Nul.sql:43-84`)

Identical bodies. For each of the ten fields in the order `Transform_Position_dX, _dY, _dZ,
Transform_Rotation_dX, _dY, _dZ, _dW, Transform_Scale_dX, _dY, _dZ`: `IS NULL OR x <> x` →
`<name> is NULL or NaN`. No range test (a zero quaternion or zero scale passes). No terrestrial procedure calls
`call_RMTObject_Validate_Transform` (the calls are commented out, e.g. `T/set_RMTObject_RMTObject_Open.sql:114`);
`Coord_Nul` is what runs.

### 6.8 Coord_Car (`T/call_RMTObject_Validate_Coord_Car.sql:36-49`)

Fields `dX, dY, dZ` (the caller's `dA, dB, dC`): `dX is NULL or NaN`, `dY is NULL or NaN`, `dZ is NULL or NaN`.

### 6.9 Coord_Cyl (`T/call_RMTObject_Validate_Coord_Cyl.sql:36-55`)

| field | test | message |
|---|---|---|
| `dTheta` (= dA) | NULL / NaN | `dTheta is NULL or NaN` |
| | else `NOT BETWEEN -180 AND 180` | `dTheta is invalid` |
| `dY` (= dB) | NULL / NaN | `dY is NULL or NaN` |
| `dRadius` (= dC) | NULL / NaN | `dRadius is NULL or NaN` |
| | else `= 0` | `dRadius is invalid` |

### 6.10 Coord_Geo (`T/call_RMTObject_Validate_Coord_Geo.sql:36-58`)

| field | test | message |
|---|---|---|
| `dLatitude` (= dA) | NULL / NaN | `dLatitude is NULL or NaN` |
| | else `NOT BETWEEN -180 AND 180` | `dLatitude is invalid` |
| `dLongitude` (= dB) | NULL / NaN | `dLongitude is NULL or NaN` |
| | else `NOT BETWEEN -180 AND 180` | `dLongitude is invalid` |
| `dRadius` (= dC) | NULL / NaN | `dRadius is NULL or NaN` |
| | else `= 0` | `dRadius is invalid` |

Latitude is tested against ±180, not ±90. The documentation states the validator this way
(`Docs/RMTObject-Call.md:975` "Latitude must be -180 to +180") while its concept page says "-90 to +90 degrees"
(`Docs/Core-Concepts.md:93`); implement ±180. A negative radius is valid (`matrix.md` 4.3, 4.4).

### 6.11 Campus (`T/call_RMTObject_Validate_Campus.sql:37-67`)

For `dLatitude_Min`, `dLatitude_Max`, `dLongitude_Min`, `dLongitude_Max` in that order: `<name> is NULL or NaN`;
else `NOT BETWEEN -180 AND 180` → `<name> is invalid`. No ordering test between Min and Max.

### 6.12 The physical validators used by `rmpobject_open`

`P/call_RMPObject_Validate_Name`, `_Owner`, `_Resource`, `_Transform`, `_Bound` are the terrestrial files with
`RMT` replaced by `RMP` (I compared them mechanically: no other difference). So: `Name_wsRMPObjectId is NULL`; the
owner, resource, ten-field transform and bound rules and messages of 6.3, 6.4, 6.7, 6.5.

`P/call_RMPObject_Validate_Type.sql:25-114` (fields `Type_bType`, `Type_bSubtype`, `Type_bFiction`,
`Type_bMovable`): parent class 72 → `Parent_bType` from RMTObject (46-51). Then:

| line | test | message |
|---|---|---|
| 72-74 | `Type_bType IS NULL` | `Type_bType is NULL` |
| 78-80 | `Type_bSubtype IS NULL` | `Type_bSubtype is NULL` |
| 81-83 | else `twRMPObjectIx > 0 AND (Type_bSubtype = 255) <> (Self_bSubtype = 255)` | `Type_bSubtype can't change to or from 255` |
| 86-91 | `Type_bFiction` NULL / `NOT BETWEEN 0 AND 1` | `Type_bFiction is NULL` / `Type_bFiction is invalid` |
| 94-99 | `Type_bMovable` NULL / `NOT BETWEEN 0 AND 1` | `Type_bMovable is NULL` / `Type_bMovable is invalid` |
| 102-104 | parent class = 72 `AND Parent_bType <> 11` | `Parent's Type_bType must be equal to PARCEL when its parent's class is RMTOBJECT` |

The two ordering rules for a physical parent are commented out (105-112).

---------------------------------------------------------------------------------------------------------------

## 7. Event procedures

Each returns `OUT bError INT`. The pattern for a field change is

    CALL call_RMTObject_Event (twRMTObjectIx, twEventIz, bError)           -- counter + 1, old value kept
    IF bError = 0:  UPDATE the columns;  bError = IF (ROW_COUNT () = 1, 0, 1)
    IF bError = 0:  INSERT one Event row;  bError = IF (ROW_COUNT () = 1, 0, 1)

and every such Event row has `Self = (72, twRMTObjectIx)`, `Child = (0, 0)`, `wFlags = 16`, `twEventIz` = the
counter before the increment, `sJSON_Child = '{ }'`, `sJSON_Change = '{ }'`. Only `sType` and `sJSON_Object`
differ:

| § | procedure | columns written | sType | sJSON_Object |
|---|---|---|---|---|
| 7.2 | `call_RMTObject_Event_Name.sql:38-66` | `Name_wsRMTObjectId` | `NAME` | `{ "wsName": "NAME" }` |
| 7.3 | `call_RMTObject_Event_Type.sql:40-70` | `Type_bType`, `Type_bSubtype`, `Type_bFiction` | `TYPE` | `{ "bType": T, "bSubtype": S, "bFiction": F }` |
| 7.5 | `call_RMTObject_Event_Resource.sql:40-73` | `Resource_qwResource`, `Resource_sName`, `Resource_sReference` | `RESOURCE` | `{ "Resource": { "qwResource": QW, "sName": "RN", "sReference": "RR" } }`, or `{ "sAttachment": "RR" }` when the object's stored `Type_bSubtype` is 255 |
| 7.6 | `call_RMTObject_Event_Bound.sql:40-70` | `Bound_dX`, `_dY`, `_dZ` | `BOUND` | `{ "dd3Bound": [x,y,z] }` |
| 7.7 | `call_RMTObject_Event_Properties.sql:41-72` | the four `Properties_*` | `PROPERTIES` | `{ "bLockToGround": a, "bYouth": b, "bAdult": c, "bAvatar": d }` |
| 7.8 | `call_RMTObject_Event_Transform.sql:47-92` | the ten `Transform_*` | `TRANSFORM` | `{ "dp3Position": [x,y,z], "dq4Rotation": [x,y,z,w], "dd3Scale": [x,y,z] }` |

Each `sJSON_Object` is `Format_Change (<fragment>)` of the **arguments** (section 2.6), not of the row re-read.

### 7.1 call_RMTObject_Event — section 5.2.

### 7.4 call_RMTObject_Event_Owner (`T/call_RMTObject_Event_Owner.sql:26-38`)

"The owner is not sent to the client, so a change of owner queues no event" (line 25). Only
`UPDATE … SET Owner_twRPersonaIx`; `bError = IF (ROW_COUNT () = 1, 0, 1)`. The event counter is **not**
incremented and no Event row is written.

### 7.8 call_RMTObject_Event_Transform — note

The row is updated with the as-sent transform and the text is made from the as-sent transform (lines 50-61,
78-86). The caller then replaces the stored transform (`matrix.md` section 5.5). The event is not regenerated.

### 7.9 call_RMTObject_Event_RMTObject_Open (`T/call_RMTObject_Event_RMTObject_Open.sql:25-95`)

Arguments: the parent `twRMTObjectIx`, then name, type (3), owner, resource (3), transform (10), bound (3),
properties (4), `OUT twRMTObjectIx_Open BIGINT`, `OUT bError INT`.

1. `call_RMTObject_Event (parent, twEventIz, bError)` (62).
2. If ok: insert the RMTObject row with parent `(72, parent)`, self class 72, `ObjectHead_twEventIz = 0`,
   `ObjectHead_wFlags = 32` and the arguments (65-67); `bError = IF (ROW_COUNT () = 1, 0, 1)` (69).
3. If ok: `twRMTObjectIx_Open = LAST_INSERT_ID ()` (73); insert the Event row (75-90):

| field | value |
|---|---|
| sType | `RMTOBJECT_OPEN` |
| Self | 72, parent |
| Child | 72, new index |
| wFlags | 1 |
| twEventIz | the parent's counter before the increment |
| sJSON_Object | `{ }` |
| sJSON_Child | `Format_Change (Format_RMTObject (new index))` — the new row re-read: `{ "bType": T, "bSubtype": S, "bFiction": F, "wsName": "NAME", "dp3Position": [x,y,z], "dq4Rotation": [x,y,z,w], "dd3Scale": [x,y,z], "dd3Bound": [x,y,z], "Resource": { … }, "bLockToGround": a, "bYouth": b, "bAdult": c, "bAvatar": d }` |
| sJSON_Change | `{ }` |

The child text is taken while the row still holds the as-sent transform; the head and `nChildren` are not in it.

### 7.10 call_RMTObject_Event_RMTObject_Close (`T/call_RMTObject_Event_RMTObject_Close.sql:25-87`)

`(IN twRMTObjectIx, IN twRMTObjectIx_Close, OUT bError)`. Creates temporary lists `TObject` and `PObject`
(40-49); `call_RMTObject_Event (parent …)` (51); if ok `call_RMTObject_Delete_Descendants (twRMTObjectIx_Close,
bError)` (55); if ok `call_RMPObject_Delete_Descendants (NULL, bError)` (60); if ok one Event row (65-80): sType
`RMTOBJECT_CLOSE`, Self (72, parent), Child (72, closed index), wFlags 2, the counter before the increment, and
`{ }` for all three texts. Drops both lists. One event for the whole subtree; the deleted descendants get none.

### 7.11 call_RMTObject_Event_RMPObject_Open (`T/call_RMTObject_Event_RMPObject_Open.sql:25-97`)

Arguments: parent `twRMTObjectIx`, name, type (4), owner, resource (3), transform (10), bound (3),
`INOUT twRMPObjectIx_Open BIGINT`, `OUT bError INT`, `IN bReparent TINYINT UNSIGNED` (0 from every terrestrial
caller).

1. `call_RMTObject_Event (parent …)` (61).
2. If ok and `bReparent = 0`: insert the RMPObject row with parent `(72, parent)`, self class 73, counter 0,
   flags 32 and the arguments (66-68); `bError = IF (ROW_COUNT () = 1, 0, 1)`;
   `twRMPObjectIx_Open = LAST_INSERT_ID ()` (70-72).
3. If ok: Event row (77-92): sType `RMPOBJECT_OPEN`, Self (72, parent), Child (73, new index), wFlags 1, the
   parent's counter before the increment, sJSON_Object `{ }`, sJSON_Child
   `Format_Change (Format_RMPObject (new index))` = `{ "bType": T, "bSubtype": S, "bFiction": F, "bMovable": M,
   "wsName": "NAME", "dp3Position": [x,y,z], "dq4Rotation": [x,y,z,w], "dd3Scale": [x,y,z], "dd3Bound": [x,y,z],
   "Resource": { … } }`, sJSON_Change `{ }`.

No matrix or subsurface row is made for a physical object, and its transform is stored as sent.

### 7.12 call_RMTObject_Event_RMPObject_Close (`T/call_RMTObject_Event_RMPObject_Close.sql:25-75`)

`(IN twRMTObjectIx, IN twRMPObjectIx_Close, OUT bError, IN bReparent)`. Creates the list `PObject` (40-43);
`call_RMTObject_Event (parent …)` (45); if ok and `bReparent = 0`: `call_RMPObject_Delete_Descendants
(twRMPObjectIx_Close, bError)` (49); if ok one Event row (54-69): sType `RMPOBJECT_CLOSE`, Self (72, parent),
Child (73, closed index), wFlags 2, the counter before the increment, `{ }` three times. Drops the list.

---------------------------------------------------------------------------------------------------------------

## 8. Delete descendants

### 8.1 call_RMTObject_Delete_Descendants (`T/call_RMTObject_Delete_Descendants.sql:25-112`)

`(IN twRMTObjectIx BIGINT, OUT bError INT)`, writing into the caller's list `TObject`.

* With an index (60-83): `TObject` := the RMTObject row with self class 72 and that index, plus, repeatedly,
  every RMTObject whose parent is (72, a member). `nCount = 1`.
* With NULL (36-59; used by the celestial callers only): the roots are the RMTObjects whose parent is
  (71, a member of the caller's list `CObject`). `nCount = 0`.

Then (85-111), each step only if the previous left `bError = 0`:

1. delete every RMTMatrix row whose `bnMatrix` is `+ix` or `−ix` of a member; `bError = IF (ROW_COUNT () >=
   nCount, 0, 1)`;
2. delete every RMTSubsurface row of a member; same test;
3. delete every RMTObject row of a member; same test.

So with an index, a target that does not exist, or has no matrix row, or has no subsurface row, is an error.

### 8.2 call_RMPObject_Delete_Descendants (`P/call_RMPObject_Delete_Descendants.sql:25-93`)

`(IN twRMPObjectIx BIGINT, OUT bError INT)`, writing into the caller's list `PObject`.

* With an index (60-83): the RMPObject with self class 73 and that index, plus every RMPObject whose parent is
  (73, a member). `nCount = 1`.
* With NULL (36-59): the roots are the RMPObjects whose parent is (72, a member of `TObject`), then their
  class-73 descendants. `nCount = 0`.

Then delete those RMPObject rows; `bError = IF (ROW_COUNT () >= nCount, 0, 1)` (87-91).

Deleted rows free no index for reuse, write no log row and no event of their own.

---------------------------------------------------------------------------------------------------------------

## 9. The common skeleton of the set procedures

Parameters: always `IN sIPAddress VARCHAR (16), IN twRPersonaIx BIGINT, IN twRMTObjectIx BIGINT` first and
`OUT nResult INT` last. Body (shown for `T/set_RMTObject_Bound.sql`, line numbers in brackets):

    nError = 0;  bCommit = 0                                              [38-39]
    create the Error list and the Event list                              [46-67]
    twRPersonaIx  = IFNULL (twRPersonaIx,  0)                             [69]
    twRMTObjectIx = IFNULL (twRMTObjectIx, 0)                             [70]
    START TRANSACTION                                                     [72]

    CALL call_RMTObject_Validate (…)                                      [74]      -- errors 1 / 2 / 3 / 4, at most one
    IF nError = 0:  STEP V  (field validation, errors 21 / 99 / 5 / 6)    [75-78]

    IF nError = 0:                                                        [80]
        STEP E  (the event procedure, giving bError)                      [82]
        IF bError = 0:  STEP S;  bCommit = 1                              [83-85]
        ELSE:           call_Error (-1, MSG, nError)                      [87]

    IF bCommit = 1:                                                       [91]
        bCommit = 0
        CALL call_RMTObject_Log (OP, sIPAddress, twRPersonaIx, LOGGED, bError)                         [95]
        IF bError = 0:
            CALL call_Event_Push (bError)                                 [98]
            IF bError = 0:  bCommit = 1
            ELSE:           call_Error (-9, 'Failed to push events', nError)                           [103]
        ELSE:               call_Error (-8, 'Failed to log action', nError)                            [106]

    IF bCommit = 0:  SELECT dwError, sError FROM Error;  ROLLBACK         [110-114]
    ELSE:            COMMIT                                               [116]
    drop both lists                                                       [119-120]
    nResult = bCommit - 1 - nError                                        [122]

Evaluation order of the checks, and which stop: `call_RMTObject_Validate` stops at its first failing test and,
if it fails, nothing else is checked. STEP V runs only when it passed, and inside STEP V every validator runs and
every failing field adds a row (accumulate). STEP E runs only with no error so far. Errors −1, −8, −9 are
mutually exclusive.

---------------------------------------------------------------------------------------------------------------

## 10. The actions, one by one

Each action is given as: (1) handler entry, (2) parameters and conversion, (3) checks in order, (4) reads and
writes in order, (5) result and event text, (6) shape and transaction. "Literal" is what the MySQL text does;
where section 14 gives a different intended behaviour the action says so.

### 10.1 REST `update` → get_RMTObject (`T/get_RMTObject.sql:25-106`)

1. `svc/Handlers/RMTObject.js:34-40`; call `get_RMTObject (ip, twRMTObjectIx, @result)`.
2. `IN sIPAddress VARCHAR (16), IN twRMTObjectIx BIGINT, OUT nResult BIGINT`. No persona.
3. One check: read `Type_bType` of the object into `bType` (57-59); `bType IS NULL` (no such object, or NULL
   index) → `bError = 1` (61-64). No error row is written and no error result set is returned.
4. Reads only. `Results` := `(0, ix)` (68-72); then `(1, child)` for every RMTObject with parent `(72, ix)` when
   `bType <> 11` (76-81), or for every RMPObject with parent `(72, ix)` when `bType = 11` (83-88). No ORDER BY
   (**inferred**: index order, ascending child index).
5. Success: result set 0 = one row `Object` = `Json_RMTObject (ix, 32)`; result set 1 = one row per child,
   `Json_RMTObject (child, 16)` or, for a Parcel, `Json_RMPObject (child, 16)` (91-97). Templates in 2.7, 2.8.
6. `nResult = bCommit - bError - 1` (105): 0 on success with exactly two result sets (the second may be empty);
   −2 with no result set when the object does not exist. No transaction, no write, no rights check.

### 10.2 `RMTObject:update` → get_RMTObject_Update (`T/get_RMTObject_Update.sql:25-127`)

1. `RMTObject.js:51-57`; call `get_RMTObject_Update (ip, persona, twRMTObjectIx, @result)`.
2. `IN sIPAddress VARCHAR (16), IN twRPersonaIx BIGINT, IN twRMTObjectIx BIGINT, OUT nResult BIGINT`. NULL persona
   and NULL index become 0 (55-56).
3. Checks: (a) `twRPersonaIx < 0` → 1, `Session is invalid` (58-61); (b) `twRMTObjectIx <= 0` → 2,
   `TObject is invalid` (63-66). (a) and (b) are independent and both rows can appear. Only if neither fired:
   (c) the object does not exist → 3, `TObject does not exist` (80, 113). Persona 0 is accepted and no admin
   right is needed.
4. Reads only: `bType` (70-72); `Results (0, ix)` (74-78); children as in 10.1 but `ORDER BY` child index
   ascending (84-100).
5. Success: result set 0 = one row `Json_RMTObject (ix, 32)`; result set 1 = the children in ascending index
   order, `Json_RMTObject (child, 16)`, or `Json_RMPObject (child, 16)` when the object's `Type_bType = 11`
   (103-109). Failure: one result set of error rows (117-120).
6. `nResult = bCommit - 1 - nError` (125): 0, or −2 (one error), or −3 (errors 1 and 2 together). No
   transaction, no write: the event counter is not touched and nothing is logged.

Which children are listed depends only on the object's type: a Parcel (11) lists its physical children, every
other type its terrestrial children. `nChildren` in the text counts both kinds regardless (2.7).

### 10.3 `RMTObject:search` and REST `search` → section 12.

### 10.4 `RMTObject:info` → section 4.2.

### 10.5 The six field actions

All follow section 9 exactly. STEP V receives `(ObjectHead_Parent_wClass, ObjectHead_Parent_twObjectIx,
twRMTObjectIx, <fields>, nError)` with the object's real parent. STEP S is empty. LOGGED is `twRMTObjectIx`.
The −1 message is `Failed to update RMTObject` in all six.

| action | procedure (file `T/…`) | parameters after the first three, with SQL types | STEP V | STEP E | OP |
|---|---|---|---|---|---|
| `RMTObject:name` | `set_RMTObject_Name.sql` (25-32; V 75, E 80, −1 85, log 93) | `Name_wsRMTObjectId VARCHAR (48)` | 6.1 | 7.2 | 1 |
| `RMTObject:type` | `set_RMTObject_Type.sql` (25-34; V 77, E 82, −1 87, log 95) | `Type_bType`, `Type_bSubtype`, `Type_bFiction` TINYINT UNSIGNED | 6.2 | 7.3 | 2 |
| `RMTObject:owner` | `set_RMTObject_Owner.sql` (25-32; V 75, E 80, −1 85, log 93) | `Owner_twRPersonaIx BIGINT` | 6.3 | 7.4 | 3 |
| `RMTObject:resource` | `set_RMTObject_Resource.sql` (25-34; V 77, E 82, −1 87, log 95) | `Resource_qwResource BIGINT`, `Resource_sName VARCHAR (48)`, `Resource_sReference VARCHAR (128)` | 6.4 | 7.5 | 4 |
| `RMTObject:bound` | `set_RMTObject_Bound.sql` (25-34; V 77, E 82, −1 87, log 95) | `Bound_dX`, `Bound_dY`, `Bound_dZ` DOUBLE | 6.5 | 7.6 | 8 |
| `RMTObject:properties` | `set_RMTObject_Properties.sql` (25-35; V 78, E 83, −1 88, log 96) | `Properties_bLockToGround`, `_bYouth`, `_bAdult`, `_bAvatar` TINYINT UNSIGNED | 6.6 | 7.7 | 9 |

For each:

3. Checks in order: Validate (1 / 2 / 3 / 4, stops); the field validator (21, accumulating per field); then the
   write. Failure of the write → −1; of the log → −8 `Failed to log action`; of the push → −9
   `Failed to push events`.
4. Writes on success, in order: the object's `ObjectHead_twEventIz + 1` (not for owner); the field columns;
   one Event row (not for owner); one RMTObjectLog row `(OP, ip, persona, twRMTObjectIx)`; the Event row copied
   to RMEvent. No child count, matrix or subsurface row changes.
5. Result on success: no result set. Event: the row of section 7 for the field, delivered as in 3.3, e.g. for
   `bound`

       { "sType": "BOUND", "pControl": { "Self": { "wClass": 72, "twObjectIx": IX }, "Child": { "wClass": 0, "twObjectIx": 0 }, "wFlags": 16, "twEventIz": EZ }, "pObject": { "dd3Bound": [x,y,z] }, "pChild": { }, "pChange": { } }

   The type rule of `RMTObject:type` uses the object's real parent: class 71 → the parent's type must be 20;
   class 72 → the two ordering rules; and the subtype may not change to or from 255. Children are not
   re-checked against the new type.
6. `{ nResult: 0, aResultSet: [] }` on success; on failure `{ nResult: -1 - n, aResultSet: [ [ error rows ] ] }`
   and everything rolled back.

**`RMTObject:owner` as written never succeeds**: `call_RMTObject_Event_Owner` queues no event and
`call_Event_Push` treats an empty list as failure, so a valid call ends with the error row
`(-9, 'Failed to push events')`, `nResult = -2`, and a rollback. Intended: success with no event (section 14
item 5).

### 10.6 `RMTObject:transform` → set_RMTObject_Transform (`T/set_RMTObject_Transform.sql:25-181`)

1. `RMTObject.js:171-180`.
2. After the first three: `Transform_Position_dX, _dY, _dZ`, `Transform_Rotation_dX, _dY, _dZ, _dW`,
   `Transform_Scale_dX, _dY, _dZ` DOUBLE (30-39); `bCoord TINYINT UNSIGNED` (40); `dA, dB, dC DOUBLE` (41-43);
   `OUT nResult INT`.
3. Checks: Validate (89). Then by `bCoord` (92-106), one validator:

   | bCoord | validator | fields checked |
   |---|---|---|
   | 0 | 6.7 Coord_Nul | the ten transform fields |
   | 1 | 6.8 Coord_Car | `dA, dB, dC` as `dX, dY, dZ` |
   | 2 | 6.9 Coord_Cyl | `dA, dB, dC` as `dTheta, dY, dRadius` |
   | 3 | 6.10 Coord_Geo | `dA, dB, dC` as `dLatitude, dLongitude, dRadius` |
   | anything else, NULL | — | 99, `bCoord is invalid` (105) |

   For bCoord 1-3 the ten transform fields are not checked, and for bCoord 0 `dA, dB, dC` are not checked.
4. On success, in order:
   1. `call_RMTObject_Event_Transform` (111): counter + 1; the ten columns := the as-sent values; Event row
      `TRANSFORM` with the as-sent values (7.8). This happens for every bCoord.
   2. Delete the object's two RMTMatrix rows and its RMTSubsurface row (114-121; counts not checked).
   3. Build the new rows by bCoord (127-139): `call_RMTMatrix_Nul (ParentClass, ParentIx, ix, transform)`, or
      `call_RMTMatrix_Car / _Cyl / _Geo (ix, dA, dB, dC)` — `matrix.md` section 4.
   4. `call_RMTMatrix_Relative (ParentClass, ParentIx, ix)` (141): the ten transform columns are overwritten
      with the decomposition of the parent-relative matrix — `matrix.md` section 5. When the parent is not
      terrestrial this is where the d22/d23 defect applies (`matrix.md` 10 item 1).
   5. Log row `(5, ip, persona, ix)` (153); push.
   The −1 message is `Failed to update RMTObject` (145).
5. No result set. One event, `TRANSFORM`, whose `pObject` is
   `{ "dp3Position": [x,y,z], "dq4Rotation": [x,y,z,w], "dd3Scale": [x,y,z] }` of the **as-sent** values. A
   later `update` returns the recomputed values. For bCoord 0 they equal the as-sent ones only up to rounding and
   quaternion normalisation, and only when the scale is (1, 1, 1) and the parent is terrestrial (`matrix.md`
   section 9 item 1 and section 10 item 1); for bCoord 1-3 they are unrelated to the as-sent ones.
6. As section 9. With bCoord 1-3 the transform fields must still be numbers: a NULL goes straight into NOT NULL
   columns in step 4.1 (SQL error, response `{ nResult: -1, aResultSet: [] }`). The object's descendants are
   not recomputed.

### 10.7 `RMTObject:rmtobject_open` → set_RMTObject_RMTObject_Open (`T/set_RMTObject_RMTObject_Open.sql:25-196`)

1. `RMTObject.js:154-169`.
2. After the first three (30-58): `Name_wsRMTObjectId VARCHAR (48)`; `Type_bType, Type_bSubtype, Type_bFiction`
   TINYINT UNSIGNED; `Owner_twRPersonaIx BIGINT`; `Resource_qwResource BIGINT`, `Resource_sName VARCHAR (48)`,
   `Resource_sReference VARCHAR (128)`; the ten transform DOUBLEs; `Bound_dX, _dY, _dZ` DOUBLE; the four
   `Properties_*` TINYINT UNSIGNED; `bCoord TINYINT UNSIGNED`; `dA, dB, dC` DOUBLE; `OUT nResult INT`.
   `twRMTObjectIx` is the **parent**.
3. Checks: Validate on the parent (107). If it passed, **all** of these run and accumulate, in this order
   (110-132), each called with `(72, twRMTObjectIx, 0, …)` — parent class 72, parent index = the parent, own
   index 0:
   Name 6.1; Type 6.2 (so: type >= the parent's type; if equal, subtype > the parent's subtype; the 255 rule is
   skipped because the own index is 0); Owner 6.3; Resource 6.4; Bound 6.5; Properties 6.6; then the coordinate
   validator chosen by `bCoord` exactly as in 10.6, or 99 `bCoord is invalid` (131).
4. On success, in order:
   1. `call_RMTObject_Event_RMTObject_Open` (137, section 7.9): parent counter + 1; new row inserted (counter 0,
      flags 32, parent `(72, parent)`, as-sent fields); Event row `RMTOBJECT_OPEN`.
   2. Matrix rows for the new index (140-152): `call_RMTMatrix_Nul (72, parent, new, transform)` or
      `call_RMTMatrix_Car / _Cyl / _Geo (new, dA, dB, dC)`.
   3. `call_RMTMatrix_Relative (72, parent, new)` (154): the new row's ten transform columns are overwritten.
   4. Result set `SELECT twRMTObjectIx_Open AS twRMTObjectIx` (156).
   5. Log row `(14, ip, persona, parent)` (168); push.
   The −1 message is `Failed to insert RMTObject` (160).
5. Result set 0: one row `{ "twRMTObjectIx": <new index> }`. Event:

       { "sType": "RMTOBJECT_OPEN", "pControl": { "Self": { "wClass": 72, "twObjectIx": PARENT }, "Child": { "wClass": 72, "twObjectIx": NEW }, "wFlags": 1, "twEventIz": EZ }, "pObject": { }, "pChild": { "bType": T, "bSubtype": S, "bFiction": F, "wsName": "NAME", "dp3Position": [x,y,z], "dq4Rotation": [x,y,z,w], "dd3Scale": [x,y,z], "dd3Bound": [x,y,z], "Resource": { "qwResource": QW, "sName": "RN", "sReference": "RR" }, "bLockToGround": a, "bYouth": b, "bAdult": c, "bAvatar": d }, "pChange": { } }

   with the **as-sent** transform in `pChild` (and `"sAttachment": "RR"` in place of `"Resource"` for subtype
   255).
6. `{ nResult: 0, aResultSet: [ [ { twRMTObjectIx } ] ] }`. If the log or push fails after step 4.4 the caller
   gets the index set followed by the error set, `nResult` −2, and the insert is rolled back (the index is not
   reused). The parent's `nChildren` grows by one simply because the row exists. As in 10.6 the ten transform
   fields must be numbers for every bCoord.

### 10.8 `RMTObject:rmtobject_close` → set_RMTObject_RMTObject_Close (`T/set_RMTObject_RMTObject_Close.sql:25-145`)

1. `RMTObject.js:144-152`.
2. `IN twRMTObjectIx_Close BIGINT, IN bDeleteAll TINYINT UNSIGNED, OUT nResult INT`. NULLs become 0 (71-74).
3. Checks: Validate on `twRMTObjectIx` (78). If it passed: `nCount` = (RMTObject rows with parent
   `(72, twRMTObjectIx_Close)`) + (RMPObject rows with parent `(72, twRMTObjectIx_Close)`) (81-91); then
   `twRMTObjectIx_Close <= 0` → 5, `twRMTObjectIx_Close is invalid` (93-95); else `bDeleteAll = 0 AND nCount > 0`
   → 6, `twRMTObjectIx_Close is not empty` (96-98).
   Not checked: that the object to close exists, that it is a child of `twRMTObjectIx`, that it differs from
   `twRMTObjectIx`.
4. On success (`call_RMTObject_Event_RMTObject_Close`, 104; sections 7.10, 8): counter of `twRMTObjectIx` + 1;
   the subtree rooted at `twRMTObjectIx_Close` is collected; its RMTMatrix rows (both signs), RMTSubsurface rows
   and RMTObject rows are deleted, each delete having to remove at least one row; every RMPObject under any
   deleted terrestrial object, with its physical descendants, is deleted; Event row `RMTOBJECT_CLOSE`; log row
   `(15, ip, persona, twRMTObjectIx)` (117); push. The −1 message is `Failed to delete RMTObject` (109) — this is
   what a non-existent target produces.
5. No result set. Event:

       { "sType": "RMTOBJECT_CLOSE", "pControl": { "Self": { "wClass": 72, "twObjectIx": PARENT }, "Child": { "wClass": 72, "twObjectIx": CLOSED }, "wFlags": 2, "twEventIz": EZ }, "pObject": { }, "pChild": { }, "pChange": { } }

6. As section 9. `bDeleteAll` non-zero deletes the whole subtree with this one event.

### 10.9 `RMTObject:rmpobject_open` → set_RMTObject_RMPObject_Open (`T/set_RMTObject_RMPObject_Open.sql:25-152`)

1. `RMTObject.js:129-142`.
2. After the first three (30-51): `Name_wsRMPObjectId VARCHAR (48)`; `Type_bType, Type_bSubtype, Type_bFiction,
   Type_bMovable` TINYINT UNSIGNED; `Owner_twRPersonaIx BIGINT`; `Resource_qwResource BIGINT`,
   `Resource_sName VARCHAR (48)`, `Resource_sReference VARCHAR (128)`; the ten transform DOUBLEs;
   `Bound_dX, _dY, _dZ` DOUBLE; `OUT nResult INT`. No `bCoord`.
3. Checks: Validate on the parent (96). If it passed, all of these run and accumulate (99-104), each with
   `(72, twRMTObjectIx, 0, …)`: physical Name, Type, Owner, Resource, Transform, Bound (section 6.12). The type
   validator requires the parent's `Type_bType` to be 11 (Parcel).
4. On success: `call_RMTObject_Event_RMPObject_Open (…, twRMPObjectIx_Open, bError, 0)` (109, section 7.11):
   parent counter + 1; RMPObject row inserted (counter 0, flags 32, parent `(72, parent)`, fields as sent);
   Event row `RMPOBJECT_OPEN`. Result set `SELECT twRMPObjectIx_Open AS twRMPObjectIx` (112). Log row
   `(16, ip, persona, parent)` (124); push. The −1 message is `Failed to insert RMPObject` (116). No matrix
   rows; the transform stays as sent.
5. Result set 0: `{ "twRMPObjectIx": <new index> }`. Event `pControl` Self (72, parent), Child (73, new),
   wFlags 1; `pChild` = `{ "bType": T, "bSubtype": S, "bFiction": F, "bMovable": M, "wsName": "NAME",
   "dp3Position": [x,y,z], "dq4Rotation": [x,y,z,w], "dd3Scale": [x,y,z], "dd3Bound": [x,y,z], "Resource": { … } }`;
   `pObject` and `pChange` `{ }`.
6. As 10.7 point 6.

### 10.10 `RMTObject:rmpobject_close` → set_RMTObject_RMPObject_Close (`T/set_RMTObject_RMPObject_Close.sql:25-138`)

1. `RMTObject.js:119-127`.
2. `IN twRMPObjectIx_Close BIGINT, IN bDeleteAll TINYINT UNSIGNED, OUT nResult INT`. NULLs become 0 (71-74).
3. Checks: Validate on `twRMTObjectIx` (78). If it passed: `nCount` = number of **RMTObject** rows with parent
   `(73, twRMPObjectIx_Close)` (81-84) — always 0; then `twRMPObjectIx_Close <= 0` → 5,
   `twRMPObjectIx_Close is invalid` (86-88); else `bDeleteAll = 0 AND nCount > 0` → 6,
   `twRMPObjectIx_Close is not empty` (89-91) — never fires as written (section 14 item 6).
4. On success (`call_RMTObject_Event_RMPObject_Close (…, bError, 0)`, 97; sections 7.12, 8.2): counter of
   `twRMTObjectIx` + 1; the physical object and all its physical descendants deleted (at least one row must go);
   Event row `RMPOBJECT_CLOSE`; log row `(17, ip, persona, twRMTObjectIx)` (110); push. The −1 message is
   `Failed to update RMTObject` (102) as written; intended `Failed to delete RMPObject` (section 14 item 10).
5. No result set. Event `pControl` Self (72, parent), Child (73, closed), wFlags 2; all three texts `{ }`.
6. As section 9.

---------------------------------------------------------------------------------------------------------------

## 11. Result texts at a glance

| action | result sets on success | event(s) pushed (sType; Self; Child; wFlags) |
|---|---|---|
| REST `update` | `[Object]`, `[Object…]` | none |
| `RMTObject:update` | `[Object]`, `[Object…]` | none |
| `RMTObject:name` | none | `NAME`; (72, ix); (0, 0); 16 |
| `RMTObject:type` | none | `TYPE`; (72, ix); (0, 0); 16 |
| `RMTObject:owner` | none | none (and as written the call fails, −9) |
| `RMTObject:resource` | none | `RESOURCE`; (72, ix); (0, 0); 16 |
| `RMTObject:bound` | none | `BOUND`; (72, ix); (0, 0); 16 |
| `RMTObject:properties` | none | `PROPERTIES`; (72, ix); (0, 0); 16 |
| `RMTObject:transform` | none | `TRANSFORM`; (72, ix); (0, 0); 16 |
| `RMTObject:rmtobject_open` | `[{ twRMTObjectIx }]` | `RMTOBJECT_OPEN`; (72, parent); (72, new); 1 |
| `RMTObject:rmtobject_close` | none | `RMTOBJECT_CLOSE`; (72, parent); (72, closed); 2 |
| `RMTObject:rmpobject_open` | `[{ twRMPObjectIx }]` | `RMPOBJECT_OPEN`; (72, parent); (73, new); 1 |
| `RMTObject:rmpobject_close` | none | `RMPOBJECT_CLOSE`; (72, parent); (73, closed); 2 |
| `RMTObject:search`, REST `search` | section 12 | none |
| `RMTObject:info` | `{ nResult, sData }` | none |

`twEventIz` in every event is the Self object's counter before this call incremented it. Failure of any action
that reached the database returns exactly one more result set, the error rows.

---------------------------------------------------------------------------------------------------------------

## 12. search_RMTObject (`T/search_RMTObject.sql:25-182`)

### 12.1 Signature

    (IN sIPAddress VARCHAR (16), IN twRPersonaIx BIGINT, IN twRMTObjectIx BIGINT,
     IN dX DOUBLE, IN dY DOUBLE, IN dZ DOUBLE, IN sText VARCHAR (48))                  — seven IN, no OUT

`sIPAddress` and `twRPersonaIx` are not used. No transaction, nothing written.

### 12.2 The text, step by step

    bError  INT                    -- no DEFAULT: NULL                                              (38)
    bCommit INT DEFAULT 0                                                                           (39)
    nError  INT                    -- NULL; call_Error treats it as 0                               (40)
    dRadius = 6371000              -- "where do we get this?"                                       (46)
    dHeight = SQRT ((dX * dX) + (dY * dY) + (dZ * dZ))                                              (47)
    dNormal = IF (dHeight > 0, dRadius / dHeight, 1.0)                                              (48)
    lists: Error; Result (nOrder INT AUTO_INCREMENT PRIMARY KEY, ObjectHead_Self_twObjectIx BIGINT,
                          dFactor DOUBLE, dDistance DOUBLE)                                         (51-65)

    bType = Type_bType of object twRMTObjectIx                                                      (67-69)
    IF bType IS NULL:  bError = 1                                                                   (71-74)

    IF bError = 0:                                                                                  (76)
        sText = TRIM (IFNULL (sText, ''))                                                           (78)
        IF sText <> '':                                                                             (80)
            dX = dX * dNormal;  dY = dY * dNormal;  dZ = dZ * dNormal                               (84-86)
            Result := the first 10 of                                                               (88-104)
                o = RMTObject, m = its forward RMTMatrix row (objects without one are skipped)
                WHERE o.Name_wsRMTObjectId LIKE CONCAT (sText, '%')
                  AND o.Type_bType BETWEEN bType + 1 AND 9
                ORDER BY POW (4.0, o.Type_bType - 7) * ArcLength (dRadius, dX, dY, dZ, m.d03, m.d13, m.d23),
                         o.Name_wsRMTObjectId
              each stored as ( o.ObjectHead_Self_twObjectIx,
                               dFactor   = POW (4.0, o.Type_bType - 7),
                               dDistance = IF (dHeight > 0, dRadius, ArcLength (dRadius, dX, dY, dZ, m.d03, m.d13, m.d23)) )
            result set A  (106-121), ORDER BY nOrder
            result set B  (125-164), ORDER BY nOrder, nAncestor
        ELSE:
            two empty result sets (`SELECT NULL AS Unused LIMIT 0`, twice)                          (166-167)
        bCommit = 1                                                                                 (170)
    ELSE:
        call_Error (1, 'twRMTObjectIx is invalid', nError)                                          (172)

    IF bCommit = 0:  SELECT dwError, sError FROM Error                                              (175-178)

Result set A columns, in order: `ObjectHead_wClass_Parent`, `ObjectHead_twParentIx`, `ObjectHead_wClass_Object`,
`ObjectHead_twObjectIx`, `ObjectHead_wFlags` (the stored one), `ObjectHead_twEventIz`, `Name_wsRMTObjectId`,
`Type_bType`, `Type_bSubtype`, `Type_bFiction`, `nOrder`, `dFactor`, `dDistance`. These are raw columns, not
object text; the doubles are numbers, not `Format_Double` text.

Result set B: for each result, its chain of RMTObject ancestors (parent matched on index and class, so the chain
stops at the first non-terrestrial parent); rows with `nAncestor > 0` only; the first ten columns of A, then
`nOrder`, `nAncestor` (1 = parent, 2 = grandparent …). An ancestor shared by several results appears once per
result.

The `LIKE` is a prefix match in the column's collation (case- and accent-insensitive); `%` and `_` in the search
text act as wildcards. `nOrder` starts at 1 (**inferred**: MySQL auto-increment).

### 12.3 What actually happens (literal)

* In the procedure: `bError` is NULL or 1, never 0, so the search body never runs. Every call returns one result
  set with the single row `(1, 'twRMTObjectIx is invalid')`.
* Through `RMTObject:search`: the service sends eight arguments (ip, persona, the five `aData`, `@result`) to a
  procedure with seven parameters — an SQL error before anything runs. Response
  `{ nResult: -1, aResultSet: [] }`. (**adapter**)
* Through REST `search`: seven arguments (ip, the five `aData`, `@result`) for seven parameters, so the call is
  accepted with every value shifted one place: `twRPersonaIx` := `twRMTObjectIx`, `twRMTObjectIx` := `dX`,
  `dX` := `dY`, `dY` := `dZ`, `dZ` := `sText` (a text for a DOUBLE: an SQL error in strict mode unless it is
  numeric), `sText` := the current value of the session variable `@result`. If it gets as far as running it
  returns the error row above, and `nResult` is whatever `@result` held before (NULL, or the status of the
  previous call on that pooled connection). (**adapter**, **inferred**)

### 12.4 Intended behaviour — section 14 items 1-4.

---------------------------------------------------------------------------------------------------------------

## 13. Procedures in the folder that no handler action reaches

These are specified because they are in the folder. `set_RMTObject_Campus_Open` and `set_RMTObject_Fabric_Open`
are, in addition, **not present in a database built from these files**: each of the three files that defines one
ends with `DROP PROCEDURE IF EXISTS …` after its own `CREATE` (`T/set_RMTObject_Campus_Open_Earth.sql:369-370`,
`T/set_RMTObject_Fabric_Open_Earth.sql:277-278`, `T/set_RMTObject_Fabric_Open_Misc.sql:305-306`: "this procedure
shouldn't always be added to the database, but there's no way to only add it based on a condition"). The SQL
Server files do the same. The documentation confirms it for Fabric_Open: "Each file drops the procedure again at
its end, so an installed database does not contain it; to use one, run that file's `CREATE PROCEDURE` on its own"
(`Docs/RMTObject-Set.md:592`). The documentation does not say what calls any procedure of this section (D.4).

### 13.1 call_RMTObject_Compute (`T/call_RMTObject_Compute.sql:44-254`)

    (IN dRad DOUBLE, IN dHeight DOUBLE, IN dDepth DOUBLE,
     OUT dLatitude DOUBLE, OUT dLongitude DOUBLE, OUT dRadius DOUBLE, OUT Bound_dX DOUBLE, OUT Bound_dY DOUBLE, OUT Bound_dZ DOUBLE)

Needs the caller's list `_Node (dLatitude DOUBLE, dLongitude DOUBLE)` and uses the scratch index `S = 999999999`
(rows `S`, `−S` of RMTMatrix and `S` of RMTSubsurface).

1. For each node (98-105): `dX = dRad * COS (RADIANS (lat)) * COS (RADIANS (lon))`,
   `dY = dRad * COS (RADIANS (lat)) * SIN (RADIANS (lon))`, `dZ = dRad * SIN (RADIANS (lat))`
   (products left to right: `(dRad * cos) * cos`).
2. `dLat_Min, dLat_Max, dLon_Min, dLon_Max` over the nodes (109-115). `dLat_Mid = (dLat_Min + dLat_Max) / 2`
   (117).
3. If `dLon_Max - dLon_Min > 270` (120): `dLon_Min` = least longitude `>= 0`, `dLon_Max` = greatest longitude
   `< 0`, `dLon_Mid = (dLon_Min + dLon_Max + 360) / 2`, and if `dLon_Mid > 180` then `dLon_Mid = dLon_Mid - 360`
   (122-137). Otherwise `dLon_Mid = (dLon_Min + dLon_Max) / 2` (139).
4. Loop `WHILE bDone = 0 AND bIter < 10` (144-216):
   1. delete the scratch rows (148-149); `call_RMTMatrix_Geo (S, dLat_Mid, dLon_Mid, dRad, nResult)` (153);
   2. with `m` = the inverse row `−S`, for each node (157-161):
      `dX_ = (m.d00 * dX) + (m.d01 * dY) + (m.d02 * dZ) + (m.d03 * 1)`, and rows 1, 2 for `dY_`, `dZ_`;
   3. `dX_Min, dX_Max, dY_Min, dY_Max, dZ_Min, dZ_Max` over the nodes (165-167);
      `dX_Mid = (dX_Min + dX_Max) / 2`, `dY_Mid = (dY_Min + dY_Max) / 2` (169-170);
   4. if `ABS (dX_Mid) > 0.000001 OR ABS (dY_Mid) > 0.000001` (181): `dX_Mid = dX_Mid * 0.97`,
      `dY_Mid = dY_Mid * 0.97`, `dZ_Mid = 0` (185-188); with `m` = the forward row `S` (192-197):
      `dX = (m.d00 * dX_Mid) + (m.d01 * dY_Mid) + (m.d02 * dZ_Mid) + (m.d03 * 1)`, and rows 1, 2 for `dY`, `dZ`;
      `dZ = SQRT ((dRad * dRad) - (dX * dX) - (dY * dY)) * (CASE WHEN dZ < 0 THEN -1 ELSE 1 END)` (201);
      `dLat_Mid = DEGREES (ASIN (dZ / dRad))`, `dLon_Mid = DEGREES (ATAN2 (dY, dX))` (207-208);
      `bIter = bIter + 1`. Otherwise `bDone = 1`.
5. After the loop (220-232): `dX = (dX_Max - dX_Min) / 2`; `dY = (dY_Max - dY_Min) / 2`;
   `dX_Bound = dX * (dRad + dHeight) / dRad`; `dY_Bound = dY * (dRad + dHeight) / dRad`;
   `dZ = IF (dX > dY, dX, dY)`; `dZ = dZ * (dRad - dDepth) / dRad`;
   `dZ = SQRT (((dRad - dDepth) * (dRad - dDepth)) - (dZ * dZ))`; `dZ_Bound = dRad + dHeight - dZ`.
6. Delete the scratch rows (238-239). Outputs (244-249): `dLatitude = dLat_Mid`, `dLongitude = dLon_Mid`,
   `dRadius = dZ`, `Bound_dX = dX_Bound * 2`, `Bound_dY = dY_Bound * 2`, `Bound_dZ = dZ_Bound`.

`ATAN2 (dY, dX)` is the two-argument arctangent with the **y component first**. If the loop ends by count rather
than by convergence, the box values belong to the tenth origin while `dLat_Mid`, `dLon_Mid` are already the
eleventh guess. The procedure also saves, clears and restores the session's `SQL_SAFE_UPDATES` (92-93, 251).

### 13.2 get_RMTObject_Compute (`T/get_RMTObject_Compute.sql:44-286`)

`(IN dRad DOUBLE, IN dHeight DOUBLE, IN dDepth DOUBLE)`: the same computation, line for line (steps 1-6 at lines
92-233), ending with one result set of raw doubles (276-281): `dLatitude, dLongitude, dRadius, Bound_dX,
Bound_dY, Bound_dZ`. It reads `_Node` (99), which only `set_RMTObject_Campus_Open` creates; nothing calls it.

### 13.3 call_RMTObject_Parent_Geo (`T/call_RMTObject_Parent_Geo.sql:25-180`)

    (IN twRMTObjectIx_Root BIGINT, IN bType_Min TINYINT UNSIGNED, IN dLatitude DOUBLE, IN dLongitude DOUBLE,
     IN dRadius DOUBLE, OUT twRMTObjectIx_Parent BIGINT)

1. `dLat = RADIANS (dLatitude)`, `dLon = RADIANS (dLongitude)` (47-48); `dPoint_X = dRadius * COS (dLat) *
   COS (dLon)`, `dPoint_Y = dRadius * COS (dLat) * SIN (dLon)`, `dPoint_Z = dRadius * SIN (dLat)` (50-52).
2. `twRMTObjectIx_Parent = 0` (88). `Match` := { root, marked current } (90-94).
3. Repeat while the last step found children (96-143):
   1. `Child` := every RMTObject whose parent is `(72, a current Match member)` and whose `Type_bType < 11`,
      with half-extents `(Bound_dX / 2, Bound_dY / 2)` and height `Bound_dZ` (100-109);
   2. the eight corners `(±hx, ±hy, 0)` and `(±hx, ±hy, Bound_dZ)` of each child's local box (113-120), each
      transformed by the child's forward matrix: `x' = (m.d00 * x) + (m.d01 * y) + (m.d02 * z) + (m.d03 * 1)` and
      rows 1, 2 (122-126);
   3. every Match member becomes not current (128-129);
   4. a child joins Match as current when the point lies inside the axis-aligned box of its eight transformed
      corners: `dPoint_X BETWEEN min x' AND max x'`, and the same for Y and Z, bounds inclusive (131-142).
4. `bType_Max` = greatest `Type_bType` among Match members, root included (145-148); `bSubtype` = greatest
   `Type_bSubtype` among the members of that type (150-153).
5. If `bType_Max >= bType_Min` (155): the answer is the Match member of type `bType_Max` and subtype `bSubtype`
   whose forward-matrix translation `(d03, d13, d23)` is nearest the point, by
   `((dPoint_X - x) * (dPoint_X - x)) + ((dPoint_Y - y) * (dPoint_Y - y)) + ((dPoint_Z - z) * (dPoint_Z - z))`,
   first of `ORDER BY … LIMIT 1` (157-172). Otherwise the answer stays 0. Ties are not ordered.

### 13.4 set_RMTObject_Campus_Open (`T/set_RMTObject_Campus_Open_Earth.sql:25-365`)

    (IN sIPAddress VARCHAR (16), IN twRPersonaIx BIGINT, IN twRMTObjectIx_Root BIGINT, IN Name_wsRMTObjectId VARCHAR (48),
     IN Owner_twRPersonaIx BIGINT, IN Resource_qwResource BIGINT, IN Resource_sName VARCHAR (48), IN Resource_sReference VARCHAR (128),
     IN dLatitude_Min DOUBLE, IN dLatitude_Max DOUBLE, IN dLongitude_Min DOUBLE, IN dLongitude_Max DOUBLE, OUT nResult INT)

No `call_RMTObject_Validate`: no persona or rights check. In order:

1. `twRMTObjectIx_Root = 1` → `dRadius_Planet = 6371000.0`; otherwise 99, `twRMTObjectIx_Root is invalid`
   (101-106).
2. If no error: Name 6.1, Owner 6.3, Resource 6.4, Campus 6.11, accumulating (113-121).
3. If no error: if an RMTMatrix row `999999999` or an RMTSubsurface row `999999999` exists → −1,
   `RMTMatrix or RMTSubsurface scratch rows are not empty` (128-136).
4. If no error (139-195): `_Node` := the four corners `(LatMin, LonMin)`, `(LatMin, LonMax)`, `(LatMax, LonMin)`,
   `(LatMax, LonMax)`; `call_RMTObject_Compute (dRadius_Planet, 0.0, 0.0, …)` → `dLatitude, dLongitude, dRadius,
   Bound_*`; `call_RMTObject_Parent_Geo (1, 6, dLatitude, dLongitude, dRadius_Planet, twRMTParentIx)`.
5. If no error (208-222): `bSubtype` = 3 if `Bound_dX * Bound_dX < 250000`, 2 if `< 25000000`, 1 if
   `< 2500000000`, else 0; `dHeight` = 1000.0, 750.0, 500.0, 250.0 for 0, 1, 2, 3; `dDepth = dHeight`.
6. If no error (235-298): `call_RMTObject_Compute (dRadius_Planet, dHeight, dDepth, …)` again;
   `call_RMTObject_Event_RMTObject_Open (twRMTParentIx, Name, 10, 255, 0, Owner, 0, Resource_sName,
   Resource_sReference, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, Bound_dX, Bound_dY, Bound_dZ, 0, 0, 0, 0, new, bError)`;
   on success `call_RMTMatrix_Geo (new, dLatitude, dLongitude, dRadius, …)`,
   `call_RMTMatrix_Relative (72, twRMTParentIx, new)`, result set `(wClass = 72, twRMTObjectIx = new)`; on
   failure −1, `Failed to insert RMTObject`. A parent index of 0 (no containing object found) is not tested and
   ends in this −1.
7. If that succeeded, a second result set, one row, column `Response` (307-329):

       { "parent":{ "class":PC, "object":PI }, "object":{ "class":72, "object":NEW }, "campus":{ "bounds":{ "x":"BX", "y":"BY", "z":"BZ" }, "subtype":"S" }, "planet":{ "matrix":{ "d00":"…", "d01":"…", "d02":"…", "d03":"…", "d10":"…", "d11":"…", "d12":"…", "d13":"…", "d20":"…", "d21":"…", "d22":"…", "d23":"…", "d30":"…", "d31":"…", "d32":"…", "d33":"…" }, "radius":"R", "subsurface":{ "dA":A, "dB":B, "dC":C, "tnGeometry":3 }, "matrixInverse":{ "d00":"…", … , "d33":"…" } } }

   Every `…`, `BX`, `BY`, `BZ`, `R` is `Format_Double` text **inside quotes**; `A`, `B`, `C` are `Format_Double`
   text without quotes; `S` is the computed `bSubtype` (the stored subtype is 255); `R` and `C` are both the
   subsurface `dC`. `matrixInverse` has the same sixteen keys in the same order as `matrix`. The separators are
   exactly as shown: no space after `:`, `, ` between members, `{ ` and ` }` around objects.
8. Log row `(21, ip, persona, twRMTParentIx)`, push (336-348). `Resource_qwResource` is validated but 0 is
   stored.

### 13.5 set_RMTObject_Campus_Configure (`T/set_RMTObject_Campus_Configure.sql:25-170`)

`(sIPAddress, twRPersonaIx, IN twRMTObjectIx_Configure BIGINT, IN Name_wsRMTObjectId VARCHAR (48), IN Type_bType
TINYINT UNSIGNED, IN Owner_twRPersonaIx BIGINT, IN Resource_qwResource BIGINT, IN Resource_sName VARCHAR (48),
IN Resource_sReference VARCHAR (128), OUT nResult INT)`. No rights check. Reads the object's parent class, parent
index and subtype (82-86): none → 1, `Unknown Object`; else parent class <> 72 → 2, `Invalid Object`; else subtype
<> 255 → 3, `Invalid Object` (88-97). Then Name, Owner, Resource validators (103-106). Then, each only if the
previous succeeded (111-135): `Event_Name` (failure −1), `Event_Type (ix, Type_bType, 255, 0)` (−2),
`Event_Owner` (−3), `Event_Resource` (−4), all with the message `Failed to update RMTObject`. Log
`(23, ip, persona, ix)` (142). Three events (`NAME`, `TYPE`, `RESOURCE`), counter + 3. `Type_bType` is not
validated.

### 13.6 set_RMTObject_Campus_Close (`T/set_RMTObject_Campus_Close.sql:25-136`)

`(sIPAddress, twRPersonaIx, IN twRMTObjectIx_Close BIGINT, OUT nResult INT)`. The same read and errors 1 / 2 / 3
(74-89). `call_RMTObject_Event_RMTObject_Close (parent, twRMTObjectIx_Close, bError)` (95); failure −1,
`Failed to delete RMTObject`. Log `(22, ip, persona, parent)` (108). The subtree is deleted whatever it contains.

### 13.7 set_RMTObject_Fabric_Open, Earth variant (`T/set_RMTObject_Fabric_Open_Earth.sql:25-273`)

    (sIPAddress, twRPersonaIx, IN twRMTObjectIx_Root BIGINT, IN Name_wsRMTObjectId VARCHAR (48), IN Type_bType TINYINT UNSIGNED,
     IN Owner_twRPersonaIx BIGINT, IN Resource_qwResource BIGINT, IN Resource_sName VARCHAR (48), IN Resource_sReference VARCHAR (128),
     ten transform DOUBLEs, IN Bound_dX, Bound_dY, Bound_dZ DOUBLE, IN Transform_Rotate DOUBLE,
     IN bCoord TINYINT UNSIGNED, IN dA DOUBLE, IN dB DOUBLE, IN dC DOUBLE, OUT nResult INT)

No rights check. In order:

1. `Bound_dZ = (Bound_dX + Bound_dY) / 4.0` (125) — the argument is replaced.
2. Root = 1 → `dC = 6371000.0` (the argument is replaced); otherwise 99, `twRMTObjectIx_Root is invalid`
   (127-132).
3. If no error (136-158): terrestrial Name; physical Owner; physical Resource; the coordinate validator by
   `bCoord` or 99, `bCoord is invalid`.
4. If no error and `bCoord = 3` (161-173): count the RMTSubsurface rows `s` of objects `o` with
   `o.Type_bType = 11` for which

       2 * dC * ASIN (SQRT (POW (SIN ((RADIANS (s.dA) - RADIANS (dA)) / 2), 2)
                            + (COS (RADIANS (s.dA)) * COS (RADIANS (dA)) * POW (SIN ((RADIANS (s.dB) - RADIANS (dB)) / 2), 2))))
         < (SQRT (POW (o.Bound_dX, 2) + POW (o.Bound_dY, 2)) + SQRT (POW (Bound_dX, 2) + POW (Bound_dY, 2))) / 2

   more than 0 → 97, `Parcel overlaps with another parcel`.
5. If no error (176-197): `bCoord` 0, 1, 2 or anything else → 99, `bCoord is invalid`; `bCoord = 3` →
   `call_RMTObject_Parent_Geo (root, 6, dA, dB, dC, parent)`. Then `parent = 0` → 98,
   `Coordinate is not within a mapped land area` (so a bCoord of 0-2 yields 99 and 98).
6. If no error (200-238): `call_RMTObject_Event_RMTObject_Open (parent, Name, 11, 0, 0, 1, 0, '', '', 0, 0, 0,
   0, 0, 0, 1, 1, 1, 1, Bound_dX, Bound_dY, Bound_dZ, 0, 0, 0, 0, parcel, bError)` (failure −1,
   `Failed to insert RMTObject`); the matrix builder by `bCoord`; `call_RMTMatrix_Relative (72, parent, parcel)`;
   rotation `(0, 0, SIN (RADIANS (Transform_Rotate) * 0.5), COS (RADIANS (Transform_Rotate) * 0.5))`;
   `call_RMTObject_Event_RMPObject_Open (parcel, 'Attachment Point', Type_bType, 255, 0, 0, Owner,
   Resource_qwResource, Resource_sName, Resource_sReference, 0, 0, 0, <rotation>, 1, 1, 1, Bound_dX, Bound_dY,
   Bound_dZ, attachment, bError, 0)` (failure −2, `Failed to insert RMPObject`); result set
   `(wClass = 73, twRMPObjectIx = attachment)`.
7. Log `(18, ip, persona, parent)` (245), push. Two events: `RMTOBJECT_OPEN` on the parent and `RMPOBJECT_OPEN`
   on the parcel (its counter goes 0 → 1; the event carries 0).

### 13.8 set_RMTObject_Fabric_Open, Misc variant (`T/set_RMTObject_Fabric_Open_Misc.sql:25-301`)

Same parameters. Differences: steps 2-6 run inside `WHILE nTry > 0 AND nRetry > 0` with `nTry` from 10 (130);
each pass first draws `Transform_Rotate = RAND () * 360.0`, `dA = RAND () * 120.0 - 60.0`,
`dB = RAND () * 340.0 + 10.0`, and `dB = dB - 360.0` if `dB > 180.0` (135-141), replacing the arguments; the root
test is 5 → 99, `twRMTObjectIx_Root = 5 is not yet supported`; 6 → `dC = 6371000.0`; 7 → `dC = 3469400.0`;
otherwise 99, `twRMTObjectIx_Root is invalid` (143-154); the overlap test is `< 2500` instead of the bound
expression and sets `nRetry = 1` instead of an error (183-196); the parent search uses `bType_Min = 3` (211);
after the loop `nRetry = 1` → 97, `Parcel overlaps with another parcel` (264-267). `RAND ()` is not reproducible.

### 13.9 set_RMTObject_Fabric_Configure (`T/set_RMTObject_Fabric_Configure.sql:25-179`)

`(sIPAddress, twRPersonaIx, IN twRMPObjectIx_Configure BIGINT, IN Name_wsRMTObjectId VARCHAR (48), IN Type_bType
TINYINT UNSIGNED, IN Owner_twRPersonaIx BIGINT, IN Resource_qwResource BIGINT, IN Resource_sName VARCHAR (48),
IN Resource_sReference VARCHAR (128), OUT nResult INT)`. Reads the physical object (class 73), its terrestrial
parent `t` (the parcel) and `t`'s parent (89-95): nothing found → 1, `Unknown Object`; else grandparent class <>
72 or parent class <> 72 or parcel type <> 11 → 2, `Invalid Object`; else own subtype <> 255 → 3, `Invalid Object`
(97-106). Validators: terrestrial Name, physical Owner, physical Resource (112-115). Then nested (120-144):
`call_RMTObject_Event_Name (parcel, Name)` (failure −1, `Failed to update RMTObject`);
`call_RMPObject_Event_Type (self, Type_bType, 255, 0, 0)` (−2); `call_RMPObject_Event_Owner` (−3);
`call_RMPObject_Event_Resource` (−4), the last three with `Failed to update RMPObject`. Log
`(20, ip, persona, grandparent)` (151).

The physical event procedures (`P/call_RMPObject_Event.sql:25-44`, `…_Event_Type.sql:25-75`,
`…_Event_Owner.sql:26-38`, `…_Event_Resource.sql:25-76`) are the terrestrial ones of section 7 on RMPObject, with
Self class 73: `TYPE` text `{ "bType": T, "bSubtype": 255, "bFiction": 0, "bMovable": 0 }`; owner writes no
event; `RESOURCE` text `{ "sAttachment": "RR" }` here because the subtype is 255.

### 13.10 set_RMTObject_Fabric_Close (`T/set_RMTObject_Fabric_Close.sql:25-150`)

`(sIPAddress, twRPersonaIx, IN twRMPObjectIx_Close BIGINT, OUT nResult INT)`. The same read and errors 1 / 2 / 3
(80-97). `call_RMTObject_Event_RMPObject_Close (parcel, twRMPObjectIx_Close, bError, 0)` (failure −1,
`Failed to delete RMPObject`), then `call_RMTObject_Event_RMTObject_Close (grandparent, parcel, bError)`
(failure −1, `Failed to delete RMTObject`) (103-115). Log `(19, ip, persona, grandparent)` (122). Two events.

---------------------------------------------------------------------------------------------------------------

## 14. Plainly broken

Each item: what the MySQL text literally does, what was evidently intended, the evidence. Implement the intended
column. Matrix items are in `matrix.md` section 10.

### 1. `search_RMTObject`: `bError` has no default

* Literal: `DECLARE bError INT;` (`T/search_RMTObject.sql:38`) is NULL; `IF bError = 0` (76) is never true; every
  call returns the error row `(1, 'twRMTObjectIx is invalid')`.
* Intended: `bError` starts at 0, so the error fires only for an unknown object.
* Evidence: `SS/Procedures/RMTObject/search_RMTObject.sql:46` (`@bError INT = 0`); the sibling
  `T/get_RMTObject.sql:35` (`DECLARE bError INT DEFAULT 0`).

### 2. `search_RMTObject`: argument count

* Literal: seven IN parameters, no OUT (25-34). The service always appends `@result` (**adapter**): the
  Socket.IO call has eight arguments and fails; the REST call has seven and binds them one place off (12.3).
* Intended: a status like every other procedure, `nResult = bCommit - bError - 1` (0 found or empty text,
  −2 unknown object), and the five values in their own places.
* Evidence: `SS/…/search_RMTObject.sql:181` (`RETURN @bCommit - @bError - 1`); `T/get_RMTObject.sql:29, 105` has
  the OUT parameter with the same formula.
* Not determinable: which persona the REST route should pass (it has none; the SQL Server procedure also
  requires one). `Docs/RMTObject-Search.md:81` shows the MySQL call with seven arguments, so the database text
  and the service disagree and the sources do not say which is authoritative.

### 3. `search_RMTObject`: unsigned subtraction

* Literal: `POW (4.0, o.Type_bType - 7)` (96, 103) subtracts from a TINYINT UNSIGNED column; MySQL makes the
  result unsigned and raises "BIGINT UNSIGNED value is out of range" for types below 7 unless the SQL mode
  `NO_UNSIGNED_SUBTRACTION` is set (**inferred**).
* Intended: signed exponent: type 9 → 16, 8 → 4, 7 → 1, 6 → 0.25, 5 → 0.0625, …
* Evidence: `SS/…/search_RMTObject.sql:97` (`POWER (CAST (4.0 AS FLOAT (53)), o.Type_bType - 7)`, signed in
  T-SQL); types 2-6 pass the filter two lines later, so they were meant to have a factor.

### 4. `search_RMTObject`: scope, type filter, distance

* Literal (once 1-3 are repaired): any RMTObject in the table whose name matches and whose type is between
  `bType + 1` and 9; `dDistance` = the constant 6371000 whenever a non-zero position is given, the arc length
  only for the zero position; ordering by `factor * arc length`; `nOrder` from 1.
* SQL Server (`SS/…/search_RMTObject.sql:95-105`) and `Docs/RMTObject-Search.md:88-95`: only descendants of
  `twRMTObjectIx` (`Descendant_T (72, twRMTObjectIx, o.class, o.index) = 1`); types `bType + 1 … 9`, **or** 10
  when the name is not like `Sector (%`, **or** 11; ordering by `dFactor * dDistance` with the same
  `IIF (@dHeight > 0, @dRadius, ArcLength)`; `nOrder` from 0 (`IDENTITY (0, 1)`, line 79).
* Intended: the descendant restriction and the Sector / Parcel clauses are documented behaviour ("Searches
  descendants of the specified object", "plus Parcels (type 11)") that the MySQL text lacks; implement them.
* `dDistance`: settled by the documentation. `Docs/RMTObject-Search.md:41` defines the column as "Arc distance
  from search origin" and lines 92-95 rank by "Type factor", then "Arc distance from search origin", then
  "Alphabetical name". So for a non-zero position `dDistance = ArcLength (dRadius, dX, dY, dZ, m.d03, m.d13,
  m.d23)` and the order is `dFactor * dDistance`, then name; the code's `IF (dHeight > 0, dRadius, ArcLength (…))`
  has its branches exchanged (in both dialects). For the zero position the documentation is silent; use `dRadius`.
* Still not determinable: whether Sectors (type 10) are searched (SQL Server yes, the documentation's line 90 no)
  and whether `nOrder` starts at 0 or 1. See section D.1.

### 5. `call_Event_Push` fails on an empty list; `set_RMTObject_Owner` therefore always fails

* Literal: `bError = IF (ROW_COUNT () > 0, 0, 1)` (`ETL/call_Event_Push.sql:40`). `call_RMTObject_Event_Owner`
  queues nothing, so `RMTObject:owner` ends with `(-9, 'Failed to push events')`, `nResult = -2`, rollback.
* Intended: an empty list is not an error; the owner is updated, the log row `(3, …)` is written, no event, the
  counter is unchanged, `nResult = 0`.
* Evidence: `SS/Procedures/ETL/call_Event_Push.sql` (`SET @bError = IIF (@@ERROR = 0, 0, 1)`);
  `T/call_RMTObject_Event_Owner.sql:25` ("a change of owner queues no event"); `Docs/RMTObject-Set.md:83`
  ("The owner is not sent to clients, so no event is recorded") with steps "Updates the owner", "Logs the
  operation" (119-120); `Docs/RMTObject-Call.md:87` ("no event is recorded and `ObjectHead_twEventIz` does not
  advance"); `Docs/Event-System.md:97`.
* The same repair lets `set_RMTObject_Campus_Configure` / `Fabric_Configure` behave as now (they always have
  other events).

### 6. `set_RMTObject_RMPObject_Close` counts children in the wrong table

* Literal: `nCount` counts **RMTObject** rows whose parent is `(73, twRMPObjectIx_Close)`
  (`T/set_RMTObject_RMPObject_Close.sql:81-84`); no terrestrial object has a physical parent, so `nCount = 0`,
  error 6 never fires, `bDeleteAll` is ignored and a physical object is always deleted with all its descendants.
* Intended: count **RMPObject** rows with parent `(73, twRMPObjectIx_Close)`; with `bDeleteAll = 0` and any such
  child → 6, `twRMPObjectIx_Close is not empty`.
* Evidence: `SS/Procedures/RMTObject/set_RMTObject_RMPObject_Close.sql` (`FROM dbo.RMPObject AS o WHERE
  o.ObjectHead_Parent_wClass = @SBO_CLASS_RMPOBJECT …`); `Docs/RMTObject-Set.md:579-580`; the terrestrial sibling
  counts the right tables (`T/set_RMTObject_RMTObject_Close.sql:81-91`).

### 7. `ROW_COUNT () = 1` after UPDATE

* Literal: with a connection that reports changed rows, setting a field to the value it already has gives
  `ROW_COUNT () = 0` → −1 `Failed to update RMTObject` (and for owner, with item 5 repaired, the same). With a
  connection that reports matched rows it succeeds. The stock service's driver sets the matched-rows flag by
  default (**inferred**: mysql2's default `FOUND_ROWS` flag; not in the sources).
* Intended: matched rows — an update of an existing row succeeds whether or not the value changed, and still
  bumps the counter and queues the event.
* Evidence: every SQL Server counterpart tests `@@ROWCOUNT = 1`, which counts matched rows (e.g.
  `SS/Procedures/RMTObject/call_RMTObject_Event_Owner.sql`: `IIF (@@ROWCOUNT = 1, @@ERROR, 1)`). The vendor's
  documentation does not address this point (section D.1).

### 8. `call_RMTMatrix_Relative` exchanges two cells — `matrix.md` section 10 item 1

Reached by `RMTObject:transform` on an object whose parent is not terrestrial.

### 9. The log write rejects addresses that are not dotted IPv4

* Literal: `IPstob` returns NULL for text `INET_ATON` cannot parse (for instance the IPv4-mapped IPv6 form a
  dual-stack socket reports); the NOT NULL `dwIPAddress` then makes the insert fail with an SQL error, so the
  whole `set_*` call aborts with no error row. An address longer than 16 characters fails earlier, at the call.
  A first octet of 0 is stored shifted (2.10).
* Intended: a 4-byte address in the log; the action is not meant to depend on it. The log is never read, so a
  port may store what it likes; the observable requirement is only that the action does not fail.
* Evidence: the log columns have no reader in either repository; `call_RMTObject_Log` reports failure through
  `bError`, not through an exception. What should be stored for a non-IPv4 address is not determinable.

### 10. `set_RMTObject_RMPObject_Close`: the failure message

* Literal: when the delete fails the error row is `(-1, 'Failed to update RMTObject')`
  (`T/set_RMTObject_RMPObject_Close.sql:102`).
* Intended: `(-1, 'Failed to delete RMPObject')`.
* Evidence: `SS/Procedures/RMTObject/set_RMTObject_RMPObject_Close.sql:82`; the same failure in
  `T/set_RMTObject_Fabric_Close.sql:114` says `Failed to delete RMPObject`; the terrestrial sibling says
  `Failed to delete RMTObject`. I compared every `call_Error` code and message of the 52 files and of the physical
  validators with their SQL Server counterparts mechanically: this is the only one that differs.

### Not broken, but easy to get wrong (reproduce as written)

The SQL Server text agrees on items 1, 3, 4, 6 and 7; I did not compare the others.


1. The `TRANSFORM` and `RMTOBJECT_OPEN` events carry the as-sent transform; the row holds the recomputed one
   (7.8, 7.9).
2. The ten transform fields are unvalidated for bCoord 1-3 but must be numbers (10.6, 10.7). The documentation
   confirms that only the kind's own coordinates are validated and always passes a numeric transform in its
   examples; whether NULL is meant to be allowed stays open (D.2).
3. Latitude and `dTheta` are accepted in ±180 (6.9, 6.10).
4. Close actions check neither existence nor parentage of the object to close; closing an object under another
   parent's name, or closing `twRMTObjectIx` itself, succeeds (10.8, 10.10).
5. A terrestrial close deletes all physical objects under the subtree with no event of their own (7.10).
6. The third type message names `Type_bType` where it means the subtype (6.2).
7. `get_RMTObject_Update` accepts persona 0 and needs no rights; every `set_*` needs an Admin persona > 0.
8. The log operation codes differ from the table comment (0.1).
9. Descendants are not repositioned when an ancestor is transformed.
10. `nChildren` counts terrestrial and physical children; only one kind is listed (10.2).

---------------------------------------------------------------------------------------------------------------

## 15. Mathematical primitives the implementation needs

| primitive | used in | note |
|---|---|---|
| binary64 `+ − × ÷`, unary minus, comparisons | everywhere | one rounding per operation, no FMA (`matrix.md` 2.4) |
| `SQRT` | Relative, ArcLength 45 / 55, search 47, Compute 201 / 230, Fabric overlap | correctly rounded |
| `SIN`, `COS` | Cyl, Geo, Compute 102-104, Parent_Geo 50-52, Fabric 223-224 and overlap | radians |
| `RADIANS (x)` | Cyl, Geo, Compute, Parent_Geo, Fabric | `x * 0.017453292519943295` (**inferred**) |
| `DEGREES (x)` | Compute 207-208 | `x * 57.29577951308232` (**inferred**) |
| `ASIN (x)` | ArcLength 55, Compute 207, Fabric overlap | NULL outside [−1, 1] |
| `ATAN2 (y, x)` | Compute 208 only, as `ATAN2 (dY, dX)` | y first |
| `POW (x, y)` | search 96 / 103 (`POW (4.0, type − 7)`), Fabric overlap (`POW (…, 2)`) | `POW (4.0, n)` is exact for the integer n in play |
| `ABS` | Compute 181; Format_Digits 36 | |
| `MIN`, `MAX` over a set | Compute 109-167, Parent_Geo 136, 145-150 | |
| `RAND ()` | Fabric_Open_Misc 135-137 | uniform in [0, 1); not reproducible |
| shortest round-trip double → decimal digits | `Format_Double` (2.2) | the core of every number in the output |
| decimal → double, correctly rounded | request numbers; the round-trip test in 2.2 | |
| decimal rounding half away from zero at n digits | `Format_Digits` (2.1), only if implemented literally | |
| binary32 rounding (`FLOAT`) | `Format_Float` (2.3) | not needed for RMTObject |
| IPv4 text → 4 bytes | `IPstob` (2.10) | log only |

**Not used anywhere in scope**: `FLOOR`, `CEILING`, `ROUND` on doubles, `TAN`, `ACOS`, one-argument `ATAN`,
`EXP`, `LOG`, `PI ()`, `SIGN`, `MOD`. (The old `Format_Double` used `FLOOR`, `CEILING` and `FORMAT`; the new one
does not.)

Reachable from the 14 + 2 handler actions as intended: the four arithmetic operations, `SQRT`, `SIN`, `COS`,
`RADIANS`, the number formatting, and — once search is repaired — `ASIN` and `POW`. `ATAN2`, `DEGREES`, `ABS`,
`MIN` / `MAX` and `RAND` occur only in the Campus / Fabric / Compute procedures of section 13.

---------------------------------------------------------------------------------------------------------------

## 16. Changed since main (against the old `spec/terrestrial.md`)

| topic | old spec (main) | version-003 |
|---|---|---|
| Object text | `{ "pObjectHead": {flat head}, "twRMTObjectIx": …, "pName": {…}, "pType": {…}, "pOwner": {…}, "pResource": {…}, "pTransform": {…}, "pBound": {…}, "pProperties": {…}, "nChildren":  N }` built inline in `call_RMTObject_Select` | flat members after a nested `"ObjectHead"` (2.7), built by the new functions `Json_RMTObject` / `Format_RMTObject`; no `twRMTObjectIx` member, **no owner**, `"nChildren": N` with one space |
| Object head | `{ "wClass_Parent", "twParentIx", "wClass_Object", "twObjectIx", "wFlags", "twEventIz" }` | `"ObjectHead": { "Parent": { "wClass", "twObjectIx" }, "Self": { "wClass", "twObjectIx" }, "twEventIz", "wFlags" }` |
| Member names | `wsRMTObjectId` / `wsRMPObjectId`; `Position`, `Rotation`, `Scale`; `Max` | `wsName`; `dp3Position`, `dq4Rotation`, `dd3Scale`; `dd3Bound` |
| Format functions | `Format_Name_T/_P`, `Format_Owner`, `Format_Transform`, each returning a `{ … }` object | `Format_Name`, `Format_Position`, `Format_Rotation`, `Format_Scale`; every fragment starts with `, `; `Format_Change` turns a fragment into an object; `Format_Owner` is gone |
| Numbers | scaling loops with `POW`, then `FORMAT (x, 16)`: `1.5000000000000000`, `6.3710000000000000e+6` | shortest round-trip digits through `Format_Digits`: `1.5`, `6.371e+6`; new `Format_Float` |
| Strings | concatenated unescaped | `JSON_QUOTE` through `Format_Json_String` |
| Resource | `Format_Resource (qw, name, ref)` | takes the subtype; subtype 255 writes `"sAttachment": "ref"` instead of `"Resource": { … }` |
| Event texts | `sJSON_Object` = `{ "pName": { … } }` style wrappers; open events listed the as-sent fields under `pName`, `pType`, `pOwner`, … | `sJSON_Object` = `Format_Change` of the fragment (`{ "wsName": … }`); open events put `Format_Change (Format_RMTObject (new))` / `Format_RMPObject` in `sJSON_Child` |
| Owner change | queued an `OWNER` event with `pOwner` | queues no event, does not bump the counter; with the unchanged `call_Event_Push` the action now always fails (14 item 5) |
| `bCoord` codes | reversed literals: 3 Nul, 2 Car, 1 Cyl, 0 Geo | 0 Nul, 1 Car, 2 Cyl, 3 Geo through the constants |
| Axes | Y up | Z up (`matrix.md` 11); existing rows converted by `Version/003-Convert_to_Z_up.sql` |
| `MVO_RMCOBJECT_TYPE_SURFACE` | 17 | 20 (celestial types renumbered) |
| Type validation | NULL / fiction / parent rules | plus `Type_bSubtype can't change to or from 255` |
| RMTType 1 | `Root` | `Mantle` |
| `call_RMTObject_Event_RMPObject_Open` / `_Close` | no reparent argument | trailing `IN bReparent` (0 from terrestrial callers) |
| Files in `Procedures/RMTObject` | 41 | 52: new `get_RMTObject`, `call_RMTObject_Compute`, `call_RMTObject_Parent_Geo`, `call_RMTObject_Validate_Campus`, `set_RMTObject_Campus_Close / _Configure / _Open_Earth`, `set_RMTObject_Fabric_Close / _Configure / _Open_Earth / _Open_Misc` |
| REST `update` | (not in the old terrestrial spec) | `get_RMTObject`, no persona, status 0 / −2 |
| `search_RMTObject` | always fails (`bError`), unsigned subtraction, no descendant filter | unchanged in all three respects |
| `set_RMTObject_RMPObject_Close` | wrong table counted | unchanged |
| `get_RMTObject_Compute` | read an undefined `_Node`; `ATAN2 (dX, dZ)` (Y up) | `_Node` is created by `set_RMTObject_Campus_Open`; `ATAN2 (dY, dX)` (Z up); the computation also exists as `call_RMTObject_Compute` with OUT parameters |

---------------------------------------------------------------------------------------------------------------

## 17. Not determinable from the sources

1. The last bit of `SIN`, `COS`, `ASIN`, `ATAN2`, `POW`: they are the database host's C library (`matrix.md` 12).
2. `RADIANS` / `DEGREES` as single multiplications, MySQL's shortest-text conversion of a DOUBLE, the absence of
   FMA, the `ROW_COUNT` rules of 0.6, `JSON_QUOTE`'s exact escapes (in particular the letter case of the hex
   digits of `\u00XX`): all are MySQL server behaviour, marked inferred. One run against a server would settle
   each.
3. Whether the connection reports changed or matched rows (14 item 7) and which SQL mode is in force (strict or
   not, `NO_UNSIGNED_SUBTRACTION`): deployment settings.
4. The order of rows where the text has no ORDER BY: the error rows, the children in REST `update` (10.1), the
   rows of `call_RMTObject_Select`, ties in `Parent_Geo` and in the search ordering.
5. The search questions that the documentation leaves open (D.1): whether the MySQL procedure should return a
   status, the REST persona, Sector inclusion, the `nOrder` base. (Scope, Parcel inclusion, `dDistance` and the
   ranking are settled by `Docs/RMTObject-Search.md`.)
6. What the log should hold for a non-IPv4 address (14 item 9).
7. Whether transform fields are meant to be optional for bCoord 1-3 (14, second list, item 2).
8. The adapter facts of section 4 (argument order, value rules, double escaping of strings, response shape) come
   from a package version I could not tie to this service commit.
9. Which `Fabric_Open` / `Campus_Open` variant a deployment adds by hand; by default none is installed
   (`Docs/RMTObject-Set.md:592`).

---------------------------------------------------------------------------------------------------------------

## D. Against the vendor's documentation

Read for this section: `MSF_Map_Db/Docs` at the same commit — `RMTObject.md`, `RMTObject-Get.md`,
`RMTObject-Set.md`, `RMTObject-Call.md`, `RMTObject-Search.md`, `Core-Concepts.md`, `Event-System.md`,
`Database-Schema.md`, `Glossary.md`. Short names below: `Obj`, `Get`, `Set`, `Call`, `Search`, `Core`, `Event`,
`Schema`, `Gloss`, each followed by the line number. The Docs describe version-003 (Z up, `Format_Change`-style
event texts, surface type 20, `get_RMTObject`). They are the vendor's statement of intent; quotations are verbatim.
The matrix side is in `matrix.md` section D.

### D.1 The "Plainly broken" items of section 14, one by one

| item | what the Docs say | effect |
|---|---|---|
| 1. search: `bError` without default | Search:23 "Two result sets (or an error result set if validation fails)"; Search:109 the only error is "1 \| twRMTObjectIx is invalid" | **Settled**: a known object is searched; the error is for an unknown object only |
| 2. search: no status / argument count | Core:198, 204 "Every procedure follows the same pattern … Return 0 on success, negative otherwise (SQL Server's return value; MySQL's `nResult` output)"; but Search:81 shows the MySQL call with seven arguments, `CALL search_RMTObject('127.0.0.1', 1, 100, 1334500, 4653200, 4138400, 'Man');` | The Docs contradict themselves. The general rule (Core:204) plus the SQL Server `RETURN` say a status is intended; the documented MySQL signature has none. **Still open** which the service should call. Search:14 lists `@twRPersonaIx` "Session persona index" as a parameter, so the REST route (which sends none) is wrong against the Docs as well; what persona it should send stays open |
| 3. search: unsigned `Type_bType - 7` | Search:40 "`dFactor` \| FLOAT(53) \| Type-based ranking factor"; Search:92-93 "ranked by: Type factor (closer types ranked higher)"; Search:90 "type greater than the root up to Community (type 9)" | **Settled in substance**: every type in range has a factor, so the subtraction must be signed. The Docs give no formula; `4^(type − 7)` is the code's |
| 4a. search: scope | Search:7 "within a subtree"; Search:15 "`@twRMTObjectIx` … Root object to search from"; Search:88 "Searches descendants of the specified object (not ancestors or siblings)" | **Settled**: restrict to descendants (the MySQL text does not) |
| 4b. search: Parcel | Search:90 "Only searches objects of type greater than the root up to Community (type 9), plus Parcels (type 11)" | **Settled**: type 11 is included (the MySQL text excludes it) |
| 4c. search: Sector | Search:90 does not mention type 10 | **Open**: SQL Server includes Sectors whose name is not like `Sector (%`; the Docs include none. Docs and SQL Server disagree |
| 4d. search: `dDistance` | Search:41 "`dDistance` \| FLOAT(53) \| Arc distance from search origin"; Search:91 "Normalizes search position to surface radius for distance calculations"; Core:117 "Searches use the matrices to measure distances" | **Settled** for a non-zero position: `dDistance` is the arc length, `ArcLength (dRadius, dX, dY, dZ, m.d03, m.d13, m.d23)` of 2.9 — the code's `IF (dHeight > 0, dRadius, ArcLength (…))` has its branches the wrong way round. For the zero position the Docs say nothing; the constant `dRadius` is the only other value the code offers |
| 4e. search: ranking | Search:25 "Up to 10 matching objects, ranked by proximity and type"; Search:92-95 "Returns up to 10 results ranked by: - Type factor (closer types ranked higher) - Arc distance from search origin - Alphabetical name" | **Settled**: order by `dFactor * arc distance`, then name, first 10 — which is what the MySQL ORDER BY (line 103) already does |
| 4f. search: `nOrder` base | Search:39 "`nOrder` \| INT \| Result ordering index" | **Open** (0 in SQL Server, 1 in MySQL) |
| 5. owner / empty event list | Set:83 "The owner is not sent to clients, so no event is recorded."; Set:117-120 "3. Updates the owner 4. Logs the operation with operation code `RMTOBJECT_OP_OWNER` (3)" — with no "Pushes events" step, unlike Set:231 and Set:279; Call:87 "no event is recorded and `ObjectHead_twEventIz` does not advance"; Event:97 the same; Core:183 "(`_Owner` records no event)" | **Settled**: `RMTObject:owner` succeeds; owner column written, log row with code 3, no event, counter unchanged |
| 6. physical close counts the wrong table | Set:553 "`@bDeleteAll` \| TINYINT \| 1 = delete all descendants, 0 = fail if has children"; Set:579-580 "If `@bDeleteAll = 1`, recursively deletes all physical descendants - If `@bDeleteAll = 0`, fails if the object has children"; Core:74 "RMPObject \| RMPObject" (a physical object's children are physical) | **Settled**: count RMPObject children of the physical object; error 6 when there are any and `bDeleteAll = 0` |
| 7. matched versus changed rows | Nothing. Event:39-41 only "advances the object's `ObjectHead_twEventIz` … Updates (or inserts, or deletes) the rows … Adds one row describing the change" — no condition that a value must differ | **Not addressed by the Docs.** The intent (matched rows) rests on the SQL Server text alone, as in section 14 item 7 |
| 8. `Relative` exchanges d22 / d23 | `matrix.md` D.1 | **Settled** |
| 9. log and non-IPv4 addresses | Schema:219 "`dwIPAddress` \| BINARY(4) \| Client IP address"; Call:1688 "Logs an operation on the terrestrial object for auditing purposes" | **Open**: four bytes are intended; nothing on other address forms |
| 10. failure message of `rmpobject_close` | Nothing: no Docs page lists the `-1` messages | **Not addressed**; stays on the SQL Server evidence |

### D.2 The other open points of sections 14 and 17

| point | what the Docs say | effect |
|---|---|---|
| `bCoord` numbering | Obj:45-52 table "Null \| 0", "Cartesian \| 1", "Cylindrical \| 2", "Geographic \| 3" and "The open procedures and `set_RMTObject_Transform` take the system as `@bCoord`, using the same IDs."; Set:138, Set:349 "Coordinate system (0=Nul, 1=Car, 2=Cyl, 3=Geo)"; Schema:156 | **Settled**, and equal to the code |
| which fields each kind needs | Obj:47-50: Null "Position, rotation, scale"; Cartesian "X, Y, Z"; Cylindrical "Angle, Height, Radius"; Geographic "Latitude, Longitude, Radius". Set:139-141 "`@dA` First coordinate (x, angle, or latitude)", "`@dB` … (y, height, or longitude)", "`@dC` … (z, radius, or radius)". Validation: Call:1127 (Nul) "All position, rotation, and scale values must not be NULL or NaN"; Call:1077-1078 (Car) "X, Y, Z can be any finite values - Values must not be NULL or NaN"; Call:1026-1028 (Cyl); Call:975-977 (Geo) | **Settled** as to what is *checked*: Nul needs the ten transform fields; Car, Cyl, Geo need `dA, dB, dC` only. **Still open** whether the transform may be NULL for kinds 1-3: every documented call for those kinds passes a full numeric transform (Obj:129-138 with `@bCoord = 3`; Set:148-167), and no text says it may be omitted |
| latitude and longitude ranges | Concept: Core:93-94 "**Latitude**: -90 to +90 degrees", "**Longitude**: -180 to +180 degrees, east positive". Validator: Call:975-976 "Latitude must be -180 to +180", "Longitude must be -180 to +180" | **Settled** that the validator accepts ±180 for both (documented as such, and coded so). The Docs' own concept page gives ±90 for latitude; the two pages disagree and the code follows the validator page. Implement ±180 |
| cylinder angle | Call:1019 "Angle in degrees (-180 to +180)"; Call:1026-1028 "Theta must be -180 to +180 - Height can be any value - Radius must not be 0"; Call:1021 "Distance from the axis; negative faces the axis" | **Settled**, equal to the code |
| persona 0 on `update` | Get:43-45 "`@twRPersonaIx` must be >= 0 - `@twRMTObjectIx` must be > 0 - The object must exist"; Get:49-53 codes 1, 2, 3 with the code's messages; Get:57 `get_RMTObject` "The same read without a session" | **Settled**, equal to the code |
| rights for `set_*` | Call:554-557 "`@twRPersonaIx` must be > 0 - `@twRMTObjectIx` must be > 0 - Object must exist in database - Persona must have admin rights"; Schema:185 "Personas listed here are administrators." | **Settled**, equal to the code |
| which children are listed | Get:20 "its children (`ObjectHead.wFlags` = `0x10`): physical objects if it is a parcel (type 11), terrestrial objects otherwise" | **Settled**, equal to the code |
| event carries the as-sent transform | Call:118 "Updates the database and inserts an event record"; Set:126 "Updates position, rotation, and scale. This also updates the transformation matrices."; Event:71 "`sJSON_Object` holds only the fields that changed, written exactly as they appear in the object JSON" | **Open, leaning against the code**: Event:71 says the event shows the fields as the object JSON shows them, and the object JSON shows the recomputed transform. The Docs never mention that the two can differ. Not strong enough to call the code broken |
| one close event or many | Event:124 "A close also deletes all of the child's descendants, without events of their own."; but Set:536 and Set:581 "Generates close events for all deleted objects" | The Docs contradict themselves; the code matches Event:124 (one event). Keep one event |
| existence / parentage on close | Set:498 "Deletes a terrestrial child object"; Set:507 "`@twRMTObjectIx_Close` … Child object to delete"; Set:533 "Validates the parent object and access permissions" | The Docs call it a child but document no check that it is one. **Open** |
| order of children without ORDER BY; `JSON_QUOTE` details; `RADIANS`; libm | Nothing | **Open**, as in section 17 |
| which Fabric / Campus variant is installed | Set:592 "Two source files define a procedure of this name: `set_RMTObject_Fabric_Open_Earth.sql` for Earth, and `set_RMTObject_Fabric_Open_Misc.sql` for the fictional worlds Karona and Simetra. Each file drops the procedure again at its end, so an installed database does not contain it; to use one, run that file's `CREATE PROCEDURE` on its own." | **Settled**: not installed by default; installing one is a manual step. (Nothing equivalent is written for `set_RMTObject_Campus_Open`, whose file does the same) |
| value conversion, response shape, connection flags | Nothing (these are the service's) | **Open** |

### D.3 Where the Docs and the version-003 code disagree

| # | Docs | code |
|---|---|---|
| 1 | Search:88 descendants only; Search:90 "plus Parcels (type 11)" | `T/search_RMTObject.sql:101-102`: whole table, types `bType + 1 … 9` only |
| 2 | Search:41 `dDistance` = "Arc distance from search origin" | `T/search_RMTObject.sql:97`: the constant `dRadius` whenever a position is given |
| 3 | Search:23 two result sets for a valid object | `T/search_RMTObject.sql:38, 76`: always the error set |
| 4 | Core:204 MySQL returns through `nResult`; Search:81 seven-argument call | `T/search_RMTObject.sql:25-34` has no `nResult`; the service sends eight (Socket.IO) or seven shifted (REST) |
| 5 | Set:83, 117-120 owner change succeeds and is logged | `ETL/call_Event_Push.sql:40` makes it fail with −9 |
| 6 | Set:579-580 physical close fails on children unless `bDeleteAll = 1` | `T/set_RMTObject_RMPObject_Close.sql:81-84` counts RMTObject rows: never fails |
| 7 | Core:93 latitude −90 to +90 | `T/call_RMTObject_Validate_Coord_Geo.sql:39` ±180 (which Call:975 also documents) |
| 8 | Obj:48 Cartesian "In the parent's frame"; Obj:49 and Gloss:31 cylindrical "Around the parent's +Z axis" | Car and Cyl matrices are in the root frame (`matrix.md` 4.2, 4.3), which is what Core:106 says for Car ("in the frame of the terrestrial tree's root"). See `matrix.md` D.3 |
| 9 | Set:536, 581 "Generates close events for all deleted objects" | one event per close (`T/call_RMTObject_Event_RMTObject_Close.sql:65-80`); Event:124 agrees with the code |
| 10 | Core:73 "a parcel (type 11) holds RMPObjects instead"; Obj:72 "Physical objects, in a parcel (type 11) only" | physical children are restricted to parcels (`P/call_RMPObject_Validate_Type.sql:102-104`), but nothing stops a terrestrial child being opened under a parcel (type 11 with a greater subtype passes 6.2) |
| 11 | Core:76 "An object with subtype 255 is an attachment point … and has no children of its own" | not enforced; only a comment, `T/call_RMTObject_Validate_Type.sql:69` "attachment points can't have cildren" |
| 12 | Call:654 "`@Type_bType` … Terrestrial type (0-11)"; Obj:29 the same | no upper bound is tested (6.2) |
| 13 | Call:1077 "X, Y, Z can be any finite values" | no finiteness test beyond NULL / NaN (6.8) |
| 14 | Gloss:245-258 error codes: 1 "Session is invalid", 2 "Object is invalid", 3 "Object does not exist", 4 "Parent does not exist", 5 "Permission denied", 10 "Name is invalid", 11 "Type is invalid", 12 "Owner is invalid", 20-23, 30, 40 | the `set_*` codes are 1 `twRPersonaIx is invalid`, 2 `twRMTObjectIx is invalid`, 3 `twRMTObjectIx is unknown`, 4 `Invalid rights`, 5, 6, 21 for every field, 99, −1, −8, −9 (sections 5, 6, 9). Only code 21 "Transform value is NULL or NaN" and the `get` codes 1-3 resemble the glossary. The code's numbers and texts are what a caller sees |
| 15 | Gloss:223-228 event types `RMTOBJECT_NAME`, `RMTOBJECT_TYPE`, `RMTOBJECT_TRANSFORM`, `RMTOBJECT_BOUND`, `RMTOBJECT_RESOURCE`, `RMTOBJECT_PROPERTIES` | `sType` is `NAME`, `TYPE`, `TRANSFORM`, `BOUND`, `RESOURCE`, `PROPERTIES` (section 7), as Event:83-93 says. Only `RMTOBJECT_OPEN` / `_CLOSE` match the glossary |
| 16 | JSON examples write numbers plainly and put a space after each comma: Call:164 `{ "dp3Position": [1000, -500, 0], "dq4Rotation": [0, 0, 0, 1], "dd3Scale": [1, 1, 1] }`; Call:205 `[50000, 50000, 1000]`; Core:156 `"dA": 149598023000` | `Format_Double3/4` write no space and `Format_Double` writes `[1e+3,-5e+2,0]`, `[5e+4,5e+4,1e+3]`, `1.49598023e+11` (section 2.2; the function's own comment gives the last one). The examples are illustrations; the functions decide the bytes |
| 17 | Get:95-98 `get_RMTObject_Compute` needs a temporary `#Node` table | the MySQL text reads `_Node` (`T/get_RMTObject_Compute.sql:99`) and creates its own `Node` |
| 18 | MySQL examples of internal calls omit OUT parameters: `call_RMTObject_Event(100, @twEventIz)` (Call:1651), `call_RMTObject_Log(1, '127.0.0.1', 1, 100)` (Call:1714), `call_RMTObject_Delete_Descendants(100)` (Call:1743), `call_RMTObject_Event_Name(100, 'New York City')` (Call:31) | each has a trailing `OUT bError` (sections 5.2, 5.3, 8.1, 7) |
| 19 | Call:1705 `@bOp = 1, -- Read operation` | 1 is `RMTOBJECT_OP_NAME` (0.1); reads are not logged |
| 20 | Event:39 "`call_<Class>_Event`, which advances the object's `ObjectHead_twEventIz` and returns it"; Call:1627 "Gets the next event sequence number" | returns the value **before** the increment (5.2). The Docs' wording allows either; the code decides |
| 21 | Schema:141-143 `sJSON_*` NVARCHAR(4000) | `TEXT` in MySQL (`MySQL/Tables/RMEvent.sql:34-36`) |

### D.4 Specified by the Docs but not implemented; done by the code but not documented

Specified, not implemented:

* Bound containment: Call:818-819 "Bound must fit inside parent's bound (planned) - Bound must contain all children's bounds (planned)" — marked planned; the code has only the comments (`T/call_RMTObject_Validate_Bound.sql:62-63`).
* The rules of D.3 items 10-13 (parcel holds only physical objects, attachment points have no children, type range 0-11, finite coordinates).
* The search behaviour of D.3 items 1-4.

Done by the code, never mentioned:

* `call_RMTObject_Compute`, `call_RMTObject_Validate_Campus`, `set_RMTObject_Campus_Open`, `_Campus_Configure`, `_Campus_Close`: no page documents them. The only mention is Core:187 "`set_RMTObject_Fabric_*` and `set_RMTObject_Campus_*` - place parcels and campuses by latitude and longitude", under "set_* Procedures … Change the map, recording events". Obj:99 lists only "set_RMTObject_Fabric_*".
* Who calls them: **the Docs do not say.** The Fabric procedures are documented as client-facing `set_*` procedures (Set:586-739, with `@sIPAddress` and `@twRPersonaIx` "Session persona index" parameters); `get_RMTObject_Compute` is documented as a `get_*` procedure (Get:88-155, Core:175); `call_RMTObject_Parent_Geo` is "Used when placing objects on a surface" (Call:1177). No Docs page names a service action, REST route or tool that invokes any of them, and the version-003 handler exposes none (section 4.1). Core:190 says the `call_*` procedures are "Internal procedures, not called by clients".
* Fabric and Campus procedures skip `call_RMTObject_Validate` (no rights check) although Set:599 calls the parameter a session persona.
* Negative radius for Geo ("inside" placement) — documented for Cyl only (Call:1021, 1275).
* The `~prefix:digits` rewrite is documented (Core:146); the byte-length condition of 2.6 is not.
* The result set carrying the new index before logging (10.7 point 6), the scratch index 999999999 outside `get_RMTObject_Compute` (Get:94 documents it there), `RAND ()` placement in the Misc variant, the Campus `Response` text (13.4).
* String handling of names by the service (double escaping), row-count semantics, IP address forms.

### D.5 What remains open after the Docs

1. Whether `search_RMTObject` in MySQL should have an `nResult` (D.1 item 2), the REST persona, Sector inclusion, `nOrder` base, `dDistance` for the zero position.
2. Matched versus changed rows and the `rmpobject_close` message: the Docs are silent; SQL Server is the only evidence.
3. Whether the transform may be NULL for coordinate kinds 1-3.
4. Whether the `TRANSFORM` / open events should carry the recomputed transform (D.2).
5. Everything marked inferred about MySQL itself, and the service's value conversion.

---------------------------------------------------------------------------------------------------------------

## 18. File checklist

### `MySQL/Procedures/RMTObject` (52 of 52)

| # | file | section | |
|---|---|---|---|
| 1 | `call_RMTObject_Compute.sql` | 13.1 | covered |
| 2 | `call_RMTObject_Delete_Descendants.sql` | 8.1 | covered |
| 3 | `call_RMTObject_Event.sql` | 5.2 | covered |
| 4 | `call_RMTObject_Event_Bound.sql` | 7 (7.6) | covered |
| 5 | `call_RMTObject_Event_Name.sql` | 7 (7.2) | covered |
| 6 | `call_RMTObject_Event_Owner.sql` | 7.4 | covered |
| 7 | `call_RMTObject_Event_Properties.sql` | 7 (7.7) | covered |
| 8 | `call_RMTObject_Event_RMPObject_Close.sql` | 7.12 | covered |
| 9 | `call_RMTObject_Event_RMPObject_Open.sql` | 7.11 | covered |
| 10 | `call_RMTObject_Event_RMTObject_Close.sql` | 7.10 | covered |
| 11 | `call_RMTObject_Event_RMTObject_Open.sql` | 7.9 | covered |
| 12 | `call_RMTObject_Event_Resource.sql` | 7 (7.5) | covered |
| 13 | `call_RMTObject_Event_Transform.sql` | 7 (7.8) | covered |
| 14 | `call_RMTObject_Event_Type.sql` | 7 (7.3) | covered |
| 15 | `call_RMTObject_Log.sql` | 5.3 | covered |
| 16 | `call_RMTObject_Parent_Geo.sql` | 13.3 | covered |
| 17 | `call_RMTObject_Select.sql` | 5.4 | covered |
| 18 | `call_RMTObject_Validate.sql` | 5.1 | covered |
| 19 | `call_RMTObject_Validate_Bound.sql` | 6.5 | covered |
| 20 | `call_RMTObject_Validate_Campus.sql` | 6.11 | covered |
| 21 | `call_RMTObject_Validate_Coord_Car.sql` | 6.8 | covered |
| 22 | `call_RMTObject_Validate_Coord_Cyl.sql` | 6.9 | covered |
| 23 | `call_RMTObject_Validate_Coord_Geo.sql` | 6.10 | covered |
| 24 | `call_RMTObject_Validate_Coord_Nul.sql` | 6.7 | covered |
| 25 | `call_RMTObject_Validate_Name.sql` | 6.1 | covered |
| 26 | `call_RMTObject_Validate_Owner.sql` | 6.3 | covered |
| 27 | `call_RMTObject_Validate_Properties.sql` | 6.6 | covered |
| 28 | `call_RMTObject_Validate_Resource.sql` | 6.4 | covered |
| 29 | `call_RMTObject_Validate_Transform.sql` | 6.7 | covered |
| 30 | `call_RMTObject_Validate_Type.sql` | 6.2 | covered |
| 31 | `get_RMTObject.sql` | 10.1 | covered |
| 32 | `get_RMTObject_Compute.sql` | 13.2 | covered |
| 33 | `get_RMTObject_Update.sql` | 10.2 | covered |
| 34 | `search_RMTObject.sql` | 12, 14 items 1-4 | covered |
| 35 | `set_RMTObject_Bound.sql` | 9, 10.5 | covered |
| 36 | `set_RMTObject_Campus_Close.sql` | 13.6 | covered |
| 37 | `set_RMTObject_Campus_Configure.sql` | 13.5 | covered |
| 38 | `set_RMTObject_Campus_Open_Earth.sql` | 13.4 | covered |
| 39 | `set_RMTObject_Fabric_Close.sql` | 13.10 | covered |
| 40 | `set_RMTObject_Fabric_Configure.sql` | 13.9 | covered |
| 41 | `set_RMTObject_Fabric_Open_Earth.sql` | 13.7 | covered |
| 42 | `set_RMTObject_Fabric_Open_Misc.sql` | 13.8 | covered |
| 43 | `set_RMTObject_Name.sql` | 10.5 | covered |
| 44 | `set_RMTObject_Owner.sql` | 10.5, 14 item 5 | covered |
| 45 | `set_RMTObject_Properties.sql` | 10.5 | covered |
| 46 | `set_RMTObject_RMPObject_Close.sql` | 10.10, 14 items 6, 10 | covered |
| 47 | `set_RMTObject_RMPObject_Open.sql` | 10.9 | covered |
| 48 | `set_RMTObject_RMTObject_Close.sql` | 10.8 | covered |
| 49 | `set_RMTObject_RMTObject_Open.sql` | 10.7 | covered |
| 50 | `set_RMTObject_Resource.sql` | 10.5 | covered |
| 51 | `set_RMTObject_Transform.sql` | 10.6 | covered |
| 52 | `set_RMTObject_Type.sql` | 10.5 | covered |

### `MySQL/Procedures/RMTMatrix` (10 of 10) — `matrix.md` section 13, all covered

`call_RMTMatrix_Car.sql`, `call_RMTMatrix_Cyl.sql`, `call_RMTMatrix_Geo.sql`, `call_RMTMatrix_Inverse.sql`,
`call_RMTMatrix_Mult.sql`, `call_RMTMatrix_Nul.sql`, `call_RMTMatrix_Relative.sql`, `call_RMTMatrix_Rotate.sql`,
`call_RMTMatrix_Scale.sql`, `call_RMTMatrix_Translate.sql`.

### Functions touched

| function (file under `MySQL/Functions`) | section | |
|---|---|---|
| `Format_Digits` (`Format_Digits.sql`) | 2.1 | covered |
| `Format_Double` (`Format_Double.sql`) | 2.2 | covered |
| `Format_Float` (`Format_Float.sql`) | 2.3 | covered (not called in scope) |
| `Format_Double3`, `Format_Double4` | 2.4 | covered |
| `Format_Json_String` | 2.5 | covered |
| `Format_Name` (`Format_Name.sql`) | 2.6 | covered |
| `Format_Type_T`, `Format_Type_P` | 2.6 | covered |
| `Format_Position`, `Format_Rotation`, `Format_Scale` (`Format_Transform.sql`) | 2.6 | covered |
| `Format_Bound` | 2.6 | covered |
| `Format_Properties_T` | 2.6 | covered |
| `Format_Resource` | 2.6 | covered |
| `Format_Change` | 2.6 | covered |
| `Format_ObjectHead` | 2.6 | covered |
| `Format_Control` | 2.6, 3.3 | covered |
| `Format_RMTObject`, `Json_RMTObject` (`Json_RMTObject.sql`) | 2.7 | covered |
| `Format_RMPObject`, `Json_RMPObject` (`Json_RMPObject.sql`) | 2.8 | covered |
| `ArcLength` | 2.9 | covered |
| `IPstob` (`IPstob.sql`) | 2.10 | covered |
| `Descendant_T` | 2.11, 14 item 4 | covered (not called by MySQL) |
| `Table_Error`, `Table_Event`, `Table_Object`, `Table_Results` (comments only) | 0.2, 0.3, 2.11 | covered |

### Shared and physical procedures called

| procedure | section | |
|---|---|---|
| `Procedures/call_Error.sql` | 3.1 | covered |
| `Procedures/ETL/call_Event_Push.sql` | 3.2, 14 item 5 | covered |
| `Procedures/ETL/etl_Events.sql` | 3.3 | covered |
| `RMPObject/call_RMPObject_Validate_Name / _Type / _Owner / _Resource / _Transform / _Bound.sql` | 6.12 | covered |
| `RMPObject/call_RMPObject_Delete_Descendants.sql` | 8.2 | covered |
| `RMPObject/call_RMPObject_Select.sql` | 5.4 | covered |
| `RMPObject/call_RMPObject_Event.sql`, `_Event_Type`, `_Event_Owner`, `_Event_Resource` | 13.9 | covered |

### Tables and seeds

`RMTType`, `RMTObject`, `RMTObjectLog` (1.1-1.3); `RMTSubsurface`, `RMTMatrix` (`matrix.md` 1); `RMPObject`,
`RMPType`, `RMEvent`, `Admin`, `Version`, the `RMRoot` seed row, `RMCType` (1.5); `Version/000`, `001`, `002`,
`003` (1.6) — all covered.
