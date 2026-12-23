# spec003/root.md — RMRoot actions of version-003, with the shared tables, formats and procedures

Sources read (nothing was executed):

- DB  = `stock003/MSF_Map_Db/MySQL/` (branch version-003, commit 8fd13614cf66a068da11f2593d7a855050b74df7)
- SS  = `stock003/MSF_Map_Db/SQL_Server/` (same commit; consulted only to learn intent, see §9)
- SVC = `stock003/MSF_Map_Svc/svc/` (branch version-003, commit 315d1b0c91b29477ac640bae933dddad64f42273)

Line numbers are 1-based lines of the named file. Every `.sql` file starts with a 17-line licence block.
`celestial.md` (same directory) is the companion file for RMCObject; it relies on §0-§3 and §5 of this file.

Conventions

- `ERR(code, 'msg')` = `CALL call_Error (code, 'msg', nError)`: append one row `(dwError = code, sError = msg)` to
  the per-call list `Error`, then `nError = nError + 1` (§1.1). The text between the quotes is the message VERBATIM.
- "accumulate" = independent `IF` blocks, several errors can be appended in one call. "chain" = one
  `IF / ELSEIF` chain, at most one error from it. A test whose operand is NULL is false (SQL three-valued logic);
  this matters and is called out where it does.
- A string in a code block is literal: every space, comma, quote and bracket is significant.
- `<I(x)>` = `CAST(x AS CHAR)` of an integer: plain decimal, leading `-` if negative, no padding.
  `<D(x)>` = `Format_Double(x)`, `<F(x)>` = `Format_Float(x)`, `<S(x)>` = `Format_Json_String(x)` (§3).
- "inferred" marks a statement that rests on documented MySQL or driver behaviour and not on text in the three
  source trees. §10 lists what could not be determined at all.
- Class constants (same value in every file that declares one): `SBO_CLASS_NULL = 0`, `SBO_CLASS_RROOT = 52`
  (only in the seed row and `_Notes/Constants.sql` 24), `SBO_CLASS_RMROOT = 70`, `SBO_CLASS_RMCOBJECT = 71`,
  `SBO_CLASS_RMTOBJECT = 72`, `SBO_CLASS_RMPOBJECT = 73` (`_Notes/Constants.sql` 23-28).
- Flag constants (`_Notes/Constants.sql` 30-37): `OBJECTHEAD_FLAG_SUBSCRIBE_PARTIAL = 0x10 (16)`,
  `OBJECTHEAD_FLAG_SUBSCRIBE_FULL = 0x20 (32)`, `SUBSCRIBE_REFRESH_EVENT_EX_FLAG_OPEN = 0x01`, `_CLOSE = 0x02`,
  `_PARTIAL = 0x10 (16)`. (`_RESET = 0x04` and `_ADDENDUM = 0x08` are declared and never used.)

---------------------------------------------------------------------------------------------------------------

## 0. The service entry (what a caller sends, what comes back)

### 0.1 RMRoot handler — `SVC/Handlers/RMRoot.js`

REST name `'rmroot'` (line 32). REST actions use `RunQuery` (line 42); Socket.IO actions use `RunQuery2` (line 143).
A REST action `<a>` of handler `<n>` is the route `POST <prefix><n>/<a>` (`npm_mvsf/package/handler.js` 27-33; the
prefix is `Settings.REST.sPrefix` or empty, `npm_mvsf/package/server.js` 62). The `Param` member (0 or 1) of each
action is read by nothing: its only use is in a commented-out test (`SVC/utils.js` 70).

**1 REST action, 9 Socket.IO actions. None of the Socket.IO actions is also a REST route.**

| # | carrier | event / route | procedure | ordered `aData` | lines |
|---|---|---|---|---|---|
| R1 | REST | `update` (`POST /rmroot/update`) | `get_RMRoot` | `twRMRootIx` | 34-40 |
| 1 | IO | `RMRoot:update` | `get_RMRoot_Update` | `twRMRootIx` | 44-50 |
| 2 | IO | `RMRoot:name` | `set_RMRoot_Name` | `twRMRootIx`, `Name_wsRMRootId` | 52-58 |
| 3 | IO | `RMRoot:owner` | `set_RMRoot_Owner` | `twRMRootIx`, `Owner_twRPersonaIx` | 60-66 |
| 4 | IO | `RMRoot:rmcobject_close` | `set_RMRoot_RMCObject_Close` | `twRMRootIx`, `twRMCObjectIx_Close`, `bDeleteAll` | 68-76 |
| 5 | IO | `RMRoot:rmcobject_open` | `set_RMRoot_RMCObject_Open` | `twRMRootIx`, `Name_wsRMCObjectId`, `Type_bType`, `Type_bSubtype`, `Type_bFiction`, `Owner_twRPersonaIx`, `Resource_qwResource`, `Resource_sName`, `Resource_sReference`, `Transform_Position_dX`, `Transform_Position_dY`, `Transform_Position_dZ`, `Transform_Rotation_dX`, `Transform_Rotation_dY`, `Transform_Rotation_dZ`, `Transform_Rotation_dW`, `Transform_Scale_dX`, `Transform_Scale_dY`, `Transform_Scale_dZ`, `Orbit_Spin_dttxPeriod`, `Orbit_Spin_dttxOrigin`, `Orbit_Spin_dA`, `Orbit_Spin_dB`, `Bound_dX`, `Bound_dY`, `Bound_dZ`, `Properties_fMass`, `Properties_fGravity`, `Properties_fColor`, `Properties_fBrightness`, `Properties_fReflectivity` (31) | 78-93 |
| 6 | IO | `RMRoot:rmpobject_close` | `set_RMRoot_RMPObject_Close` | `twRMRootIx`, `twRMPObjectIx_Close`, `bDeleteAll` | 95-101 |
| 7 | IO | `RMRoot:rmpobject_open` | `set_RMRoot_RMPObject_Open` | `twRMRootIx`, `Name_wsRMPObjectId`, `Type_bType`, `Type_bSubtype`, `Type_bFiction`, `Type_bMovable`, `Owner_twRPersonaIx`, `Resource_qwResource`, `Resource_sName`, `Resource_sReference`, `Transform_Position_dX`, `_dY`, `_dZ`, `Transform_Rotation_dX`, `_dY`, `_dZ`, `_dW`, `Transform_Scale_dX`, `_dY`, `_dZ`, `Bound_dX`, `Bound_dY`, `Bound_dZ` (23) | 103-116 |
| 8 | IO | `RMRoot:rmtobject_close` | `set_RMRoot_RMTObject_Close` | `twRMRootIx`, `twRMTObjectIx_Close`, `bDeleteAll` | 118-124 |
| 9 | IO | `RMRoot:rmtobject_open` | `set_RMRoot_RMTObject_Open` | `twRMRootIx`, `Name_wsRMTObjectId`, `Type_bType`, `Type_bSubtype`, `Type_bFiction`, `Owner_twRPersonaIx`, `Resource_qwResource`, `Resource_sName`, `Resource_sReference`, `Transform_Position_dX`, `_dY`, `_dZ`, `Transform_Rotation_dX`, `_dY`, `_dZ`, `_dW`, `Transform_Scale_dX`, `_dY`, `_dZ`, `Bound_dX`, `Bound_dY`, `Bound_dZ`, `Properties_bLockToGround`, `Properties_bYouth`, `Properties_bAdult`, `Properties_bAvatar`, `bCoord`, `dA`, `dB`, `dC` (30) | 126-141 |

(In rows 7 and 9 `_dY` etc. abbreviate the full names; the source spells every name out.)
Every `aData` list has exactly as many entries as the procedure has `IN` parameters after the leading ones
(counted mechanically for all ten procedures; see §0.2 for the leading ones).

A tenth way in: the `subscribe` action of `SVC/Handlers/RMBase.js` (56-58, 67-95) with
`{ wClass_Object: 70, twObjectIx: <ix> }` calls `get_RMRoot_Update` with `twRMRootIx = <ix>` (table at 26-44) through
`RunQuery2Ex (..., bRecover = true, ...)`. On `nResult == 0` it parses row 0 of result set 0, joins the socket to the
room `'<Self.wClass>-<Self.twObjectIx>'` (e.g. `70-1`), emits the event `recover` with
`{ nResult, aResultSet }` and answers the acknowledgement with `{ nResult: 0, aResultSet: [] }`
(`SVC/utils.js` 83-104). On failure it answers like a plain action.

### 0.2 How a call is composed — `SVC/utils.js` and the MySQL adapter

- REST (`RunQuery`, `SVC/utils.js` 42-64): `Compose (sProc, pData, aData, Session.sIPAddress)`.
  The call is `CALL <sProc>(<ip>, <aData values in order>, @result); SELECT @result AS result;`.
- Socket.IO (`RunQuery2` -> `RunQuery2Ex`, `SVC/utils.js` 66-119): `Compose (sProc, pData, aData, Session.sIPAddress,
  (Session.twRPersonaIx ? Session.twRPersonaIx : 0), 2)` (line 72). The call is
  `CALL <sProc>(<ip>, <persona>, <aData values in order>, @result); SELECT @result AS result;`.
- `Session.twRPersonaIx` is `1` after a successful `login` and `0` after `logout` or before any login
  (`SVC/mapbase.js` 57, 65). No request field can set it.
- `Compose` and `Exec` are in the published adapter `@metaversalcorp/mvsql_mysql` 0.1.7
  (`scratchpad/npm_mvsql/package/server.js`, not in either repository). Its rules, read from that file:
  - a field that is a finite JS number is bound as that number; a JS string is bound as a string after sanitising;
    `null` is bound as SQL NULL; anything else (missing, `undefined`, boolean, `NaN`, `Infinity`, object) makes
    `Compose` return null: no database call, answer `{ nResult: -1, aResultSet: [] }`;
  - Socket.IO string sanitising (`#escapeString3`, lines 35-39): delete every character in
    `[\u0000-\u001F\u007F-\u009F]`, then `'` -> `''`, then `\` -> `\\`, then `"` -> `\"`. REST sanitising
    (`#escapeString`, 25-28): the last three steps only. The result is then bound through a `?` placeholder, so
    the database receives and stores the sanitised text literally (`O'Brien` is stored as `O''Brien`,
    `a"b` as `a\"b`). This happens before the procedures and is not part of them.
  - `Exec` (122-156): `nResult` = the `result` column of the last statement; `aResultSet` = every result set the
    procedure selected, in order, each an array of row objects keyed by column name. Any SQL error makes the
    answer `{ nResult: -1, aResultSet: [] }` (`SVC/utils.js` 44, 54-59).
- Answer object: `{ nResult: <n>, aResultSet: [ ... ] }` (`SVC/utils.js` 32-36, 44, 68, 99-104).

### 0.3 How a bound value becomes a procedure parameter (all "inferred": MySQL assignment rules)

No file in DB or SVC sets `sql_mode`, so the server default applies (§10). Under the MySQL 8 default (strict):

| parameter type | JS number | JS string | null |
|---|---|---|---|
| `BIGINT` | integer as is; a fraction rounds half away from zero; outside the signed 64-bit range is an SQL error | numeric text converts the same way; other text is an SQL error | NULL |
| `TINYINT UNSIGNED` | 0..255 as is; a fraction rounds; outside 0..255 is an SQL error | same | NULL |
| `DOUBLE` | the IEEE double | numeric text parses; other text is an SQL error | NULL |
| `FLOAT` | the double rounded to the nearest IEEE single | same | NULL |
| `VARCHAR (n)` | its decimal text | the text; longer than n characters is an SQL error | NULL |

An SQL error anywhere inside a procedure is not caught by any handler in scope: the `CALL` fails, the service
answers `{ nResult: -1, aResultSet: [] }`. (Literally the connection is then left with an open transaction and
its temporary tables still present, which poisons later calls on that pooled connection. A re-implementation
should roll back and answer -1.)

---------------------------------------------------------------------------------------------------------------

## 1. Shared procedures

### 1.1 `DB/Procedures/call_Error.sql`

Signature (25-30): `call_Error (IN dwError INT, IN sError VARCHAR (255), INOUT nError INT)`

```
nError = IFNULL (nError, 0)                               -- 32
INSERT Error (dwError, sError) VALUES (dwError, sError)   -- 34-36
nError = nError + 1                                       -- 38
```

`Error` is a per-call temporary table created by every top-level procedure:
`nOrder INT NOT NULL AUTO_INCREMENT PRIMARY KEY, dwError INT NOT NULL, sError VARCHAR (255) NOT NULL`
(e.g. `Procedures/RMRoot/set_RMRoot_Name.sql` 44-49). The error result set is always
`SELECT dwError, sError FROM Error;` (two columns; no ORDER BY, insertion order — inferred).

### 1.2 `DB/Procedures/ETL/call_Event_Push.sql`

Signature (29-32): `call_Event_Push (OUT bError INT)`

```
INSERT INTO RMEvent (sType, Self_wClass, Self_twObjectIx, Child_wClass, Child_twObjectIx, wFlags, twEventIz,
                     sJSON_Object, sJSON_Child, sJSON_Change)
SELECT the same ten columns FROM Event ORDER BY nOrder ASC        -- 34-38
bError = IF (ROW_COUNT () > 0, 0, 1)                              -- 40
```

**Pushing zero events is an error here.** That is one of the two reasons no owner can be changed (§9 B1, B2).
`Event` is a per-call temporary table created by every `set_*` procedure
(`set_RMRoot_Name.sql` 52-65): `nOrder INT NOT NULL AUTO_INCREMENT PRIMARY KEY, sType VARCHAR (50) NOT NULL,
Self_wClass SMALLINT NOT NULL, Self_twObjectIx BIGINT NOT NULL, Child_wClass SMALLINT NOT NULL,
Child_twObjectIx BIGINT NOT NULL, wFlags SMALLINT NOT NULL, twEventIz BIGINT NOT NULL, sJSON_Object TEXT NOT NULL,
sJSON_Child TEXT NOT NULL, sJSON_Change TEXT NOT NULL`.

### 1.3 `DB/Procedures/ETL/etl_Events.sql` — how a queued event reaches clients

Signature (29-32): `etl_Events (OUT bError INT)`. The service calls it once a second and again at once while rows
remain (`SVC/utils.js` 125-172).

```
take the 100 lowest twEventIx of RMEvent                                    -- 41-46
RESULT SET 0: one row per taken event, ordered by twEventIx, column `Object` =   -- 48-61
RESULT SET 1: one row, column nCount = number of rows left in RMEvent after the delete   -- 67-68
delete the taken rows (63-65); COMMIT (70); bError = 0 (74)
```

`Object` text, exactly (48-57):

```
{ "sType": "<sType>", "pControl": <Format_Control>, "pObject": <sJSON_Object>, "pChild": <sJSON_Child>, "pChange": <sJSON_Change> }
```

`sType` is inserted raw between the quotes (line 51). `Format_Control` is §3.9. The service parses each row and
emits it as the event `refresh` to the room `GLOBALREFRESH` (`SVC/utils.js` 139-146): every event goes to every
subscriber of that room, whatever object it is about.

Example (a root renamed to `Hub`, root 1, its twEventIz was 4 before the change):

```
{ "sType": "NAME", "pControl": { "Self": { "wClass": 70, "twObjectIx": 1 }, "Child": { "wClass": 0, "twObjectIx": 0 }, "wFlags": 16, "twEventIz": 4 }, "pObject": { "wsName": "Hub" }, "pChild": { }, "pChange": { } }
```

### 1.4 `DB/Functions/IPstob.sql` (used by every Log procedure)

`IPstob (sIPAddress VARCHAR (16)) RETURNS BINARY(4)` = `UNHEX (HEX (INET_ATON (sIPAddress)))` (25-33).
An address MySQL cannot parse as dotted IPv4 gives NULL, and the NOT NULL log column then raises an SQL error
(answer -1, §0.3) — so does an address longer than 16 characters (inferred). The log tables are not readable
through any action, so the value written is not observable; only this failure is.

---------------------------------------------------------------------------------------------------------------

## 2. Tables

### 2.1 `DB/Tables/Admin.sql` (25-34)

`twRPersonaIx BIGINT NOT NULL`, primary key. Comment (22): "For now, anyone in this table is considered an admin
and can do all adminy stuff". Seed (`Version/000-Initialize_database.sql` 31-33): one row, `twRPersonaIx = 1`.
The only use: every `call_*_Validate` requires the caller's persona to be in it (§4.6).

### 2.2 `DB/Tables/RMRoot.sql` — table `RMRoot` (21-38)

| column | type | meaning |
|---|---|---|
| ObjectHead_Parent_wClass | SMALLINT NOT NULL | class of the parent; 52 in the seed row |
| ObjectHead_Parent_twObjectIx | BIGINT NOT NULL | index of the parent; 1 in the seed row |
| ObjectHead_Self_wClass | SMALLINT NOT NULL | always 70 |
| ObjectHead_Self_twObjectIx | BIGINT NOT NULL AUTO_INCREMENT, primary key | the root's index (`twRMRootIx`) |
| ObjectHead_twEventIz | BIGINT NOT NULL | event counter: +1 for every event this root is the Self of (§4.1); the vendor calls it the "Sequence number of the object's last event" (`Docs/Database-Schema.md` 24), see §11.3 item 2 |
| ObjectHead_wFlags | SMALLINT NOT NULL | stored 32; never sent (the flags sent are chosen per result set, §3.10) |
| Name_wsRMRootId | VARCHAR (48) NOT NULL | the name, sent as `wsName` |
| Owner_twRPersonaIx | BIGINT NOT NULL | the owner; never sent to a client (§9 note on owner) |

Seed (`Version/000-Initialize_database.sql` 35-37): one row `(52, 1, 70, <auto: 1 on a new database>, 0, 32, 'Root', 1)`.
No procedure in scope creates or deletes a root.

### 2.3 `DB/Tables/RMRoot.sql` — table `RMRootLog` (64-79)

`dtCreated DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP, twLogIx BIGINT NOT NULL AUTO_INCREMENT (primary key),
bOp TINYINT UNSIGNED NOT NULL, dwIPAddress BINARY(4) NOT NULL, twRPersonaIx BIGINT NOT NULL, twRMRootIx BIGINT NOT NULL`.
One row per successful `set_RMRoot_*` call. No action reads it.

`bOp` values — three sources disagree; the last column is what the procedures write (SS writes the same):

| operation | comment in `Tables/RMRoot.sql` 42-62 | `_Notes/Constants.sql` 41-58 | written |
|---|---|---|---|
| Name | 3 | 1 | **1** (`set_RMRoot_Name.sql` 34) |
| Owner | 5 | 3 | **3** (`set_RMRoot_Owner.sql` 34) |
| RMCObject_Open | 14 | 12 | **12** (`set_RMRoot_RMCObject_Open.sql` 64) |
| RMCObject_Close | 15 | 13 | **14** (`set_RMRoot_RMCObject_Close.sql` 36) |
| RMTObject_Open | 16 | 14 | **13** (`set_RMRoot_RMTObject_Open.sql` 63) |
| RMTObject_Close | 17 | 15 | **14** (`set_RMRoot_RMTObject_Close.sql` 36) |
| RMPObject_Open | 18 | 16 | **16** (`set_RMRoot_RMPObject_Open.sql` 56) |
| RMPObject_Close | 19 | 17 | **17** (`set_RMRoot_RMPObject_Close.sql` 36) |

### 2.4 `DB/Tables/RMEvent.sql` (21-43) — the event queue

`twEventIx BIGINT NOT NULL AUTO_INCREMENT (primary key), sType VARCHAR (32) NOT NULL,
Self_wClass TINYINT UNSIGNED NOT NULL, Self_twObjectIx BIGINT NOT NULL, Child_wClass TINYINT UNSIGNED NOT NULL,
Child_twObjectIx BIGINT NOT NULL, wFlags SMALLINT NOT NULL, twEventIz BIGINT NOT NULL,
sJSON_Object TEXT NOT NULL, sJSON_Child TEXT NOT NULL, sJSON_Change TEXT NOT NULL`.
Rows are appended by `call_Event_Push` and removed by `etl_Events`, in `twEventIx` order.

### 2.5 `DB/Tables/Version.sql` (25-36) and the migrations

`Version (dtStamp DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP, nVersion INT NOT NULL primary key, sDescription VARCHAR (255) NOT NULL)`.
A new database gets rows 0, 1, 2, 3 (`Version/000` 82-84, `001` 64-66, `002` 34-35, `003` 414-416). What they leave
behind on a new database: the `Admin` row, the `RMRoot` row, the type tables (celestial types as renumbered by
`003`, `celestial.md` §1.1; `RMTType` and `RMPType` below), and the renamed `RMCObject` columns
`Orbit_Spin_dttxPeriod`, `Orbit_Spin_dttxOrigin` (`002` 31-32, `003` 100-105). `001` copies rows only when a
database named `MVD_RP1_Map` exists (29).

`RMTType` (`Version/000` 61-74, `003` 135-137): 0 `''`, 1 `'Mantle'` (was `'Root'`), 2 `'Water'`, 3 `'Land'`,
4 `'Country'`, 5 `'Territory'`, 6 `'State'`, 7 `'County'`, 8 `'City'`, 9 `'Community'`, 10 `'Sector'`, 11 `'Parcel'`.
`RMPType` (`Version/000` 76-80): 0 `''`, 1 `'Transport'`, 2 `'Other'`.
**No procedure in scope reads any type table**: a type number is never checked against them.

### 2.6 `RMTObject`, `RMPObject`, `RMTSubsurface`, `RMTMatrix` (written by the root's open and close actions)

`DB/Tables/RMTObject.sql` 35-85 — `RMTObject`: the six `ObjectHead_*` columns as in §2.2 (Self class 72),
`Name_wsRMTObjectId VARCHAR (48)`, `Type_bType`, `Type_bSubtype`, `Type_bFiction` (TINYINT UNSIGNED),
`Owner_twRPersonaIx BIGINT`, `Resource_qwResource BIGINT`, `Resource_sName VARCHAR (48) DEFAULT ''`,
`Resource_sReference VARCHAR (128) DEFAULT ''`, `Transform_Position_dX/dY/dZ`, `Transform_Rotation_dX/dY/dZ/dW`,
`Transform_Scale_dX/dY/dZ`, `Bound_dX/dY/dZ` (all DOUBLE), `Properties_bLockToGround`, `Properties_bYouth`,
`Properties_bAdult`, `Properties_bAvatar` (TINYINT UNSIGNED). All NOT NULL.

`DB/Tables/RMPObject.sql` 35-77 — `RMPObject`: the same without the four `Properties_*` columns and with
`Type_bMovable TINYINT UNSIGNED` after `Type_bFiction`; the name column is `Name_wsRMPObjectId VARCHAR (48) DEFAULT ''`.

`DB/Tables/RMTMatrix.sql` 21-38 — `RMTSubsurface (twRMTObjectIx BIGINT primary key, tnGeometry TINYINT UNSIGNED,
dA DOUBLE, dB DOUBLE, dC DOUBLE)`: geometry 0 Nul, 1 Car (x, y, z), 2 Cyl (angle, height, radius),
3 Geo (latitude, longitude, radius). 40-69 — `RMTMatrix (bnMatrix BIGINT primary key, d00..d33 DOUBLE, defaults
the identity)`: row `+ix` is the object's matrix, row `-ix` its inverse (30-31).

---------------------------------------------------------------------------------------------------------------

## 3. Format functions (`DB/Functions/`)

Every object text and every event text is built from these. A fragment starts with `, ` (comma, space) so that
fragments concatenate; `Format_ObjectHead` is the one exception.

### 3.1 `Format_Digits.sql` — `Format_Digits (d DOUBLE, nDigit INT) RETURNS VARCHAR (32)` (28-83)

"d rounded to nDigit significant digits, as a JSON number: a mantissa from 1 to 10 without trailing zeros, then
e+n or e-n unless the exponent is 0" (comment, 25-27).

```
sNumber = LOWER (CAST (ABS (d) AS CHAR))      -- 36: MySQL's text of |d| (see below)
sSign   = '-' if d < 0 else ''                -- 37
nExponent = 0 ; sResult = '0'                 -- 44-45
nE = position of 'e' in sNumber (0 if none)                       -- 47
if nE > 0: nExponent = the signed integer after the 'e' ; sNumber = the text before the 'e'   -- 48-52
nPoint = position of '.' in sNumber ; if 0: nPoint = LENGTH (sNumber) + 1                     -- 54-58
sDigit = sNumber without the '.'                                                              -- 61
nLead  = number of leading '0' characters of sDigit                                          -- 62
if nLead < LENGTH (sDigit):                   -- 64: at least one non-zero digit, that is d <> 0
    sDigit    = the digits from the first non-zero one, right-padded with '0' to 17, cut to 17         -- 66
    nExponent = nExponent + nPoint - 2 - nLead                                                   -- 67
    dMantissa = ROUND (the exact decimal  <digit 1>.<digits 2..17>  ,  nDigit - 1)              -- 69
    if dMantissa >= 10: dMantissa = 1 ; nExponent = nExponent + 1                                -- 71-75
    sMantissa = decimal text of dMantissa, trailing '0' removed, then a trailing '.' removed     -- 77
    sResult   = sSign + sMantissa + ('' if nExponent = 0 else 'e' + ('+' if nExponent > 0 else '') + <I(nExponent)>)   -- 79
return sResult                                -- 82
```

Stated without MySQL:

1. `d = 0` (either sign) -> `0`. (NULL also gives `0`: every test on a NULL is false and the default result is
   returned.)
2. Take the **shortest decimal digit string that reads back as exactly |d|** (at most 17 significant digits) and
   its decimal exponent `E`, so that `|d| = D1.D2D3... x 10^E` (inferred: that is what `CAST (double AS CHAR)`
   writes; the function's own comment says "the digits CAST writes, which read back as exactly d").
3. Round that DECIMAL digit string to `nDigit` significant digits, half away from zero (inferred: `ROUND` on an
   exact `DECIMAL (18, 16)`). The rounding is done on the decimal digits of step 2, not on the binary value.
4. If the rounding carried to 10, the mantissa is `1` and `E` is one more.
5. Print: optional `-`, the mantissa without trailing zeros (and without a `.` if nothing follows it), then
   nothing if `E = 0`, else `e+<E>` for positive `E` or `e-<|E|>` for negative `E`. No zero padding of the exponent.

There is no fixed notation: `10` is `1e+1`, `0.5` is `5e-1`.

### 3.2 `Format_Double.sql` — `Format_Double (d DOUBLE) RETURNS VARCHAR (32)` (26-43)

"d with the fewest significant digits (15 to 17) that read back as exactly d" (25).

```
nDigit = 15 ; sResult = Format_Digits (d, 15)               -- 33-34
while nDigit < 17 and (sResult read as a double) <> d:      -- 36
    nDigit = nDigit + 1 ; sResult = Format_Digits (d, nDigit)   -- 38-39
return sResult                                              -- 42
```

Because step 2 of §3.1 already starts from the shortest round-trip digits, the result is those same digits in
mantissa-exponent form (derived, not stated in the source). Worked examples:

| d | text | why |
|---|---|---|
| 0, -0 | `0` | rule 1 |
| 1 | `1` | E = 0 |
| -1 | `-1` | |
| 1.5 | `1.5` | |
| 0.5 | `5e-1` | digits `5`, E = -1 |
| -0.25 | `-2.5e-1` | |
| 10 | `1e+1` | |
| 100 | `1e+2` | |
| 6371000 | `6.371e+6` | |
| 123456.789 | `1.23456789e+5` | |
| 149598023000 | `1.49598023e+11` | the source's own example (26) |
| 1e21 | `1e+21` | |
| 1e-7 | `1e-7` | |
| 0.1 + 0.2 | `3.0000000000000004e-1` | needs 17 digits |
| 1 / 3 | `3.333333333333333e-1` | 16 digits; the 15-digit text does not read back |
| 9007199254740992 | `9.007199254740992e+15` | 16 digits |
| 1.7976931348623157e308 | `1.7976931348623157e+308` | largest double |
| 5e-324 | `5e-324` | smallest double |
| -1.23e-4 | `-1.23e-4` | |

### 3.3 `Format_Float.sql` — `Format_Float (d FLOAT) RETURNS VARCHAR (32)` (26-47)

"d with the fewest significant digits (6 to 9) that read back as exactly d" (25).

```
nDigit = 6 ; sResult = Format_Digits (d, 6)                 -- 33-34   (d widens exactly to a double)
fCheck (a FLOAT) = sResult read as a double, then rounded to single       -- 37
while nDigit < 9 and fCheck <> d:                           -- 39
    nDigit = nDigit + 1 ; sResult = Format_Digits (d, nDigit) ; fCheck = the same conversion   -- 41-43
return sResult                                              -- 46
```

The digits rounded are those of the single **widened to a double** (so for the single nearest 0.1 they are
`10000000149011612`), rounded to 6, 7, 8 then 9 significant digits; the first text that converts back to the same
single wins; the 9-digit text is taken unchecked. Implement it literally: it is not always the shortest text
that reads back as the single. Worked examples (value = the single nearest to):

| single | text | steps |
|---|---|---|
| 0 | `0` | |
| 1 | `1` | |
| 0.5 | `5e-1` | |
| 0.1 | `1e-1` | 6 digits of `1.0000000149011612e-1` |
| 9.81 | `9.81` | 6 digits of `9.8100004196167` |
| 1 / 3 | `3.3333334e-1` | 6 digits `3.33333e-1` and 7 digits `3.333333e-1` read back as other singles; 8 digits does |
| 16777215 | `1.6777215e+7` | 6 digits `1.67772e+7` no, 7 digits `1.677722e+7` no, 8 digits yes |
| 5.972e24 | `5.972e+24` | |
| -2.5 | `-2.5` | |

### 3.4 `Format_Double3.sql` (25-35), `Format_Double4.sql` (25-36)

```
Format_Double3 (dX, dY, dZ)     = [<D(dX)>,<D(dY)>,<D(dZ)>]
Format_Double4 (dX, dY, dZ, dW) = [<D(dX)>,<D(dY)>,<D(dZ)>,<D(dW)>]
```

No spaces inside the brackets.

### 3.5 `Format_Json_String.sql` — `Format_Json_String (s VARCHAR (512)) RETURNS VARCHAR (1024)` (26-34)

`RETURN JSON_QUOTE (s)` (33): "s as a JSON string: in quotes, with quotes, backslashes and control characters
escaped" (25). Inferred from MySQL's `JSON_QUOTE` (the tree gives only the call): wrap in `"`; `"` -> `\"`;
`\` -> `\\`; backspace, form feed, newline, carriage return, tab -> `\b`, `\f`, `\n`, `\r`, `\t`; any other
character below U+0020 -> `\u00XX` (four hex digits; their case is §10); `/` and every character from U+0020 up,
including non-ASCII, are written as they are. NULL gives NULL, which makes the whole enclosing text NULL (the
name and resource columns are NOT NULL, and every setter rejects a NULL first).

The SQL Server twin (`SS/Functions/Format_Json_String.sql` 32-34) is `STRING_ESCAPE (s, 'json')` with `\/` turned
back into `/`: the same intent.

### 3.6 `Format_Name.sql` — `Format_Name (wsName VARCHAR (48)) RETURNS VARCHAR (512)` (30-38)

```
, "wsName": <S(wsName)>
```

One function for every class; the file also drops the old `Format_Name_C/_T/_P/_R` (21-24).

### 3.7 `Format_Bound.sql` — `Format_Bound (dX, dY, dZ DOUBLE)` (25-35)

```
, "dd3Bound": [<D(dX)>,<D(dY)>,<D(dZ)>]
```

### 3.8 `Format_Change.sql` — `Format_Change (sFragment TEXT) RETURNS TEXT` (25-34)

`CONCAT (INSERT (sFragment, 1, 1, '{'), ' }')` (33): the fragment's first character (its comma) is replaced by
`{`, and ` }` is appended. `, "wsName": "Hub"` becomes `{ "wsName": "Hub" }`.

### 3.9 `Format_Control.sql` — `Format_Control (Self_wClass SMALLINT, Self_twObjectIx BIGINT, Child_wClass SMALLINT, Child_twObjectIx BIGINT, wFlags SMALLINT, twEventIz BIGINT)` (25-54)

```
{ "Self": { "wClass": <I(Self_wClass)>, "twObjectIx": <I(Self_twObjectIx)> }, "Child": { "wClass": <I(Child_wClass)>, "twObjectIx": <I(Child_twObjectIx)> }, "wFlags": <I(wFlags)>, "twEventIz": <I(twEventIz)> }
```

Used only by `etl_Events` (§1.3).

### 3.10 `Format_ObjectHead.sql` — `Format_ObjectHead (Parent_wClass SMALLINT, Parent_twObjectIx BIGINT, Self_wClass SMALLINT, Self_twObjectIx BIGINT, wFlags SMALLINT, twEventIz BIGINT)` (25-56)

"The object's first member, so unlike every other format it has no leading comma" (37).

```
"ObjectHead": { "Parent": { "wClass": <I(Parent_wClass)>, "twObjectIx": <I(Parent_twObjectIx)> }, "Self": { "wClass": <I(Self_wClass)>, "twObjectIx": <I(Self_twObjectIx)> }, "twEventIz": <I(twEventIz)>, "wFlags": <I(wFlags)> }
```

Note the order: the parameters are `(…, wFlags, twEventIz)` but the text is `"twEventIz"` then `"wFlags"`.
`wFlags` is never the stored column: it is 32 for the object asked for (result set 0) and 16 for a child
(`call_*_Select`, §4.5).

### 3.11 `Format_Resource.sql` — `Format_Resource (bSubtype TINYINT UNSIGNED, qwResource BIGINT, sName VARCHAR (48), sReference VARCHAR (128)) RETURNS VARCHAR (2048)` (28-66)

"An attachment point (subtype 255) sends its reference as sAttachment; everything else sends a Resource" (27).

```
sName_ = sName                                                          -- 41
if the first character of sName is '~':                                 -- 43
    n = 1-based position of the first ':' in sName (0 if none)          -- 45
    if n > 0 and LENGTH (sName) = n + 10:                               -- 46: LENGTH counts BYTES
        sName_ = 'https://' + <characters 2 .. n-1> + '-cdn.rp1.com/sector/'
               + <character n+1> + '/' + <characters n+2 .. n+4> + '/' + <characters n+5 .. n+7> + '/'
               + <characters n+1 .. n+10> + '.json'                     -- 48
if bSubtype = 255:  return   , "sAttachment": <S(sReference)>           -- 54-55
else:               return   , "Resource": { "qwResource": <I(qwResource)>, "sName": <S(sName_)>, "sReference": <S(sReference)> }   -- 56-64
```

Example: `sName = '~abc:0123456789'` -> `"sName": "https://abc-cdn.rp1.com/sector/0/123/456/0123456789.json"`.
A `~` name that fails the test is sent unchanged. The stored name is never changed; only the text sent is.
Positions count characters; the length test counts bytes, so ten characters after the `:` that are not all
one-byte fail it. (SS uses `LEN`, a character count: `SS/Functions/Format_Resource.sql` 46. Listed in §9 as D2.)

### 3.12 `Format_Transform.sql` — the placement fragments (five small functions; `Format_Placement_C` is in `celestial.md` §2.3)

```
Format_Precession (dX, dY, dZ)     = , "dv3Precession": [<D>,<D>,<D>]        -- 27-37
Format_Position   (dX, dY, dZ)     = , "dp3Position": [<D>,<D>,<D>]          -- 45-55
Format_Rotation   (dX, dY, dZ, dW) = , "dq4Rotation": [<D>,<D>,<D>,<D>]      -- 63-74
Format_Scale      (dX, dY, dZ)     = , "dd3Scale": [<D>,<D>,<D>]             -- 82-92
```

The old `Format_Transform` function is dropped (21) and nothing replaces it as one function.

### 3.13 `Format_Type_T.sql` (25-35), `Format_Type_P.sql` (25-36), `Format_Properties_T.sql` (25-36)

```
Format_Type_T (bType, bSubtype, bFiction)           = , "bType": <I>, "bSubtype": <I>, "bFiction": <I>
Format_Type_P (bType, bSubtype, bFiction, bMovable) = , "bType": <I>, "bSubtype": <I>, "bFiction": <I>, "bMovable": <I>
Format_Properties_T (bLockToGround, bYouth, bAdult, bAvatar)
                                                    = , "bLockToGround": <I>, "bYouth": <I>, "bAdult": <I>, "bAvatar": <I>
```

(`Format_Type_C`, `Format_Properties_C`, `Format_Color_C`, `Format_Orbit`, `Format_Spin`, `Format_Ring`,
`Format_Placement_C`: `celestial.md` §2.)

### 3.14 `Json_RMRoot.sql` — `Json_RMRoot (twRMRootIx BIGINT, wFlags SMALLINT) RETURNS TEXT` (27-60)

```
{ <Format_ObjectHead (Parent_wClass, Parent_twObjectIx, Self_wClass, Self_twObjectIx, wFlags, twEventIz)><Format_Name (Name_wsRMRootId)> }
```

The complete root text, for the seed row asked for directly:

```
{ "ObjectHead": { "Parent": { "wClass": 52, "twObjectIx": 1 }, "Self": { "wClass": 70, "twObjectIx": 1 }, "twEventIz": 0, "wFlags": 32 }, "wsName": "Root" }
```

A root has exactly two members: `ObjectHead` and `wsName`. No owner, no child count. NULL if the row is missing.
The file also drops `Format_Owner` (23): the owner is not part of any text.

### 3.15 `Json_RMTObject.sql` and `Json_RMPObject.sql`

`Format_RMTObject (twRMTObjectIx)` (28-94) — the fields without head or child count, in this order:
`Format_Type_T`, `Format_Name (Name_wsRMTObjectId)`, `Format_Position (Transform_Position_*)`,
`Format_Rotation (Transform_Rotation_*)`, `Format_Scale (Transform_Scale_*)`, `Format_Bound (Bound_*)`,
`Format_Resource (Type_bSubtype, Resource_*)`, `Format_Properties_T (Properties_*)`.

`Json_RMTObject (twRMTObjectIx, wFlags)` (100-137):
`{ ` + `Format_ObjectHead` + `Format_RMTObject` + `, "nChildren": <I(n)>` + ` }`, where
`n` = (RMTObject rows with parent class 72 and parent index = this) + (RMPObject rows with parent class 72 and
parent index = this) (113-114).

```
{ "ObjectHead": { "Parent": { "wClass": 70, "twObjectIx": 1 }, "Self": { "wClass": 72, "twObjectIx": 3 }, "twEventIz": 0, "wFlags": 16 }, "bType": 1, "bSubtype": 0, "bFiction": 0, "wsName": "Earth", "dp3Position": [0,0,0], "dq4Rotation": [0,0,0,1], "dd3Scale": [1,1,1], "dd3Bound": [6.371e+6,6.371e+6,6.371e+6], "Resource": { "qwResource": 0, "sName": "", "sReference": "" }, "bLockToGround": 0, "bYouth": 0, "bAdult": 0, "bAvatar": 0, "nChildren": 0 }
```

`Format_RMPObject (twRMPObjectIx)` (`Json_RMPObject.sql` 28-88): `Format_Type_P` (with `Type_bMovable`),
`Format_Name (Name_wsRMPObjectId)`, `Format_Position`, `Format_Rotation`, `Format_Scale`, `Format_Bound`,
`Format_Resource (Type_bSubtype, Resource_*)`. `Json_RMPObject` (94-130): head + fields +
`, "nChildren": <I(n)>` + ` }` with `n` = RMPObject rows with parent class 73 and parent index = this (107).

```
{ "ObjectHead": { "Parent": { "wClass": 70, "twObjectIx": 1 }, "Self": { "wClass": 73, "twObjectIx": 9 }, "twEventIz": 0, "wFlags": 16 }, "bType": 2, "bSubtype": 0, "bFiction": 0, "bMovable": 0, "wsName": "Crate", "dp3Position": [1,2,3], "dq4Rotation": [0,0,0,1], "dd3Scale": [1,1,1], "dd3Bound": [1,1,1], "Resource": { "qwResource": 0, "sName": "", "sReference": "" }, "nChildren": 0 }
```

For an attachment point (subtype 255) the `"Resource": { … }` member is replaced by `"sAttachment": "<reference>"`.

---------------------------------------------------------------------------------------------------------------

## 4. Procedures in `DB/Procedures/RMRoot/` (24 files) — helpers

### 4.1 `call_RMRoot_Event.sql`

Signature (25-30): `(IN twRMRootIx BIGINT, OUT twEventIz BIGINT, OUT bError INT)`

```
twEventIz = RMRoot.ObjectHead_twEventIz of the row                              -- 32-35
UPDATE RMRoot SET ObjectHead_twEventIz = ObjectHead_twEventIz + 1 for the row   -- 39-41
bError = IF (ROW_COUNT () = 1, 0, 1)                                            -- 43
```

The value returned is the counter BEFORE the increment; it is the `twEventIz` of the event.

### 4.2 `call_RMRoot_Event_Name.sql`

Signature (25-30): `(IN twRMRootIx BIGINT, IN Name_wsRMRootId VARCHAR (48), OUT bError INT)`

```
CALL call_RMRoot_Event (twRMRootIx, twEventIz, bError)                          -- 38
if bError = 0:
    UPDATE RMRoot SET Name_wsRMRootId = <parameter> for the row                 -- 41-43
    bError = IF (ROW_COUNT () = 1, 0, 1)                                        -- 45   (see "row count" below)
    if bError = 0:
        append to Event: ('NAME', 70, twRMRootIx, 0, 0, 16, twEventIz,
                          Format_Change (Format_Name (Name_wsRMRootId)), '{ }', '{ }')   -- 49-64
        bError = IF (ROW_COUNT () = 1, 0, 1)                                    -- 66
```

Event: sType `NAME`, Self (70, root), Child (0, 0), wFlags 16, sJSON_Object `{ "wsName": <S(name)> }`,
sJSON_Child `{ }`, sJSON_Change `{ }`.

**Row count of an UPDATE.** `ROW_COUNT ()` after an `UPDATE` is the number of rows *changed* unless the client
connected with `CLIENT_FOUND_ROWS`, in which case it is the number of rows *matched*. The stock service connects
with the `mysql2` driver's defaults (`npm_mvsql/package/package.json`; no `flags` in
`SVC/config/MySQL/settings.json.sample` 39-51), which include that flag (inferred; `mysql2` is not in the tree),
and the SQL Server twin tests `@@ROWCOUNT`, which counts matched rows. **Specify and implement: an update that
matches its one row succeeds, also when the new value equals the old one.** On a connection without the flag,
setting a value to itself would instead answer `-1 'Failed to update …'`.

### 4.3 `call_RMRoot_Event_Owner.sql`

"The owner is not sent to the client, so a change of owner queues no event." (25)
Signature (26-31): `(IN twRMRootIx BIGINT, IN Owner_twRPersonaIx BIGINT, OUT bError INT)`

```
UPDATE RMRoot SET Owner_twRPersonaIx = <parameter> for the row                  -- 33-35
bError = IF (ROW_COUNT () = 1, 0, 1)                                            -- 37
```

It does **not** call `call_RMRoot_Event`: the root's twEventIz does not move and no event is appended.

### 4.4 `call_RMRoot_Log.sql`

Signature (25-32): `(IN bOp TINYINT UNSIGNED, IN sIPAddress VARCHAR (16), IN twRPersonaIx BIGINT, IN twRMRootIx BIGINT, OUT bError INT)`.
`INSERT INTO RMRootLog (bOp, dwIPAddress, twRPersonaIx, twRMRootIx) VALUES (bOp, IPstob (sIPAddress), …)` (34-38);
`bError = IF (ROW_COUNT () = 1, 0, 1)` (40).

### 4.5 `call_RMRoot_Select.sql` (and its twins for the other classes)

Signature (25-28): `(IN nResultSet INT)`

```
SELECT Json_RMRoot (x.ObjectHead_Self_twObjectIx, IF (nResultSet = 0, 32, 16)) AS `Object`
  FROM Results AS x WHERE x.nResultSet = nResultSet                             -- 33-35
```

One result set, one column named `Object`, one row per entry of the per-call list `Results`
(`nResultSet INT, ObjectHead_Self_twObjectIx BIGINT`, e.g. `get_RMRoot.sql` 46-50) with that set number.
`call_RMCObject_Select` (`Procedures/RMCObject/call_RMCObject_Select.sql` 33-35),
`call_RMTObject_Select` (`Procedures/RMTObject/call_RMTObject_Select.sql` 33-35) and
`call_RMPObject_Select` (`Procedures/RMPObject/call_RMPObject_Select.sql` 33-35) are the same with
`Json_RMCObject`, `Json_RMTObject`, `Json_RMPObject`. No ORDER BY: rows come in the order they were put in
`Results` (inferred). A set with no entries is a result set with zero rows — it is still present in `aResultSet`
as `[]`.

### 4.6 `call_RMRoot_Validate.sql`

Signature (25-32): `(IN twRPersonaIx BIGINT, IN twRMRootIx BIGINT, OUT ObjectHead_Parent_wClass SMALLINT, OUT ObjectHead_Parent_twObjectIx BIGINT, INOUT nError INT)`

```
bAdmin = 1 if a row of Admin has this twRPersonaIx, else 0                      -- 34-40
read the root's (Parent_wClass, Parent_twObjectIx) ; nCount = 1 if the row exists else 0   -- 42-47
chain:
    twRPersonaIx <= 0  -> ERR(1, 'twRPersonaIx is invalid')                     -- 49-51
    twRMRootIx   <= 0  -> ERR(2, 'twRMRootIx is invalid')                       -- 52-54
    nCount <> 1        -> ERR(3, 'twRMRootIx is unknown')                       -- 55-57
    bAdmin = 0         -> ERR(4, 'Invalid rights')                              -- 58-60
```

At most one error. (`nCount = ROW_COUNT ()` after `SELECT … INTO`: 1 when a row was found, 0 when not — inferred.)

### 4.7 `call_RMRoot_Validate_Name.sql`

Signature (25-32): `(IN ObjectHead_Parent_wClass SMALLINT, IN ObjectHead_Parent_twObjectIx BIGINT, IN twRMRootIx BIGINT, IN Name_wsRMRootId VARCHAR (48), INOUT nError INT)`.
`Name_wsRMRootId IS NULL -> ERR(21, 'Name_wsRMRootId is NULL')` (34-36). Nothing else: an empty name and a
duplicate name are accepted.

### 4.8 `call_RMRoot_Validate_Owner.sql`

Signature (25-32): as 4.7 with `IN Owner_twRPersonaIx BIGINT`. Chain (34-40):

```
Owner_twRPersonaIx IS NULL                                   -> ERR(21, 'Owner_twRPersonaIx is NULL')
Owner_twRPersonaIx NOT BETWEEN 1 AND 0x0000FFFFFFFFFFFC      -> ERR(21, 'Owner_twRPersonaIx is invalid')
```

`0x0000FFFFFFFFFFFC` = 281474976710652. The owner is not looked up anywhere.

---------------------------------------------------------------------------------------------------------------

## 5. Shared pieces of the open and close actions (other classes' procedures the root calls)

### 5.1 Validators of a new celestial object

`call_RMCObject_Validate_Name`, `_Type`, `_Owner`, `_Resource`, `_Transform`, `_Orbit_Spin`, `_Bound`,
`_Properties`, `_Placement`: `celestial.md` §3.2. With a root as parent, `_Type` applies no parent rule.

### 5.2 Validators of a new terrestrial object (`DB/Procedures/RMTObject/`)

All take `(ObjectHead_Parent_wClass, ObjectHead_Parent_twObjectIx, twRMTObjectIx, …, INOUT nError)`; the root passes
`(70, twRMRootIx, 0, …)`.

- `call_RMTObject_Validate_Name.sql` (34-36): `Name_wsRMTObjectId IS NULL -> ERR(21, 'Name_wsRMTObjectId is NULL')`.
- `call_RMTObject_Validate_Type.sql` (25-103), accumulate between the four groups, chain inside each:
  ```
  Type_bType IS NULL                 -> ERR(21, 'Type_bType is NULL')                        -- 71-73
  Type_bSubtype IS NULL              -> ERR(21, 'Type_bSubtype is NULL')                     -- 77-79
    else if twRMTObjectIx > 0 and (Type_bSubtype = 255) <> (stored subtype = 255)
                                     -> ERR(21, 'Type_bSubtype can't change to or from 255') -- 80-82 (never for a new object)
  Type_bFiction IS NULL              -> ERR(21, 'Type_bFiction is NULL')                     -- 85-87
    else if not 0..1                 -> ERR(21, 'Type_bFiction is invalid')                  -- 88-90
  parent class 71 and the parent's Type_bType <> 20
                                     -> ERR(21, 'Parent's Type_bType must be equal to SURFACE when its parent's class is RMCOBJECT')   -- 93-95
    else if parent class 72 and Type_bType < parent's Type_bType
                                     -> ERR(21, 'Type_bType must be greater than or equal to its parent's Type_bType')                 -- 96-98
    else if parent class 72 and Type_bType = parent's Type_bType and Type_bSubtype <= parent's Type_bSubtype
                                     -> ERR(21, 'Type_bSubtype must be greater than its parent's Type_bType')                          -- 99-101
  ```
  (The apostrophes are plain `'`; the source writes them `''` or `\'`.) With a root as parent (class 70) the last
  group does nothing. The type number is not range-checked.
- `call_RMTObject_Validate_Owner.sql`, `_Resource.sql`, `_Bound.sql`: identical to the celestial ones apart from
  the parameter name (diffed): `celestial.md` §3.2.
- `call_RMTObject_Validate_Properties.sql` (37-67), accumulate, for each of `Properties_bLockToGround`,
  `Properties_bYouth`, `Properties_bAdult`, `Properties_bAvatar` in that order:
  `IS NULL -> ERR(21, '<name> is NULL')`, else `NOT BETWEEN 0 AND 1 -> ERR(21, '<name> is invalid')`.
- `call_RMTObject_Validate_Coord_Nul.sql` (43-84): for each of `Transform_Position_dX`, `_dY`, `_dZ`,
  `Transform_Rotation_dX`, `_dY`, `_dZ`, `_dW`, `Transform_Scale_dX`, `_dY`, `_dZ` in that order:
  `IS NULL OR x <> x -> ERR(21, '<full name> is NULL or NaN')`. Accumulate.
- `call_RMTObject_Validate_Coord_Car.sql` (36-49), parameters named `dX, dY, dZ`:
  `ERR(21, 'dX is NULL or NaN')`, `ERR(21, 'dY is NULL or NaN')`, `ERR(21, 'dZ is NULL or NaN')`. Accumulate.
- `call_RMTObject_Validate_Coord_Cyl.sql` (36-55), parameters `dTheta, dY, dRadius`:
  `ERR(21, 'dTheta is NULL or NaN')` else `dTheta NOT BETWEEN -180 AND 180 -> ERR(21, 'dTheta is invalid')`;
  `ERR(21, 'dY is NULL or NaN')`; `ERR(21, 'dRadius is NULL or NaN')` else `dRadius = 0 -> ERR(21, 'dRadius is invalid')`.
- `call_RMTObject_Validate_Coord_Geo.sql` (36-58), parameters `dLatitude, dLongitude, dRadius`:
  `ERR(21, 'dLatitude is NULL or NaN')` else `NOT BETWEEN -180 AND 180 -> ERR(21, 'dLatitude is invalid')`
  (the latitude range is ±180, as written);
  `ERR(21, 'dLongitude is NULL or NaN')` else `NOT BETWEEN -180 AND 180 -> ERR(21, 'dLongitude is invalid')`;
  `ERR(21, 'dRadius is NULL or NaN')` else `dRadius = 0 -> ERR(21, 'dRadius is invalid')`.

A NaN can never arrive (a MySQL DOUBLE cannot hold one, and `Compose` refuses it), so each "or NaN" test is in
effect "is NULL".

### 5.3 Validators of a new physical object (`DB/Procedures/RMPObject/`)

- `call_RMPObject_Validate_Name.sql` (34-36): `ERR(21, 'Name_wsRMPObjectId is NULL')`.
- `call_RMPObject_Validate_Type.sql` (25-114): the three groups of §5.2 (`Type_bType`, `Type_bSubtype`,
  `Type_bFiction`, same messages, lines 72-92), then
  `Type_bMovable IS NULL -> ERR(21, 'Type_bMovable is NULL')` else `not 0..1 -> ERR(21, 'Type_bMovable is invalid')` (94-100),
  then `parent class 72 and the parent's Type_bType <> 11 -> ERR(21, 'Parent's Type_bType must be equal to PARCEL when its parent's class is RMTOBJECT')` (102-104).
  The two further parent rules are commented out (105-112). With a root as parent nothing applies.
- `call_RMPObject_Validate_Owner.sql`, `_Resource.sql`, `_Transform.sql`, `_Bound.sql`: identical to the celestial
  ones apart from the parameter name (diffed): `celestial.md` §3.2.

### 5.4 Deleting a subtree

Three per-call lists `CObject`, `TObject`, `PObject` (each one column `ObjectHead_Self_twObjectIx BIGINT NOT NULL`)
are created by the close-event procedure that needs them.

`Procedures/RMCObject/call_RMCObject_Delete_Descendants.sql` — `(IN twRMCObjectIx BIGINT, OUT bError INT)`:

```
if twRMCObjectIx IS NULL:  (36-59; never called this way; it reads a list `Root` that nothing creates)
else:                                                                           -- 60-83
    CObject += the RMCObject row with Self class 71 and this index, and, recursively, every RMCObject whose
               parent class is 71 and whose parent index is in the set          -- 61-78
    nCount = 1
DELETE the RMCObject rows listed in CObject                                     -- 87-89
bError = IF (rows deleted >= nCount, 0, 1)                                      -- 91
```

So an index that names no celestial object gives `bError = 1`.

`Procedures/RMTObject/call_RMTObject_Delete_Descendants.sql` — `(IN twRMTObjectIx BIGINT, OUT bError INT)`:

```
if twRMTObjectIx IS NULL:                                                       -- 36-59
    TObject += every RMTObject whose parent class is 71 and parent index is in CObject, and recursively every
               RMTObject whose parent class is 72 and parent index is in the set ; nCount = 0
else:                                                                           -- 60-83
    TObject += the RMTObject row with this index and recursively its class-72 descendants ; nCount = 1
DELETE RMTMatrix rows with bnMatrix = +ix or -ix for ix in TObject ; bError = IF (rows >= nCount, 0, 1)   -- 87-92
if bError = 0: DELETE RMTSubsurface rows for TObject ; same test                -- 96-100
if bError = 0: DELETE the RMTObject rows of TObject ; same test                 -- 104-108
```

`Procedures/RMPObject/call_RMPObject_Delete_Descendants.sql` — `(IN twRMPObjectIx BIGINT, OUT bError INT)`:

```
if twRMPObjectIx IS NULL:                                                       -- 36-59
    PObject += every RMPObject whose parent class is 72 and parent index is in TObject, and recursively every
               RMPObject whose parent class is 73 and parent index is in the set ; nCount = 0
else:                                                                           -- 60-83
    PObject += the RMPObject row with this index and recursively its class-73 descendants ; nCount = 1
DELETE the RMPObject rows of PObject ; bError = IF (rows >= nCount, 0, 1)       -- 87-91
```

No log rows and no events are written for the descendants. Nothing else is deleted (no log table is cleaned).

### 5.5 The matrix of a new terrestrial object and its stored transform

Observable from this file's actions only through the transform that `get_RMRoot_Update` (result set 2) and
`get_RMCObject*` (children of a surface) later show. All arithmetic is IEEE double in the order written.

**Step 1 — the object's matrix `M`** (row `+ix` of RMTMatrix; rows written row-major `d<row><column>`):

- `bCoord = 0` (Nul), `Procedures/RMTMatrix/call_RMTMatrix_Nul.sql` 46-69: RMTSubsurface `(ix, 0, 0, 0, 0)`;
  `M` = identity, then (only if the parent is class 72 — never here) left-multiplied by the parent's matrix (54-57),
  then `x Translate x Rotate x Scale` (59-63). With `t` = the position, `q = (qx, qy, qz, qw)` the rotation,
  `s` the scale, and (`call_RMTMatrix_Rotate.sql` 34-46)
  ```
  r00 = 1 - 2*qy*qy - 2*qz*qz    r01 = 2*qx*qy - 2*qz*qw        r02 = 2*qx*qz + 2*qy*qw
  r10 = 2*qx*qy + 2*qz*qw        r11 = 1 - 2*qx*qx - 2*qz*qz    r12 = 2*qy*qz - 2*qx*qw
  r20 = 2*qx*qz - 2*qy*qw        r21 = 2*qy*qz + 2*qx*qw        r22 = 1 - 2*qx*qx - 2*qy*qy
  ```
  (each evaluated left to right: `((1 - ((2*qy)*qy)) - ((2*qz)*qz))`), the result is
  `M[i][j] = r_ij * s_j` for `j = 0..2`, `M[i][3] = t_i`, last row `0 0 0 1`
  (`call_RMTMatrix_Translate.sql` 53-74, `call_RMTMatrix_Rotate.sql` 61-93, `call_RMTMatrix_Scale.sql` 53-74;
  the sums they form add only exact zeros to these products).
- `bCoord = 1` (Car), `call_RMTMatrix_Car.sql` 36-54: RMTSubsurface `(ix, 1, dA, dB, dC)`;
  `M = [1 0 0 dA; 0 1 0 dB; 0 0 1 dC; 0 0 0 1]`.
- `bCoord = 2` (Cyl), `call_RMTMatrix_Cyl.sql` 42-88: RMTSubsurface `(ix, 2, dA, dB, dC)`;
  `the = RADIANS (dA)`, `c = COS (the)`, `s = SIN (the)`, `rad = dC`, `oi = 1`; if `rad < 0`: `rad = -rad`, `oi = -1`;
  `M = [oi*-s  0  oi*c  rad*c ;  oi*c  0  oi*s  rad*s ;  0  1  0  dB ;  0 0 0 1]`.
- `bCoord = 3` (Geo), `call_RMTMatrix_Geo.sql` 40-90: RMTSubsurface `(ix, 3, dA, dB, dC)`;
  `lat = RADIANS (dA)`, `lon = RADIANS (dB)`, `cLat, sLat, cLon, sLon`, `rad`/`oi` as for Cyl;
  `M = [oi*-sLon  -sLat*cLon  oi*cLat*cLon  rad*cLat*cLon ;  oi*cLon  -sLat*sLon  oi*cLat*sLon  rad*cLat*sLon ;  0  cLat  oi*sLat  rad*sLat ;  0 0 0 1]`.

Each then inserts row `-ix` as the identity and calls `call_RMTMatrix_Inverse (ix, nResult)`
(`call_RMTMatrix_Inverse.sql` 42-98), which overwrites row `-ix` with the inverse of `M` by cofactors when the
determinant is not 0 and otherwise leaves it the identity. Its `nResult` is ignored by the caller. The inverse is
not read by anything in this file's scope (it is read when a terrestrial child is opened under this object).

**Step 2 — `call_RMTMatrix_Relative (parent class, parent index, ix)`**, `call_RMTMatrix_Relative.sql` 47-184,
rewrites the new row's ten transform columns from the matrix. For a parent of class 72 it first multiplies by the
parent's inverse (47-78); for a root or a celestial parent (this file, and `celestial.md`) it copies `M` (79-108).

INTENDED (evidence §9 B4): `d = M`. Then

```
dTX = d03 ; dTY = d13 ; dTZ = d23                                              -- 113-115
dTrace = d00 + d11 + d22                                                        -- 121
if dTrace > 0:                  dS = 1 / (SQRT (dTrace + 1) * 2)                -- 123-130
    dRX = (d21 - d12) * dS ; dRY = (d02 - d20) * dS ; dRZ = (d10 - d01) * dS ; dRW = 1 / (dS * 4)
elif d00 > d11 and d00 > d22:   dS = 2 * SQRT (1 + d00 - d11 - d22)             -- 131-138
    dRX = dS / 4 ; dRY = (d01 + d10) / dS ; dRZ = (d02 + d20) / dS ; dRW = (d21 - d12) / dS
elif d11 > d22:                 dS = 2 * SQRT (1 + d11 - d00 - d22)             -- 139-146
    dRX = (d01 + d10) / dS ; dRY = dS / 4 ; dRZ = (d12 + d21) / dS ; dRW = (d02 - d20) / dS
else:                           dS = 2 * SQRT (1 + d22 - d00 - d11)             -- 147-153
    dRX = (d02 + d20) / dS ; dRY = (d12 + d21) / dS ; dRZ = dS / 4 ; dRW = (d10 - d01) / dS
dN = SQRT (dRX*dRX + dRY*dRY + dRZ*dRZ + dRW*dRW) ; divide dRX, dRY, dRZ, dRW by dN     -- 156-161
dSX = SQRT (d00*d00 + d10*d10 + d20*d20)                                        -- 167
dSY = SQRT (d01*d01 + d11*d11 + d21*d21)                                        -- 168
dSZ = SQRT (d02*d02 + d12*d12 + d22*d22)                                        -- 169
UPDATE RMTObject SET Transform_Position = (dTX, dTY, dTZ), Transform_Rotation = (dRX, dRY, dRZ, dRW),
                     Transform_Scale = (dSX, dSY, dSZ) for the row              -- 173-184
```

The rotation is extracted from `M` with its scale still in it, and the scale comes back as column lengths, so the
stored transform is not in general the one the caller sent (a negative scale comes back positive; a non-uniform
scale bends the quaternion).

LITERAL: in the copy branch the SELECT list reads `mr.d23, mr.d22` where the INTO list reads `d22, d23`
(94-95, 104), so `d22` gets `M.d23` and `d23` gets `M.d22`. Everything after uses the swapped pair:
`dTZ = M.d22`, the trace and the three `d22` branch tests use `M.d23`, `dSZ = SQRT (M.d02² + M.d12² + M.d23²)`.

In both, a division by zero or a square root of a negative yields NULL and the UPDATE of a NOT NULL column then
fails with an SQL error under strict mode (inferred): answer -1.

The open event (`RMTOBJECT_OPEN`) is built BEFORE these two steps (`set_RMRoot_RMTObject_Open.sql` 137 then
140-154), from the row as inserted: its child text carries the transform the caller sent, not the rewritten one.
The SQL Server twin has the same order (`SS/Procedures/RMRoot/set_RMRoot_RMTObject_Open.sql` 115-127).

---------------------------------------------------------------------------------------------------------------

## 6. The ten root actions

Shape shared by the eight `set_*` procedures (shown once; `set_RMRoot_Name.sql` 36-120):

```
nError = 0 ; bCommit = 0
create the per-call lists Error and Event
twRPersonaIx = IFNULL (twRPersonaIx, 0) ; twRMRootIx = IFNULL (twRMRootIx, 0)
START TRANSACTION
CALL call_RMRoot_Validate (…)                       -- §4.6: at most one of errors 1-4
if nError = 0: <the action's own checks>
if nError = 0: <the action's Event procedure> ; if it reports no error: bCommit = 1 ; else ERR(-1, '<its message>')
if bCommit = 1:
    bCommit = 0
    CALL call_RMRoot_Log (<bOp>, sIPAddress, twRPersonaIx, twRMRootIx, bError)
    if bError = 0:
        CALL call_Event_Push (bError)
        if bError = 0: bCommit = 1
        else:          ERR(-9, 'Failed to push events')
    else:              ERR(-8, 'Failed to log action')
if bCommit = 0: SELECT dwError, sError FROM Error ; ROLLBACK
else:           COMMIT
drop Error and Event
nResult = bCommit - 1 - nError
```

Result shape of every `set_*`:

- success: `nResult = 0`; result sets: none, except the open actions, which return one result set of one row
  with the new index (column name given per action);
- failure: `nResult = -1 - (number of error rows)`, so `-2` for one error, `-3` for two, and so on; exactly one
  result set, the error rows `{ dwError, sError }` in the order they were appended;
- an open action that fails after its index row was selected (log or push failure) returns that index row FIRST
  and the error rows second, although everything was rolled back.

Transaction: everything between `START TRANSACTION` and the end — the twEventIz increment, the row inserted,
changed or deleted, the log row, the queued events — is committed together or rolled back together. A failed
call leaves no trace. (An auto-increment index consumed by a rolled-back insert is not reused — inferred.)

### 6.R1 REST `update` — `get_RMRoot.sql`

Signature (25-30): `(IN sIPAddress VARCHAR (16), IN twRMRootIx BIGINT, OUT nResult BIGINT)`. No persona, no rights.

```
bError = 0 ; bCommit = 0                                                        -- 34-35
Results += (0, ix) for the RMRoot row with this index                           -- 56-60
Results += (1, ix) for every RMCObject with parent class 70 and this parent index   -- 62-67 (no ORDER BY)
CALL call_RMRoot_Select (0) ; CALL call_RMCObject_Select (1)                    -- 69-70
bCommit = 1 ; nResult = bCommit - bError - 1                                    -- 72, 78
```

- No check at all: no error can be reported and `nResult` is always `0`.
- Result sets, always two: [0] the root text with `wFlags` 32 (zero rows if there is no such root);
  [1] one row per celestial child with `wFlags` 16 (`celestial.md` §2.5 for the text). Order of the children:
  not stated by the source; ascending index in practice (inferred). Terrestrial and physical children of the root
  are NOT returned here (compare 6.1).
- No transaction, no writes.

### 6.1 `RMRoot:update` (and `subscribe` with class 70) — `get_RMRoot_Update.sql`

Signature (25-31): `(IN sIPAddress VARCHAR (16), IN twRPersonaIx BIGINT, IN twRMRootIx BIGINT, OUT nResult BIGINT)`

```
twRPersonaIx = IFNULL (twRPersonaIx, 0) ; twRMRootIx = IFNULL (twRMRootIx, 0)   -- 51-52
accumulate:
    twRPersonaIx < 0   -> ERR(1, 'Session is invalid')                          -- 54-57
    twRMRootIx  <= 0   -> ERR(2, 'Root is invalid')                             -- 59-62
if nError = 0:
    Results += (0, ix) for the RMRoot row                                       -- 66-70
    if exactly one row was added:                                               -- 72
        Results += (1, child) for the root's RMCObject children, ascending index     -- 74-81
        Results += (2, child) for the root's RMTObject children, ascending index     -- 83-90
        Results += (3, child) for the root's RMPObject children, ascending index     -- 92-99
        CALL call_RMRoot_Select (0) ; call_RMCObject_Select (1) ; call_RMTObject_Select (2) ; call_RMPObject_Select (3)   -- 101-104
        bCommit = 1
    else: ERR(3, 'Root does not exist')                                         -- 108
if bCommit = 0: SELECT dwError, sError FROM Error                               -- 112-115
nResult = bCommit - 1 - nError                                                  -- 120
```

- A persona of 0 (not logged in) is accepted: reading needs no rights. Only a negative one is refused.
- "Child" = a row whose parent class equals the root's Self class (70) and whose parent index is the root's.
- Success: `nResult = 0`, four result sets, each column `Object`: [0] the root, `wFlags` 32, one row;
  [1] celestial children; [2] terrestrial children; [3] physical children — each child with `wFlags` 16, in
  ascending index; an empty set is `[]`.
- Failure: one result set of error rows; `nResult` = `-2` (one error) or `-3` (errors 1 and 2 together).
- No transaction, no writes.

### 6.2 `RMRoot:name` — `set_RMRoot_Name.sql`

Signature (25-32): `(IN sIPAddress VARCHAR (16), IN twRPersonaIx BIGINT, IN twRMRootIx BIGINT, IN Name_wsRMRootId VARCHAR (48), OUT nResult INT)`.
`bOp` 1 (34).

1. `call_RMRoot_Validate` (72).
2. if no error: `call_RMRoot_Validate_Name` (75): `ERR(21, 'Name_wsRMRootId is NULL')`.
3. if no error: `call_RMRoot_Event_Name` (80); on failure `ERR(-1, 'Failed to update RMRoot')` (85).
4. log (93), push (96): `ERR(-8, 'Failed to log action')` (104), `ERR(-9, 'Failed to push events')` (101).

Writes on success, in order: root twEventIz + 1; root name; one RMRootLog row; one RMEvent row
`NAME` (§4.2). No result set, `nResult = 0`.

### 6.3 `RMRoot:owner` — `set_RMRoot_Owner.sql`

Signature (25-32): `(…, IN twRMRootIx BIGINT, IN Owner_twRPersonaIx BIGINT, OUT nResult INT)`. `bOp` 3 (34).

1. `call_RMRoot_Validate` (72).
2. if no error: `call_RMRoot_Validate_Owner` (75): §4.8.
3. if no error: `call_RMRoot_Event_Owner` (80).

INTENDED (§9 B1, B2; vendor: `Docs/Event-System.md` 97, `Docs/RMRoot-Call.md` 54): the owner column is set; one RMRootLog row; **no event, the root's twEventIz unchanged**;
no result set; `nResult = 0`. If the update cannot find its row: `ERR(-1, 'Failed to update RMRoot')`.

LITERAL: line 81 reads `IF bError > 0` where every sibling reads `= 0`, so a successful update takes the ELSE
branch: `ERR(-1, 'Failed to update RMRoot')` (85), ROLLBACK, `nResult = -2`, result set
`[ { dwError: -1, sError: 'Failed to update RMRoot' } ]`. Every valid call fails this way.

### 6.4 `RMRoot:rmcobject_open` — `set_RMRoot_RMCObject_Open.sql`

Signature (25-61), in order after `sIPAddress VARCHAR (16)`, `twRPersonaIx BIGINT`:
`twRMRootIx BIGINT`, `Name_wsRMCObjectId VARCHAR (48)`, `Type_bType TINYINT UNSIGNED`, `Type_bSubtype TINYINT UNSIGNED`,
`Type_bFiction TINYINT UNSIGNED`, `Owner_twRPersonaIx BIGINT`, `Resource_qwResource BIGINT`,
`Resource_sName VARCHAR (48)`, `Resource_sReference VARCHAR (128)`, `Transform_Position_dX, _dY, _dZ DOUBLE`,
`Transform_Rotation_dX, _dY, _dZ, _dW DOUBLE`, `Transform_Scale_dX, _dY, _dZ DOUBLE`,
`Orbit_Spin_dttxPeriod BIGINT`, `Orbit_Spin_dttxOrigin BIGINT`, `Orbit_Spin_dA DOUBLE`, `Orbit_Spin_dB DOUBLE`,
`Bound_dX, _dY, _dZ DOUBLE`, `Properties_fMass, _fGravity, _fColor, _fBrightness, _fReflectivity FLOAT`,
`OUT nResult INT`. `bOp` 12 (64).

1. `call_RMRoot_Validate` (104).
2. if no error, ALL of these run, each appending its own errors (107-115), each called with
   `(70, twRMRootIx, 0, …)`: `call_RMCObject_Validate_Name`, `_Type`, `_Owner`, `_Resource`, `_Transform`,
   `_Orbit_Spin`, `_Bound`, `_Properties`, then `call_RMCObject_Validate_Placement (Type_bType, Type_bSubtype,
   Transform_Position_dX, _dY, _dZ, Orbit_Spin_dttxPeriod, Orbit_Spin_dA, Orbit_Spin_dB, Properties_fBrightness,
   Properties_fReflectivity, nError)`, which checks only when nothing before it failed. Texts: `celestial.md` §3.2.
3. if no error: `call_RMRoot_Event_RMCObject_Open` (120), below. On success
   `SELECT twRMCObjectIx_Open AS twRMCObjectIx` (123) — the result set — else `ERR(-1, 'Failed to insert RMCObject')` (127).
4. log, push.

`call_RMRoot_Event_RMCObject_Open.sql` (25-101; the 31 attribute parameters, then `OUT twRMCObjectIx BIGINT, OUT bError INT`):

```
CALL call_RMRoot_Event (twRMRootIx, twEventIz, bError)                          -- 68
if bError = 0:
    INSERT RMCObject (Parent_wClass = 70, Parent_twObjectIx = twRMRootIx, Self_wClass = 71, twEventIz = 0,
                      wFlags = 32, and the 29 attribute columns from the parameters)        -- 71-73
    bError = IF (ROW_COUNT () = 1, 0, 1)                                        -- 75
    if bError = 0:
        twRMCObjectIx = LAST_INSERT_ID ()                                       -- 79
        append to Event: ('RMCOBJECT_OPEN', 70, twRMRootIx, 71, twRMCObjectIx, 1, twEventIz,
                          '{ }', Format_Change (Format_RMCObject (twRMCObjectIx)), '{ }')   -- 81-96
        bError = IF (ROW_COUNT () = 1, 0, 1)                                    -- 98
```

Success: `nResult = 0`, `aResultSet = [ [ { twRMCObjectIx: <new index> } ] ]`. Writes in order: root twEventIz + 1;
the new RMCObject row (its own twEventIz 0, wFlags 32); one RMRootLog row; one RMEvent row: sType
`RMCOBJECT_OPEN`, Self (70, root), Child (71, new), wFlags 1, twEventIz = the root's counter before the
increment, sJSON_Object `{ }`, sJSON_Child = the new object's fields without head and without `nChildren`
(`celestial.md` §2.5), sJSON_Change `{ }`.

### 6.5 `RMRoot:rmcobject_close` — `set_RMRoot_RMCObject_Close.sql`

Signature (25-33): `(…, IN twRMRootIx BIGINT, IN twRMCObjectIx_Close BIGINT, IN bDeleteAll TINYINT UNSIGNED, OUT nResult INT)`.
`bOp` 14 (36). `twRMCObjectIx_Close` and `bDeleteAll` default to 0 when NULL (73-74).

1. `call_RMRoot_Validate` (78).
2. if no error (79-99):
   ```
   nCount = (RMCObject rows with parent class 71 and parent index = twRMCObjectIx_Close)
          + (RMTObject rows with parent class 71 and parent index = twRMCObjectIx_Close)        -- 81-91
   chain:
       twRMCObjectIx_Close <= 0        -> ERR(5, 'twRMCObjectIx_Close is invalid')               -- 93-95
       bDeleteAll = 0 AND nCount > 0   -> ERR(6, 'twRMCObjectIx_Close is not empty')             -- 96-98
   ```
3. if no error: `call_RMRoot_Event_RMCObject_Close` (104); on failure `ERR(-1, 'Failed to delete RMCObject')` (109).
4. log, push.

`call_RMRoot_Event_RMCObject_Close.sql` (25-98):

```
create the lists CObject, TObject, PObject                                      -- 39-54
CALL call_RMRoot_Event (twRMRootIx, twEventIz, bError)                          -- 56
if bError = 0: CALL call_RMCObject_Delete_Descendants (twRMCObjectIx_Close, bError)     -- 60
if bError = 0: CALL call_RMTObject_Delete_Descendants (NULL, bError)                    -- 65
if bError = 0: CALL call_RMPObject_Delete_Descendants (NULL, bError)                    -- 70
if bError = 0: append to Event: ('RMCOBJECT_CLOSE', 70, twRMRootIx, 71, twRMCObjectIx_Close, 2, twEventIz,
                                 '{ }', '{ }', '{ }') ; bError = IF (ROW_COUNT () = 1, 0, 1)   -- 75-92
```

What is deleted (§5.4): the celestial object and all celestial descendants; every terrestrial object under any of
them, with descendants, matrices and subsurfaces; every physical object under any of those, with descendants.

**Not checked**: that the object exists (a missing one fails at the delete: `-1 'Failed to delete RMCObject'`),
and that it is a child of this root — any celestial object anywhere can be closed through any root the caller may
edit; the event still names this root as Self.

Success: no result set, `nResult = 0`; root twEventIz + 1; one RMRootLog row; one event `RMCOBJECT_CLOSE` with
Child (71, closed index), wFlags 2, all three texts `{ }`.

### 6.6 `RMRoot:rmtobject_open` — `set_RMRoot_RMTObject_Open.sql`

Signature (25-61), after `sIPAddress`, `twRPersonaIx`: `twRMRootIx BIGINT`, `Name_wsRMTObjectId VARCHAR (48)`,
`Type_bType`, `Type_bSubtype`, `Type_bFiction` (TINYINT UNSIGNED), `Owner_twRPersonaIx BIGINT`,
`Resource_qwResource BIGINT`, `Resource_sName VARCHAR (48)`, `Resource_sReference VARCHAR (128)`,
`Transform_Position_dX, _dY, _dZ`, `Transform_Rotation_dX, _dY, _dZ, _dW`, `Transform_Scale_dX, _dY, _dZ`,
`Bound_dX, _dY, _dZ` (DOUBLE), `Properties_bLockToGround`, `Properties_bYouth`, `Properties_bAdult`,
`Properties_bAvatar` (TINYINT UNSIGNED), `bCoord TINYINT UNSIGNED`, `dA DOUBLE`, `dB DOUBLE`, `dC DOUBLE`,
`OUT nResult INT`. `bOp` 13 (63). `RMTMATRIX_COORD_NUL = 0, _CAR = 1, _CYL = 2, _GEO = 3` (64-67).

1. `call_RMRoot_Validate` (107).
2. if no error, all run and accumulate (110-132), each with `(70, twRMRootIx, 0, …)`:
   `call_RMTObject_Validate_Name`, `_Type`, `_Owner`, `_Resource`, (`_Transform` is commented out, 114), `_Bound`,
   `_Properties` (§5.2), then by `bCoord`:
   `0 -> call_RMTObject_Validate_Coord_Nul (the ten transform values)`;
   `1 -> _Coord_Car (dA, dB, dC)`; `2 -> _Coord_Cyl (dA, dB, dC)`; `3 -> _Coord_Geo (dA, dB, dC)`;
   anything else, NULL included `-> ERR(99, 'bCoord is invalid')` (131).
   For `bCoord` 1, 2, 3 the ten transform values are therefore not validated; a NULL among them is an SQL error at
   the insert (answer -1).
3. if no error: `call_RMRoot_Event_RMTObject_Open` (137). On success: the matrix of §5.5 step 1 for `bCoord`
   (140-152), `call_RMTMatrix_Relative (70, twRMRootIx, new)` (154), then `SELECT twRMTObjectIx_Open AS twRMTObjectIx`
   (156). On failure `ERR(-1, 'Failed to insert RMTObject')` (160).
4. log, push.

`call_RMRoot_Event_RMTObject_Open.sql` (25-96): `call_RMRoot_Event` (63); INSERT RMTObject with parent (70, root),
Self class 72, twEventIz 0, wFlags 32 and the 26 attribute parameters (66-68); `LAST_INSERT_ID ()` (74); append
`('RMTOBJECT_OPEN', 70, twRMRootIx, 72, new, 1, twEventIz, '{ }', Format_Change (Format_RMTObject (new)), '{ }')` (76-91).

Success: `nResult = 0`, `aResultSet = [ [ { twRMTObjectIx: <new index> } ] ]`. Writes in order: root twEventIz + 1;
the RMTObject row; the event (child text = the row as inserted); RMTSubsurface row; RMTMatrix rows `+ix` and
`-ix`; the row's transform rewritten (§5.5 step 2); one RMRootLog row; the RMEvent row.

### 6.7 `RMRoot:rmtobject_close` — `set_RMRoot_RMTObject_Close.sql`

Same text as 6.5 with these substitutions (diffed line by line): parameter `twRMTObjectIx_Close`; `bOp` 14 (36);
`nCount` = (RMTObject rows with parent class 72 and that parent index) + (RMPObject rows with parent class 72 and
that parent index) (81-91); `ERR(5, 'twRMTObjectIx_Close is invalid')` (95), `ERR(6, 'twRMTObjectIx_Close is not empty')` (98),
`ERR(-1, 'Failed to delete RMTObject')` (109); event procedure `call_RMRoot_Event_RMTObject_Close`.

`call_RMRoot_Event_RMTObject_Close.sql` (25-86): lists TObject, PObject (39-48); `call_RMRoot_Event` (50);
`call_RMTObject_Delete_Descendants (twRMTObjectIx_Close)` (54); `call_RMPObject_Delete_Descendants (NULL)` (59);
append the event (64-79).

Event: Self (70, root), Child (72, closed), wFlags 2, three texts `{ }`. sType INTENDED `RMTOBJECT_CLOSE`;
LITERAL `RMTOBJECT_Close` (line 66; §9 B3).

Deleted: the terrestrial object, its terrestrial descendants, their matrices and subsurfaces, and every physical
object under any of them with descendants. A terrestrial object with no RMTMatrix row fails the delete
(`nCount = 1`, §5.4) -> `-1 'Failed to delete RMTObject'`. Same missing checks as 6.5.

### 6.8 `RMRoot:rmpobject_open` — `set_RMRoot_RMPObject_Open.sql`

Signature (25-53), after `sIPAddress`, `twRPersonaIx`: `twRMRootIx BIGINT`, `Name_wsRMPObjectId VARCHAR (48)`,
`Type_bType`, `Type_bSubtype`, `Type_bFiction`, `Type_bMovable` (TINYINT UNSIGNED), `Owner_twRPersonaIx BIGINT`,
`Resource_qwResource BIGINT`, `Resource_sName VARCHAR (48)`, `Resource_sReference VARCHAR (128)`,
`Transform_Position_dX, _dY, _dZ`, `Transform_Rotation_dX, _dY, _dZ, _dW`, `Transform_Scale_dX, _dY, _dZ`,
`Bound_dX, _dY, _dZ` (DOUBLE), `OUT nResult INT`. `bOp` 16 (56).

1. `call_RMRoot_Validate` (96).
2. if no error, all run and accumulate (99-104), each with `(70, twRMRootIx, 0, …)`:
   `call_RMPObject_Validate_Name`, `_Type`, `_Owner`, `_Resource`, `_Transform`, `_Bound` (§5.3).
3. if no error: `call_RMRoot_Event_RMPObject_Open (…, twRMPObjectIx_Open, bError, 0)` (109; the last argument is
   `bReparent = 0`). On success `SELECT twRMPObjectIx_Open AS twRMPObjectIx` (112), else
   `ERR(-1, 'Failed to insert RMPObject')` (116).
4. log, push.

`call_RMRoot_Event_RMPObject_Open.sql` (25-97): `call_RMRoot_Event` (61); when `bReparent = 0`: INSERT RMPObject
with parent (70, root), Self class 73, twEventIz 0, wFlags 32 and the 23 attribute parameters (66-68),
`twRMPObjectIx_Open = LAST_INSERT_ID ()` (72); append
`('RMPOBJECT_OPEN', 70, twRMRootIx, 73, new, 1, twEventIz, '{ }', Format_Change (Format_RMPObject (new)), '{ }')` (77-92).
(`bReparent <> 0` skips the insert and announces an existing object; no action in this file passes it.)

Success: `nResult = 0`, `aResultSet = [ [ { twRMPObjectIx: <new index> } ] ]`.

### 6.9 `RMRoot:rmpobject_close` — `set_RMRoot_RMPObject_Close.sql`

Same text as 6.5 with: parameter `twRMPObjectIx_Close`; `bOp` 17 (36); ONE count, RMPObject rows with parent class
73 and that parent index (81-85); `ERR(5, 'twRMPObjectIx_Close is invalid')` (89),
`ERR(6, 'twRMPObjectIx_Close is not empty')` (92), `ERR(-1, 'Failed to delete RMPObject')` (103); event call
`call_RMRoot_Event_RMPObject_Close (twRMRootIx, twRMPObjectIx_Close, bError, 0)` (98).

`call_RMRoot_Event_RMPObject_Close.sql` (25-75): list PObject (40-43); `call_RMRoot_Event` (45); when
`bReparent = 0`: `call_RMPObject_Delete_Descendants (twRMPObjectIx_Close)` (49); append
`('RMPOBJECT_CLOSE', 70, twRMRootIx, 73, closed, 2, twEventIz, '{ }', '{ }', '{ }')` (54-69).

---------------------------------------------------------------------------------------------------------------

## 7. Summary of root events

| action | sType | Self | Child | wFlags | sJSON_Object | sJSON_Child |
|---|---|---|---|---|---|---|
| name | `NAME` | 70, root | 0, 0 | 16 | `{ "wsName": <S> }` | `{ }` |
| owner | none (intended) | | | | | |
| rmcobject_open | `RMCOBJECT_OPEN` | 70, root | 71, new | 1 | `{ }` | celestial fields |
| rmcobject_close | `RMCOBJECT_CLOSE` | 70, root | 71, closed | 2 | `{ }` | `{ }` |
| rmtobject_open | `RMTOBJECT_OPEN` | 70, root | 72, new | 1 | `{ }` | terrestrial fields |
| rmtobject_close | `RMTOBJECT_CLOSE` (literal `RMTOBJECT_Close`) | 70, root | 72, closed | 2 | `{ }` | `{ }` |
| rmpobject_open | `RMPOBJECT_OPEN` | 70, root | 73, new | 1 | `{ }` | physical fields |
| rmpobject_close | `RMPOBJECT_CLOSE` | 70, root | 73, closed | 2 | `{ }` | `{ }` |

`sJSON_Change` is `{ }` in every event. `twEventIz` is the root's counter before this action's increment. Each of
these actions advances the root's counter by exactly 1 (owner: by 0).

---------------------------------------------------------------------------------------------------------------

## 8. Changed since main (against `scratchpad/spec/root.md`)

Actions

- No root action was added or removed, and the nine Socket.IO parameter lists are the same except two renamed
  fields in `RMRoot:rmcobject_open`: `Orbit_Spin_tmPeriod` -> `Orbit_Spin_dttxPeriod`,
  `Orbit_Spin_tmOrigin` -> `Orbit_Spin_dttxOrigin` (`RMRoot.js` 87).
- The REST route `POST /rmroot/update` now has its procedure: `get_RMRoot.sql` is new (the old tree had none).
- `RMRoot:rmcobject_open` runs one more validator, `call_RMCObject_Validate_Placement`.
- `RMRoot:owner` no longer queues an `OWNER` event (and in the literal MySQL code can no longer succeed).

Object text — the whole shape changed

- Old: every attribute was a named sub-object (`pName`, `pType`, `pOwner`, `pResource`, `pTransform`, `pBound`,
  `pProperties`, …) and the head was `"pObjectHead"`, flat (`wClass_Parent`, `twParentIx`, `wClass_Object`,
  `twObjectIx`, `wFlags`, `twEventIz`), followed by the object's own index again (`twRMRootIx`,
  `twRMCObjectIx`, …). New: one flat object whose first member is
  `"ObjectHead": { "Parent": { wClass, twObjectIx }, "Self": { wClass, twObjectIx }, "twEventIz", "wFlags" }`,
  followed by bare members; the repeated index member is gone.
- A root was `{ pObjectHead, twRMRootIx, pName, pOwner }` and is now `{ ObjectHead, wsName }`. The owner is gone
  from every text; `Format_Owner` was dropped.
- The object text is now built by functions (`Json_RMRoot`, `Json_RMCObject`, `Json_RMTObject`, `Json_RMPObject`
  and `Format_RM?Object`); before, each `call_*_Select` and each open event concatenated it inline.
- Names: `wsRMRootId` / `wsRMCObjectId` / `wsRMTObjectId` / `wsRMPObjectId` -> `wsName` for every class
  (one `Format_Name` replaces four).
- Transform: `{ "Position", "Rotation", "Scale" }` -> three members `dp3Position`, `dq4Rotation`, `dd3Scale`.
  Bound: `{ "Max": [...] }` -> `dd3Bound`. Type and terrestrial properties are spread as bare members.
- `nChildren` is still the last member of every object except a root; it is now written with one space after
  the colon (the old text had two).
- Strings are now JSON-escaped (`Format_Json_String` is new); before, they were pasted in raw.
- An attachment point (subtype 255) sends `"sAttachment"` in place of `"Resource"`; `Format_Resource` takes the
  subtype as a new first parameter.

Numbers

- `Format_Double` / `Format_Float` are new algorithms on top of the new `Format_Digits`: shortest digits, no
  trailing zeros (`1.5`, not `1.5000000000000000`; `6.371e+6`, not `6.3710000000000000e+6`).

Events

- The event control block changed from the flat `{ wClass_Object, twObjectIx, wClass_Child, twChildIx, wFlags,
  twEventIz }` to `{ "Self": {…}, "Child": {…}, "wFlags", "twEventIz" }`.
- A change event's `pObject` was `{ "pName": { "wsRMRootId": … } }`; it is now the flat `{ "wsName": … }`
  (`Format_Change` is new). An open event's `pChild` is the flat field list without head and child count.

Data

- Version 3 migration: Y-up to Z-up conversion of stored transforms and matrices, celestial types renumbered,
  terrestrial type 1 renamed `Mantle`, `tm*` time columns renamed `dttx*`. The cylinder and geographic matrices
  are the Z-up ones (§5.5).

---------------------------------------------------------------------------------------------------------------

## 9. Plainly broken (root scope; the celestial ones are in `celestial.md` §6)

We implement the INTENDED column.

| # | where | what literally happens | what was evidently intended | evidence |
|---|---|---|---|---|
| B1 | `set_RMRoot_Owner.sql` 81: `IF bError > 0` | A successful owner update reports `-1 'Failed to update RMRoot'`, rolls back, `nResult = -2`. (A failed update would be treated as success.) | `IF bError = 0`: the update succeeds, is logged, `nResult = 0`. | Every sibling `set_*` reads `= 0` (e.g. `set_RMRoot_Name.sql` 81, `set_RMCObject_Owner.sql` 81); `SS/Procedures/RMRoot/set_RMRoot_Owner.sql` 65 reads `IF @bError = 0`. A mechanical comparison of all such tests in both trees finds this one difference. The vendor documents the action as "Transfers ownership of the root object" (`Docs/RMRoot-Set.md` 44). |
| B2 | `ETL/call_Event_Push.sql` 40: `IF (ROW_COUNT () > 0, 0, 1)`, together with the owner event procedures that queue nothing | Even with B1 repaired, an owner change would fail at the push: `-9 'Failed to push events'`, rollback, `nResult = -2`. | Pushing zero events succeeds. An owner change commits with a log row, no event, twEventIz unchanged. | `SS/Procedures/ETL/call_Event_Push.sql`: `SET @bError = IIF (@@ERROR = 0, 0, 1)` — only an insert error fails. The comment in `call_RMRoot_Event_Owner.sql` 25: "a change of owner queues no event". Settled by the vendor: "The owner is not sent to clients, so a change of owner records no event and does not advance `ObjectHead_twEventIz`" (`Docs/Event-System.md` 97; the same in `Docs/RMRoot-Call.md` 54 and `Docs/Core-Concepts.md` 183 "`_Owner` records no event"). |
| B3 | `call_RMRoot_Event_RMTObject_Close.sql` 66: `'RMTOBJECT_Close'` | The event's sType is mixed case. | `'RMTOBJECT_CLOSE'`. | `SS/Procedures/RMRoot/call_RMRoot_Event_RMTObject_Close.sql` 62; the MySQL siblings `call_RMCObject_Event_RMTObject_Close.sql` 67 and `RMTObject/call_RMTObject_Event_RMTObject_Close.sql` 67. Settled by the vendor: "Inserts a `RMTOBJECT_CLOSE` event with flag `0x02` (CLOSE)" (`Docs/RMRoot-Call.md` 294); `Docs/Event-System.md` 121 lists only `RMTOBJECT_CLOSE`. |
| B4 | `RMTMatrix/call_RMTMatrix_Relative.sql` 94-95 against 104 | For a terrestrial object opened under a root or a celestial object, matrix cells d22 and d23 are swapped before the transform is extracted: stored position Z = M.d22, and the rotation and Z scale are computed from M.d23 (§5.5). | A straight copy of the matrix. | `SS/Procedures/RMTMatrix/call_RMTMatrix_Relative.sql` (copy branch) assigns by name — `@d23 = mr.d23, @d22 = mr.d22` — merely listed out of order; the MySQL port kept the order in a positional `INTO`. The other branch (parent class 72, 51-74) is in order. The vendor: "The translation is in `d03`, `d13`, `d23`" (`Docs/Database-Schema.md` 177), and the stored transform "is derived from" the matrices (`Docs/Core-Concepts.md` 117) — so position Z is d23, a straight copy. |
| B5 | `call_RMCObject_Delete_Descendants.sql` 36-59 | The NULL branch reads a list `Root` that no procedure creates. | Dead code: no caller passes NULL (all call sites checked). Leave out. | grep of every `Delete_Descendants (` call. The vendor describes the branch as optional: "`#Roots` - (Optional) Contains root objects when `@twRMCObjectIx` is NULL" (`Docs/RMCObject-Call.md` 1488; SQL Server names it `#Roots`, MySQL `Root`). No procedure in either tree creates it. |

Not broken, but worth knowing

- D1. The three log constants of §2.3 that disagree with `_Notes/Constants.sql` are the same in the SQL Server
  tree; the log is not observable. Implement the written values or none.
- D2. `Format_Resource` tests a byte length (`LENGTH`) where SQL Server tests a character length (`LEN`). They
  differ only when the ten characters after the `:` are not all one-byte. Intended (SQL Server): characters.
  The vendor gives the form as "`~<prefix>:<10 digits>`" (`Docs/Core-Concepts.md` 147): ten digits are ten bytes, so
  for the documented form the two tests agree.
- D3. Close actions do not check that the closed object is a child of the named parent (6.5). Both trees agree.
- D4. `set_*` owner procedures validate the new owner's range only; nothing checks that the persona exists.

---------------------------------------------------------------------------------------------------------------

## 10. Could not be determined from the source

1. `sql_mode` of the target server (nothing in DB or SVC sets it). §0.3 assumes the MySQL 8 default. Under a
   non-strict mode out-of-range numbers clamp and over-long strings truncate with a warning in place of an error.
   Items 2, 3 and 5 below were measured under that default on MySQL 8.0.44 (`measured.md`).
2. The exact text of `CAST (double AS CHAR)`, of `JSON_QUOTE` for control characters (case of the hex digits in
   `\u00XX`), and whether `ROUND` of a FLOAT rounds a half to even or away from zero (`Format_Color_C`,
   `celestial.md` §2.2): engine behaviour, not in the tree. §3.1 depends only on the digits being the shortest
   that read back, which the function's own comment asserts.
3. Bit-exact results of `RADIANS`, `COS`, `SIN`, `SQRT` (§5.5): they follow the server's C library.
4. Row order where the source has no ORDER BY: the celestial children in `get_RMRoot` (6.R1), the rows of
   `call_*_Select`, the error rows. Ascending index / insertion order is assumed.
   (The vendor documentation gives no order either: §11.2.)
5. Whether the connection reports matched or changed rows for an UPDATE (§4.2). Matched is specified, on the
   evidence given there.
6. `call_RMTMatrix_Inverse` when the determinant is 0 leaves the inverse row as the identity and reports it only
   through an ignored output; whether that was meant to fail the open is not stated anywhere.

---------------------------------------------------------------------------------------------------------------

## 11. Against the vendor's documentation

Read: `stock003/MSF_Map_Db/Docs/` — `RMRoot.md`, `RMRoot-Get.md`, `RMRoot-Set.md`, `RMRoot-Call.md`,
`Core-Concepts.md`, `Event-System.md`, `Database-Schema.md`, `Glossary.md` (and, for `celestial.md`,
`RMCObject*.md`). Cited as `Docs/<file>` line.

**Vintage.** The documentation describes version-003, not `main`: nested `ObjectHead` with `Parent` / `Self`
(`Docs/Core-Concepts.md` 125), `wsName` (128), `dttx` columns (`Docs/Database-Schema.md` 55-56), celestial types
0-20 (227-251), version row 3 "Convert to Z-up, rename `tm` to `dttx`, renumber the celestial types" (206).
Three passages are older boilerplate that the same documentation contradicts elsewhere: the Glossary's "Event
Types" and "Error Codes" tables (`Docs/Glossary.md` 203-258) and the sentences "All set procedures generate events"
and "Generates close events for all deleted objects" (items 3, 4, 9, 10 below). Where the documentation
contradicts itself, the version-003 pages (`Core-Concepts`, `Event-System`, `Database-Schema`) agree with the code.

### 11.1 What it says about each "plainly broken" item (§9)

| item | documentation | settles it? |
|---|---|---|
| B1 owner test inverted | "Transfers ownership of the root object." (`Docs/RMRoot-Set.md` 44) | Yes: the action is meant to succeed. |
| B2 push of zero events | "The owner is not sent to clients, so a change of owner records no event and does not advance `ObjectHead_twEventIz`." (`Docs/Event-System.md` 97); "Changes the root's owner. The owner is not sent to clients, so no event is recorded and `ObjectHead_twEventIz` does not advance." (`Docs/RMRoot-Call.md` 54); "(`_Owner` records no event)" (`Docs/Core-Concepts.md` 183) | Yes: success with no event and no counter change. Nothing says the push step must then be skipped or tolerate zero rows; that follows. |
| B3 `RMTOBJECT_Close` | "Inserts a `RMTOBJECT_CLOSE` event with flag `0x02` (CLOSE)" (`Docs/RMRoot-Call.md` 294); `Docs/Event-System.md` 121 | Yes: upper case. |
| B4 d22 / d23 swapped | "The translation is in `d03`, `d13`, `d23`." (`Docs/Database-Schema.md` 177); "An object's stored transform (relative to its parent) is derived from these: `call_RMTMatrix_Relative` multiplies the parent's inverse by the object's matrix." (`Docs/Core-Concepts.md` 117) | Yes for the swap: Z comes from d23. The documentation does not mention that a root or celestial parent uses the matrix alone (no parent inverse); the code does that in both trees. |
| B5 NULL branch | "If `@twRMCObjectIx` is NULL, uses the `#Roots` temporary table to find root objects" (`Docs/RMCObject-Call.md` 1478); "`#Roots` - (Optional)" (1488) | It documents the branch but names no caller; still dead. |
| D2 byte / character length | "A resource name of the form `~<prefix>:<10 digits>` is expanded into the sector URL `https://<prefix>-cdn.rp1.com/sector/...json`." (`Docs/Core-Concepts.md` 147) | Yes in practice: digits are one byte each. |
| D3 close of a non-child | "Deletes a celestial object that is a child of the root." (`Docs/RMRoot-Set.md` 334; likewise 379, 425) | States the precondition only. No error is documented for violating it, and neither tree checks. Not settled. |

### 11.2 What it says about each undeterminable item (§10)

| item | documentation |
|---|---|
| 1 `sql_mode` | Nothing. |
| 2 number text, `JSON_QUOTE`, rounding of a half | Nothing on the algorithm. Its examples write numbers and arrays loosely — `"dA": 149598023000`, `[0, 0, 0, 1]`, `"fMass": 6.0457e24` (`Docs/Core-Concepts.md` 153-162), `"fMass": 3e-06` (`Docs/RMCObject-Call.md` 517) — which the code cannot produce (§3: `1.49598023e+11`, `[0,0,0,1]`, `6.0457e+24`). The examples are illustrations; the code's own comment gives `1.49598023e+11` (`Functions/Format_Digits.sql` 26). Not settled by the documentation; the code is followed. |
| 3 libm | Nothing. |
| 4 row order | Nothing: "Result set 1: its celestial children" (`Docs/RMRoot-Get.md` 20) without an order. Not settled. |
| 5 matched or changed rows | Nothing. Not settled. |
| 6 singular matrix | Nothing. Not settled. |

### 11.3 Where documentation and code disagree

| # | documentation | version-003 code | which to follow |
|---|---|---|---|
| 1 | Parent of a root: "Parent's class (0 for a root)", "Parent's object index (0 for a root)" (`Docs/Database-Schema.md` 20-21) | The seed root's parent is class 52, index 1 (`Version/000-Initialize_database.sql` 35-37), and that is what `ObjectHead.Parent` shows | Code (it is what a client receives). |
| 2 | `ObjectHead_twEventIz` is the "Sequence number of the object's last event" (`Docs/Database-Schema.md` 24); `call_<Class>_Event` "advances the object's `ObjectHead_twEventIz` and returns it" (`Docs/Event-System.md` 39); "Gets the next event sequence number" (`Docs/RMRoot-Call.md` 601) | The value returned and put in the event is the counter BEFORE the increment (`call_RMRoot_Event.sql` 32-41), so the stored counter is the last event's number plus 1, and the first event of an object carries 0 | Code. "The next sequence number" fits; "the last event" and "advances and returns it" do not. |
| 3 | "All set procedures generate events for real-time synchronization." (`Docs/RMRoot-Set.md` 3) | The owner action queues none (§4.3) | Code and `Docs/Event-System.md` 97. |
| 4 | "Generates close events for all deleted objects" (`Docs/RMRoot-Set.md` 372, 417, 463) | One close event, for the named child only (§6.5) | Code and `Docs/Event-System.md` 124: "A close also deletes all of the child's descendants, without events of their own." |
| 5 | `set_RMRoot_RMCObject_Open` lists a last parameter "`@twRMCObjectIx` BIGINT Created object index (returned via SELECT result set)" (`Docs/RMRoot-Set.md` 119; likewise `@twRMTObjectIx` 219, `@twRMPObjectIx` 285), and the MySQL examples pass `@twRMCObjectIx` in the last position and then `SELECT @twRMCObjectIx AS NewStarId` (185-188) | No such parameter: the last MySQL parameter is `OUT nResult` (`set_RMRoot_RMCObject_Open.sql` 60); the new index comes only in the result set (123). The example would read the result code, not the index | Code. The documentation's own "Returns" paragraph (123) agrees with the code. |
| 6 | MySQL examples of the internal procedures omit their `OUT bError`: `CALL call_RMRoot_Event_Name(1, 'New Universe Name');` (`Docs/RMRoot-Call.md` 33), `call_RMRoot_Event_RMCObject_Close(1, 42)` (172), `call_RMRoot_Log(1, '127.0.0.1', 1, 1)` (592), `call_RMRoot_Event(1, @twEventIz)` (625) | Each has a trailing `OUT bError INT` (§4.1-4.4) | Code. Internal only. |
| 7 | `call_RMRoot_Log` example: "`@bOp = 1`, -- Read operation" (`Docs/RMRoot-Call.md` 583) | 1 is the Name operation; no read is logged (§2.3) | Code. Not observable. |
| 8 | `call_RMRoot_Select` "Joins with `RMRoot` table to get full object data" (`Docs/RMRoot-Call.md` 662) | It calls `Json_RMRoot` per row (`call_RMRoot_Select.sql` 33) | Same result. |
| 9 | Event types `RMROOT_NAME`, `RMCOBJECT_OPEN`, `RMCOBJECT_NAME`, `RMTOBJECT_TRANSFORM`, … (`Docs/Glossary.md` 205-235) | sType is `NAME`, `BOUND`, `RMCOBJECT_OPEN`, … with no class prefix on change events (§7) | Code and `Docs/Event-System.md` 81-93, 115-122 (`NAME`, …). The Glossary table is stale. |
| 10 | Error codes "1 Session is invalid, 2 Object is invalid, 3 Object does not exist, 4 Parent does not exist, 5 Permission denied, 10 Name is invalid, 11 Type is invalid, 12 Owner is invalid, 20 Position is invalid, 21 Transform value is NULL or NaN, 22 Rotation is invalid, 23 Scale is invalid, 30 Bound is invalid, 40 Resource is invalid" (`Docs/Glossary.md` 243-258) | Codes 1-3 as in §6.1 for the readers; 1-4 with other texts for the writers (§4.6: 4 is `Invalid rights`); 5 and 6 for a close; 21 for every attribute error whatever the attribute; 99; -1, -8, -9. No procedure issues 10, 11, 12, 20, 22, 23, 30 or 40 | Code. The per-procedure pages agree with the code where they give codes (`Docs/RMRoot-Get.md` 54-58). |
| 11 | Geographic latitude "-90 to +90 degrees" (`Docs/Core-Concepts.md` 93) | `dLatitude NOT BETWEEN -180 AND 180` (`call_RMTObject_Validate_Coord_Geo.sql` 39; the same in SQL Server, line 44) | Code. The documentation's own procedure page says "Latitude must be -180 to +180" (`Docs/RMTObject-Call.md` 975). |
| 12 | Events are pushed "to the clients subscribed to the changed object" (`Docs/Event-System.md` 3; `Docs/Core-Concepts.md` 167) | The service emits every event to the one room `GLOBALREFRESH` (`SVC/utils.js` 143, with the per-object room commented out) | Service code; the documentation states the intent. |
| 13 | "Every MSF map has exactly one root object." (`Docs/RMRoot.md` 7) | Nothing enforces it; no procedure creates or deletes a root; every procedure takes the root's index | No conflict in behaviour. |
| 14 | Type parameters documented with ranges: "Celestial type (0-20)" (`Docs/RMRoot-Set.md` 99), "Terrestrial type (0-11)" (207) | No range check and no lookup in a type table (§2.5) | Code: any 0..255 is accepted. |
| 15 | "An object with subtype 255 is an attachment point … and has no children of its own." (`Docs/Core-Concepts.md` 76) | Not enforced: the open validators do not look at the parent's subtype; the code carries only the comment "attachment points can't have cildren" (`call_RMCObject_Validate_Type.sql` 63) | Intent is documented, no error is defined for it. Left unimplemented, as in the code. |
| 16 | `sJSON_*` columns `NVARCHAR(4000)` (`Docs/Event-System.md` 63-65) | MySQL: `TEXT` (`Tables/RMEvent.sql` 34-36) | Code; the page states it gives SQL Server's types (`Docs/Database-Schema.md` 3). |

No disagreement was found on: the parameter lists and their order for the ten root procedures (other than item 5);
the readers' error codes and messages (`Docs/RMRoot-Get.md` 54-58); the result sets of both readers (19-22, 73-74)
and the flags 0x20 / 0x10 (19, 24; `Docs/Core-Concepts.md` 148); the object text keys and their order
(`Docs/Core-Concepts.md` 121-147); the event flags 0x01 / 0x02 / 0x10 (`Docs/Event-System.md` 128-134); the event
wire text (136-155); the open event's child being the fields without `ObjectHead` and `nChildren` (124); the three
type tables (`Docs/Database-Schema.md` 227-276); `bCoord` 0 Nul, 1 Car, 2 Cyl, 3 Geo (`Docs/RMRoot-Set.md` 215);
the validation rules of `call_RMRoot_Validate`, `_Name`, `_Owner` (`Docs/RMRoot-Call.md` 430-433, 480, 532-533).

### 11.4 Documented but not implemented; implemented but not documented

Documented, absent from the code:

- A subscription per changed object (item 12) and the client merge rule "for each group the event carries, it
  first removes every key of that group, then copies in the event's keys" (`Docs/Event-System.md` 79) — the latter
  is a client duty, nothing in the database.
- Attachment points having no children (item 15); type ranges (item 14).
- The meaning of a bound: "A terrestrial or physical bound is a box standing on the object's origin … X and Y are
  full widths and Z is the full height" and "A celestial bound is three semi-axes" (`Docs/Core-Concepts.md` 86).
  No procedure uses it (each validator only rejects NULL and negatives).

Implemented, never mentioned:

- The texts and codes of the writers' errors: 1 `twRPersonaIx is invalid`, 2 `twRMRootIx is invalid`,
  3 `twRMRootIx is unknown`, 4 `Invalid rights` (only the rules are given, `Docs/RMRoot-Call.md` 430-433); 5 and 6 of
  the close actions; 99 `bCoord is invalid`; -1, -8, -9; the message of every code 21.
- `nResult` values: only "Return 0 on success, negative otherwise" and the formula `bCommit - 1 - nError`
  (`Docs/Core-Concepts.md` 205, 256).
- That an open which fails at the log or push step still returns its index row first (§6).
- The number format (§3.1-3.3) and JSON string escaping (§3.5); the `~` name is mentioned, the 10-character
  length test is not.
- The rewriting of a new terrestrial object's stored transform after its open event was built (§5.5), and that
  the transform values are unchecked when `bCoord` is 1, 2 or 3 (§6.6).
- That a close checks neither existence nor parentage (§6.5), and that a terrestrial close fails when the object
  has no matrix (§6.7).
- Everything about the service: `subscribe` / `recover`, the REST route, string sanitising, the -1 answer on an
  SQL error (§0).
- The log `bOp` values (§2.3).

---------------------------------------------------------------------------------------------------------------

## 12. Coverage checklist

Vendor documentation read for §11: [x] Docs/RMRoot.md  [x] RMRoot-Get.md  [x] RMRoot-Set.md  [x] RMRoot-Call.md
[x] Core-Concepts.md  [x] Event-System.md  [x] Database-Schema.md  [x] Glossary.md.

`DB/Procedures/RMRoot/` — 24 files, 24 covered:

- [x] call_RMRoot_Event.sql (§4.1)
- [x] call_RMRoot_Event_Name.sql (§4.2)
- [x] call_RMRoot_Event_Owner.sql (§4.3)
- [x] call_RMRoot_Event_RMCObject_Close.sql (§6.5)
- [x] call_RMRoot_Event_RMCObject_Open.sql (§6.4)
- [x] call_RMRoot_Event_RMPObject_Close.sql (§6.9)
- [x] call_RMRoot_Event_RMPObject_Open.sql (§6.8)
- [x] call_RMRoot_Event_RMTObject_Close.sql (§6.7)
- [x] call_RMRoot_Event_RMTObject_Open.sql (§6.6)
- [x] call_RMRoot_Log.sql (§4.4)
- [x] call_RMRoot_Select.sql (§4.5)
- [x] call_RMRoot_Validate.sql (§4.6)
- [x] call_RMRoot_Validate_Name.sql (§4.7)
- [x] call_RMRoot_Validate_Owner.sql (§4.8)
- [x] get_RMRoot.sql (§6.R1)
- [x] get_RMRoot_Update.sql (§6.1)
- [x] set_RMRoot_Name.sql (§6.2)
- [x] set_RMRoot_Owner.sql (§6.3)
- [x] set_RMRoot_RMCObject_Close.sql (§6.5)
- [x] set_RMRoot_RMCObject_Open.sql (§6.4)
- [x] set_RMRoot_RMPObject_Close.sql (§6.9)
- [x] set_RMRoot_RMPObject_Open.sql (§6.8)
- [x] set_RMRoot_RMTObject_Close.sql (§6.7)
- [x] set_RMRoot_RMTObject_Open.sql (§6.6)

`DB/Functions/` touched by root actions:

- [x] Format_Digits.sql (§3.1)  - [x] Format_Double.sql (§3.2)  - [x] Format_Float.sql (§3.3)
- [x] Format_Double3.sql, Format_Double4.sql (§3.4)  - [x] Format_Json_String.sql (§3.5)
- [x] Format_Name.sql (§3.6)  - [x] Format_Bound.sql (§3.7)  - [x] Format_Change.sql (§3.8)
- [x] Format_Control.sql (§3.9)  - [x] Format_ObjectHead.sql (§3.10)  - [x] Format_Resource.sql (§3.11)
- [x] Format_Transform.sql: Format_Precession, Format_Position, Format_Rotation, Format_Scale (§3.12);
      Format_Placement_C (`celestial.md` §2.3)
- [x] Format_Type_T.sql, Format_Type_P.sql, Format_Properties_T.sql (§3.13)
- [x] Json_RMRoot.sql (§3.14)  - [x] Json_RMTObject.sql, Json_RMPObject.sql (§3.15)
- [x] IPstob.sql (§1.4; `IPbtos` in the same file is called by nothing)
- [x] Format_Type_C.sql, Format_Properties_C.sql, Format_Orbit_Spin.sql, Json_RMCObject.sql, IsBody_C.sql,
      IsRing_C.sql — `celestial.md` §2
- [x] Table_Error.sql, Table_Event.sql, Table_Object.sql, Table_Results.sql — comments only in MySQL (each file
      21-30/38); the lists they describe are created inline (§1.1, §1.2, §4.5, §5.4)
- not called by any root or celestial procedure (read to confirm): ArcLength.sql, Descendant_C.sql (see
  `celestial.md` §6 C3), Descendant_T.sql, DateTime2_Time.sql, Date_DateTime2.sql, Time_Current.sql,
  Time_DateTime2.sql

Shared procedures and other classes' procedures the root calls:

- [x] Procedures/call_Error.sql (§1.1)  - [x] Procedures/ETL/call_Event_Push.sql (§1.2)
- [x] Procedures/ETL/etl_Events.sql (§1.3)
- [x] RMTObject: call_RMTObject_Validate_Name / _Type / _Owner / _Resource / _Bound / _Properties /
      _Coord_Nul / _Coord_Car / _Coord_Cyl / _Coord_Geo (§5.2), call_RMTObject_Delete_Descendants (§5.4),
      call_RMTObject_Select (§4.5)
- [x] RMPObject: call_RMPObject_Validate_Name / _Type / _Owner / _Resource / _Transform / _Bound (§5.3),
      call_RMPObject_Delete_Descendants (§5.4), call_RMPObject_Select (§4.5)
- [x] RMTMatrix: call_RMTMatrix_Nul / _Car / _Cyl / _Geo / _Translate / _Rotate / _Scale / _Relative (§5.5);
      call_RMTMatrix_Inverse and call_RMTMatrix_Mult read; their arithmetic is summarised, not reproduced, because
      no root or celestial action reads what they write (§5.5)
- [x] RMCObject procedures the root calls: `celestial.md` §3.2 (validators), §3.1 (Select), §5.4 here (delete)

Tables: [x] Admin  [x] RMRoot, RMRootLog  [x] RMEvent  [x] Version  [x] RMTObject, RMTType  [x] RMPObject, RMPType
[x] RMTSubsurface, RMTMatrix  (RMCObject, RMCObjectLog, RMCType: `celestial.md` §1).
Seeds and migrations: [x] Version/000  [x] 001  [x] 002  [x] 003.  Notes: [x] _Notes/Constants.sql.
Service: [x] Handlers/RMRoot.js  [x] Handlers/RMBase.js (subscribe)  [x] utils.js.
