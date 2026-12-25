# physical.md — RMPObject (class 73) in version-003: actions, procedures, text formats (MySQL dialect)

Sources, all read as text and never run:

* Database: `stock003/MSF_Map_Db` at `8fd13614cf66a068da11f2593d7a855050b74df7` (branch `version-003`), tree `MySQL/`. `SQL_Server/` was read only where MySQL is plainly broken, to learn the intent.
* Service: `stock003/MSF_Map_Svc` at `315d1b0c91b29477ac640bae933dddad64f42273`, file `svc/Handlers/RMPObject.js`.
* How a Socket.IO event becomes a `CALL` and an acknowledgement is in `service.md`; only what RMPObject needs is repeated here.

Citations are `file:line` with the line numbers of the file itself (each `.sql` file starts with an 18-line licence block). Paths are relative to `MySQL/` unless they start with `svc/` or `SQL_Server/`.
Quoted strings are verbatim. `'{ }'` is the three characters open brace, space, close brace.
"inferred" marks a statement that rests on MySQL, mysql2 or Node behaviour and not on text in the two trees.

Contents

0. The eleven Socket.IO actions and the one REST action
1. Conventions shared by every procedure
2. Tables, the type table and seed rows
3. Text formats: numbers, strings, the object text, the event text
4. Shared procedures: `call_Error`, `call_Event_Push`, `etl_Events`
5. RMPObject helper procedures
6. The actions, one by one
7. Appendix: cross-class procedures that `set_RMPObject_Parent` calls, and the other ways an RMPObject is made or deleted
8. Plainly broken
9. Changed since main
10. Checklist

---

## 0. The actions

`svc/Handlers/RMPObject.js` registers REST name `rmpobject` with one REST action, and eleven Socket.IO actions (`:17-151`).
"Sent" is the positional argument list the MySQL adapter builds (`service.md` section 4): REST sends `sIPAddress` first; Socket.IO sends `sIPAddress, twRPersonaIx` first; then the `aData` fields in order; then the literal `@result`.

| # | Action | Kind | Procedure | `aData`, exact order | `Param` | Handler lines |
|---|---|---|---|---|---|---|
| R1 | `update` (`POST /rmpobject/update`) | REST | `get_RMPObject` | `twRMPObjectIx` | 0 | 34-40 |
| 1 | `RMPObject:update` | IO | `get_RMPObject_Update` | `twRMPObjectIx` | 0 | 44-50 |
| 2 | `RMPObject:info` | IO | none (`sCB: "Info"`, reads a file, `service.md` section 3) | request fields `sType`, `twRMPObjectIx` | — | 51-53, 152-155 |
| 3 | `RMPObject:bound` | IO | `set_RMPObject_Bound` | `twRMPObjectIx`, `Bound_dX`, `Bound_dY`, `Bound_dZ` | 1 | 55-63 |
| 4 | `RMPObject:name` | IO | `set_RMPObject_Name` | `twRMPObjectIx`, `Name_wsRMPObjectId` | 1 | 65-71 |
| 5 | `RMPObject:owner` | IO | `set_RMPObject_Owner` | `twRMPObjectIx`, `Owner_twRPersonaIx` | 1 | 73-81 |
| 6 | `RMPObject:resource` | IO | `set_RMPObject_Resource` | `twRMPObjectIx`, `Resource_qwResource`, `Resource_sName`, `Resource_sReference` | 1 | 83-91 |
| 7 | `RMPObject:rmpobject_close` | IO | `set_RMPObject_RMPObject_Close` | `twRMPObjectIx`, `twRMPObjectIx_Close`, `bDeleteAll` | 1 | 93-101 |
| 8 | `RMPObject:rmpobject_open` | IO | `set_RMPObject_RMPObject_Open` | `twRMPObjectIx`, `Name_wsRMPObjectId`, `Type_bType`, `Type_bSubtype`, `Type_bFiction`, `Type_bMovable`, `Owner_twRPersonaIx`, `Resource_qwResource`, `Resource_sName`, `Resource_sReference`, `Transform_Position_dX`, `Transform_Position_dY`, `Transform_Position_dZ`, `Transform_Rotation_dX`, `Transform_Rotation_dY`, `Transform_Rotation_dZ`, `Transform_Rotation_dW`, `Transform_Scale_dX`, `Transform_Scale_dY`, `Transform_Scale_dZ`, `Bound_dX`, `Bound_dY`, `Bound_dZ` (23) | 1 | 103-116 |
| 9 | `RMPObject:parent` | IO | `set_RMPObject_Parent` | `twRMPObjectIx`, `wClass`, `twObjectIx` | 1 | 118-126 |
| 10 | `RMPObject:transform` | IO | `set_RMPObject_Transform` | `twRMPObjectIx`, `Transform_Position_dX`, `Transform_Position_dY`, `Transform_Position_dZ`, `Transform_Rotation_dX`, `Transform_Rotation_dY`, `Transform_Rotation_dZ`, `Transform_Rotation_dW`, `Transform_Scale_dX`, `Transform_Scale_dY`, `Transform_Scale_dZ` (11) | 1 | 128-136 |
| 11 | `RMPObject:type` | IO | `set_RMPObject_Type` | `twRMPObjectIx`, `Type_bType`, `Type_bSubtype`, `Type_bFiction`, `Type_bMovable` | 1 | 138-146 |

Each `aData` list equals the procedure's `IN` parameters after the leading ones, in order (checked mechanically for all rows). `Param` is read by no code.

What reaches the procedure (details and citations in `service.md` section 4):

* A field must be a finite JS number, a JS string, or `null`. Missing, boolean, `NaN`, object or array: no call is made and the acknowledgement is `{ nResult: -1, aResultSet: [] }`. `bDeleteAll`, `Type_bFiction` and `Type_bMovable` must therefore be sent as numbers 0 or 1.
* A string is changed before it is bound (Socket.IO path): characters U+0000 to U+001F and U+007F to U+009F are removed, then `'` becomes `''`, then `\` becomes `\\`, then `"` becomes `\"`. The changed text is what the procedure receives and stores (section 8, item B2).
* `twRPersonaIx` is the session's persona: 1 after `login`, otherwise 0. A `twRPersonaIx` in the request is ignored.
* `sIPAddress` is the peer's IPv4 address in dotted form.
* Any SQL error (an argument that does not fit its type, a leftover temporary table, a wrong argument count) gives `{ nResult: -1, aResultSet: [] }`.

Acknowledgement of every SQL-backed action: `{ nResult: <n>, aResultSet: [ <result set>, ... ] }`; each result set is an array of row objects keyed by column name, in the order the procedure selected them.

---

## 1. Conventions

### 1.1 Constants (the `DECLARE`s in each file; list in `_Notes/Constants.sql`)

| Name | Value |
|---|---|
| SBO_CLASS_NULL | 0 |
| SBO_CLASS_RROOT | 52 (only RMRoot's stored parent class) |
| SBO_CLASS_RMROOT | 70 |
| SBO_CLASS_RMCOBJECT | 71 |
| SBO_CLASS_RMTOBJECT | 72 |
| SBO_CLASS_RMPOBJECT | 73 |
| OBJECTHEAD_FLAG_SUBSCRIBE_PARTIAL | 0x10 = 16 |
| OBJECTHEAD_FLAG_SUBSCRIBE_FULL | 0x20 = 32 |
| SUBSCRIBE_REFRESH_EVENT_EX_FLAG_OPEN | 0x01 |
| SUBSCRIBE_REFRESH_EVENT_EX_FLAG_CLOSE | 0x02 |
| SUBSCRIBE_REFRESH_EVENT_EX_FLAG_PARTIAL | 0x10 |
| MVO_RMTOBJECT_TYPE_PARCEL | 11 |
| RMPOBJECT_OP_NAME / TYPE / OWNER / RESOURCE / TRANSFORM / BOUND | 1 / 2 / 3 / 4 / 5 / 8 |
| RMPOBJECT_OP_RMPOBJECT_OPEN / RMPOBJECT_CLOSE / PARENT | 16 / 17 / 18 |

The comment block in `Tables/RMPObject.sql:81-93` lists another `bOp` numbering. It is stale; the procedures use the table above.

### 1.2 Session temporary tables

The outermost procedure creates them and drops them before it returns:

```
Error   ( nOrder INT NOT NULL AUTO_INCREMENT PRIMARY KEY, dwError INT NOT NULL, sError VARCHAR(255) NOT NULL )
Event   ( nOrder INT NOT NULL AUTO_INCREMENT PRIMARY KEY, sType VARCHAR(50) NOT NULL,
          Self_wClass SMALLINT NOT NULL, Self_twObjectIx BIGINT NOT NULL,
          Child_wClass SMALLINT NOT NULL, Child_twObjectIx BIGINT NOT NULL,
          wFlags SMALLINT NOT NULL, twEventIz BIGINT NOT NULL,
          sJSON_Object TEXT NOT NULL, sJSON_Child TEXT NOT NULL, sJSON_Change TEXT NOT NULL )     -- set_* only
Results ( nResultSet INT, ObjectHead_Self_twObjectIx BIGINT )                                     -- get_* only
PObject ( ObjectHead_Self_twObjectIx BIGINT NOT NULL )                                            -- made and dropped by *_Event_RMPObject_Close
```

Hazard: no procedure has an error handler. If a statement raises an SQL error the procedure stops there: the temporary tables stay, an open transaction stays open, and for `set_RMPObject_Parent` the named lock `'parent'` stays held. The next call on that pooled connection then fails at `CREATE TEMPORARY TABLE Error` (inferred: table already exists) and is acknowledged `-1`.

### 1.3 `bError`, `nError`, `nResult`

* `bError`: 0 ok, 1 failed. Set by `call_*_Event*`, `call_*_Log`, `call_Event_Push`, `call_*_Delete_Descendants`.
* `nError`: the number of rows `call_Error` has put in `Error`.
* `set_*` and `get_RMPObject_Update`: `nResult = bCommit - 1 - nError`. Success is `0`. A failure with k error rows is `-1 - k`.
* `get_RMPObject`: `nResult = bCommit - bError - 1` (`get_RMPObject.sql:89`): `0` or `-2`.
* The database never produces `-1` here; `-1` comes from the service (no call made, or SQL error).

### 1.4 `ROW_COUNT()`

`SET bError = IF (ROW_COUNT () = 1, 0, 1)` after an `UPDATE` means "one row affected". The stock service connects with mysql2, whose default flags include FOUND_ROWS (inferred: driver default), so "affected" is "matched": setting a value to what it already is succeeds. Implement "exactly one row matched".
After `SELECT ... INTO` variables, `ROW_COUNT()` is 1 when a row was found and 0 when none was (inferred: MySQL behaviour); `call_RMPObject_Validate` depends on it (`call_RMPObject_Validate.sql:47`).

### 1.5 Result sets

* Error set, selected whenever `bCommit = 0` at the end of a `set_*` or of `get_RMPObject_Update`: `SELECT dwError, sError FROM Error;`. Columns `dwError` (number), `sError` (string). No `ORDER BY`; rows come in insertion order (inferred).
* A successful attribute setter, close or re-parent selects nothing: `aResultSet` is `[]`.
* A successful open selects one row with one column `twRMPObjectIx`.
* `get_*` selects `Object` rows (section 3.4).

### 1.6 Transactions

Every `set_*` runs `START TRANSACTION` after creating its temporary tables and ends with `COMMIT` (success) or `ROLLBACK` (any failure). A rollback undoes the counter increment, the row change, the log row and the queued events together. AUTO_INCREMENT values used inside a rolled-back transaction are not reused (inferred: InnoDB), so `twLogIx`, `twEventIx` and object indexes can have gaps.
`get_RMPObject` and `get_RMPObject_Update` use no transaction.

### 1.7 Names inside procedures

A parameter or local variable has the same name as a column in many statements (for example `SET o.Name_wsRMPObjectId = Name_wsRMPObjectId`). An unqualified name is the variable; a name with a table alias is the column (inferred: MySQL rule). Every statement here reads correctly under that rule.

---

## 2. Tables

### 2.1 `Tables/RMPObject.sql`

`RMPType` (21-31): `bType TINYINT UNSIGNED NOT NULL` primary key, `sType VARCHAR(31) NOT NULL`.

Seed rows (`Version/000-Initialize_database.sql:76-80`); `Version/003-Convert_to_Z_up.sql` does not change them:

| bType | sType |
|---|---|
| 0 | `` (empty string) |
| 1 | `Transport` |
| 2 | `Other` |

No procedure or function reads `RMPType`. `Type_bType` of an RMPObject is not checked against it: any value 0 to 255 is stored.

`RMPObject` (35-77), InnoDB, utf8mb4 / utf8mb4_unicode_ci:

| Column | Type |
|---|---|
| ObjectHead_Parent_wClass | SMALLINT NOT NULL |
| ObjectHead_Parent_twObjectIx | BIGINT NOT NULL |
| ObjectHead_Self_wClass | SMALLINT NOT NULL (always 73) |
| ObjectHead_Self_twObjectIx | BIGINT NOT NULL AUTO_INCREMENT, primary key |
| ObjectHead_twEventIz | BIGINT NOT NULL (0 when made) |
| ObjectHead_wFlags | SMALLINT NOT NULL (32 when made; never sent) |
| Name_wsRMPObjectId | VARCHAR(48) NOT NULL DEFAULT '' |
| Type_bType, Type_bSubtype, Type_bFiction, Type_bMovable | TINYINT UNSIGNED NOT NULL |
| Owner_twRPersonaIx | BIGINT NOT NULL |
| Resource_qwResource | BIGINT NOT NULL |
| Resource_sName | VARCHAR(48) NOT NULL DEFAULT '' |
| Resource_sReference | VARCHAR(128) NOT NULL DEFAULT '' |
| Transform_Position_dX/dY/dZ, Transform_Rotation_dX/dY/dZ/dW, Transform_Scale_dX/dY/dZ | DOUBLE NOT NULL |
| Bound_dX/dY/dZ | DOUBLE NOT NULL |

Index `IX_RMPObject_ObjectHead_Parent_twObjectIx (ObjectHead_Parent_twObjectIx)`. No foreign keys. A parent is `(70, RMRoot ix)`, `(72, RMTObject ix)` or `(73, RMPObject ix)`.

`RMPObjectLog` (95-110): `dtCreated DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP`, `twLogIx BIGINT NOT NULL AUTO_INCREMENT` primary key, `bOp TINYINT UNSIGNED NOT NULL`, `dwIPAddress BINARY(4) NOT NULL`, `twRPersonaIx BIGINT NOT NULL`, `twRMPObjectIx BIGINT NOT NULL`. Written by every successful `set_*`; read by nothing.

No RMPObject rows are seeded. The optional sample script `svc/config/MySQL/sample.js:105-111` makes two (`'0.0.0.0'`, persona 1):

```
CALL set_RMRoot_RMPObject_Open    ('0.0.0.0', 1, 1,     'My First Scene', 1, 0, 1, 0, 1, 0, '', '',                     0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 150, 150, 150, @nResult)
CALL set_RMPObject_RMPObject_Open ('0.0.0.0', 1, <ix>,  'Hello World!',   1, 0, 1, 0, 1, 0, '', '/objects/capsule.glb', 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 134.65382385253906, 13.596150933846705, 129.60743890149325, @nResult)
```

### 2.2 `Tables/RMEvent.sql:21-43` — the outbound queue

`twEventIx BIGINT NOT NULL AUTO_INCREMENT` primary key, `sType VARCHAR(32) NOT NULL`, `Self_wClass TINYINT UNSIGNED NOT NULL`, `Self_twObjectIx BIGINT NOT NULL`, `Child_wClass TINYINT UNSIGNED NOT NULL`, `Child_twObjectIx BIGINT NOT NULL`, `wFlags SMALLINT NOT NULL`, `twEventIz BIGINT NOT NULL`, `sJSON_Object TEXT NOT NULL`, `sJSON_Child TEXT NOT NULL`, `sJSON_Change TEXT NOT NULL`.

### 2.3 `Tables/Admin.sql:25-34`, `Tables/Version.sql:25-36`

`Admin (twRPersonaIx BIGINT NOT NULL primary key)`; seed row `1` (`Version/000:31-33`). Anyone in it may do every write; nobody else may do any.
`Version (dtStamp DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP, nVersion INT NOT NULL primary key, sDescription VARCHAR(255) NOT NULL)`; rows 0 `Initialize Database`, 1 `Copy data from old database` (`Version/001-Copy_data_from_old_database.sql:64-66`; not otherwise read for this file), 2 `Rename tmStart to tmOrigin`, 3 `Convert to Z-up, rename tm to dttx, renumber celestial types`.

Other seed rows: `RMRoot` row 1 (`Version/000:35-37`): parent `(52, 1)`, class 70, `twEventIz` 0, `wFlags` 32, name `Root`, owner 1.

---

## 3. Text formats

All text below is produced by SQL functions in `Functions/`. The service passes `Object` text through unchanged in acknowledgements and in `recover`; it parses event text and re-serialises it for `refresh` (section 3.6).

### 3.1 Numbers

Integers (`wClass`, `twObjectIx`, `twEventIz`, `wFlags`, `bType`, `bSubtype`, `bFiction`, `bMovable`, `qwResource`, `nChildren`): `CAST (x AS CHAR)`, plain decimal, `-` for negatives, no padding.

Doubles: `Format_Double (d)` (`Functions/Format_Double.sql:26-43`) calls `Format_Digits (d, n)` (`Functions/Format_Digits.sql:28-83`) for n = 15, then 16, then 17, and returns the first text that reads back as exactly `d` (`WHILE nDigit < 17 AND sResult + 0 <> d`).

`Format_Digits (d, n)`:

1. `sNumber = LOWER (CAST (ABS (d) AS CHAR))`; `sSign = '-'` if `d < 0`, else empty (36-37).
2. Split off a decimal exponent after `e` if present (47-52); note the position of the point (54-58).
3. `sDigit` = the digits without the point. `nLead` = count of leading zeros. If every digit is zero the result is `'0'` (45, 64).
4. Otherwise drop the leading zeros, pad on the right with zeros to 17 digits, and compute the power of ten of the first digit: `nExponent = nExponent + nPoint - 2 - nLead` (66-67).
5. Mantissa = first digit, point, next 16 digits, as `DECIMAL (18, 16)`, rounded to `n - 1` decimals, half away from zero (69). If rounding gives 10, mantissa becomes 1 and the exponent grows by 1 (71-75).
6. Mantissa text = that decimal with trailing zeros removed, then a trailing point removed (77).
7. Result = sign, mantissa, then nothing if the exponent is 0, else `e`, `+` for a positive exponent (a negative one carries its own `-`), the exponent in decimal (79).

`CAST (double AS CHAR)` writes the shortest digit string that reads back as the same double (inferred: MySQL; the source comment at `Format_Digits.sql:25-27` says the digits "read back as exactly d"). So the 15- and 16-digit attempts are returned only when they already are that shortest string, and the rounding in step 5 never changes a returned value. The whole rule reduces to:

> Take the shortest decimal digit string D1 D2 ... Dn (n from 1 to 17, D1 not zero, Dn not zero unless n = 1) and exponent E with value = D1.D2...Dn x 10^E that reads back as the double. Write `-` if negative, D1, then `.` and D2...Dn if n > 1, then nothing if E = 0, else `e+` and E if E > 0, else `e-` and |E|. Zero, and negative zero, is `0`.

Worked examples:

| Double | Text |
|---|---|
| 0, -0 | `0` |
| 1 | `1` |
| -1 | `-1` |
| 2.5 | `2.5` |
| 9.75 | `9.75` |
| 10 | `1e+1` |
| 150 | `1.5e+2` |
| 123.456 | `1.23456e+2` |
| 6371000 | `6.371e+6` |
| 149598023000 | `1.49598023e+11` |
| 0.5 | `5e-1` |
| 0.1 | `1e-1` |
| -0.000125 | `-1.25e-4` |
| 1/3 | `3.333333333333333e-1` |
| 0.1 + 0.2 | `3.0000000000000004e-1` |
| 134.65382385253906 | `1.3465382385253906e+2` |
| 13.596150933846705 | `1.3596150933846705e+1` |
| 129.60743890149325 | `1.2960743890149325e+2` |
| 1e21 | `1e+21` |
| 0.7071067811865476 | `7.071067811865476e-1` |

Only values from 1 up to but not including 10 in magnitude, and zero, are written without an exponent.

`Format_Double3 (x, y, z)` = `[` x `,` y `,` z `]`, no spaces (`Format_Double3.sql:34`). `Format_Double4` the same with four (`Format_Double4.sql:35`).

`Format_Float` (`Format_Float.sql`, 6 to 9 digits, compared as FLOAT) is not used by RMPObject.

### 3.2 Strings

`Format_Json_String (s)` = `JSON_QUOTE (s)` (`Format_Json_String.sql:33`): the value in double quotes with `"` written `\"`, `\` written `\\`, and (inferred: MySQL `JSON_QUOTE`) backspace, form feed, newline, carriage return and tab written `\b`, `\f`, `\n`, `\r`, `\t`, any other character below U+0020 written `\u00xx` with lower-case hex digits; `/`, U+007F and all non-ASCII characters are written as they are. A NULL string gives NULL, which makes the whole object text NULL; the columns are NOT NULL so this does not occur for stored rows.

### 3.3 Fragments

Every fragment except the head starts with comma and space, so fragments are concatenated directly.

| Function | Text | Source |
|---|---|---|
| `Format_ObjectHead (Parent_wClass, Parent_twObjectIx, Self_wClass, Self_twObjectIx, wFlags, twEventIz)` | `"ObjectHead": { "Parent": { "wClass": P, "twObjectIx": PI }, "Self": { "wClass": S, "twObjectIx": SI }, "twEventIz": E, "wFlags": F }` (no leading comma; note the argument order is flags then counter, the text order is counter then flags) | `Format_ObjectHead.sql:38-55` |
| `Format_Type_P (bType, bSubtype, bFiction, bMovable)` | `, "bType": T, "bSubtype": S, "bFiction": F, "bMovable": M` | `Format_Type_P.sql:35` |
| `Format_Name (wsName)` | `, "wsName": ` + JSON string | `Format_Name.sql:37` |
| `Format_Position (x, y, z)` | `, "dp3Position": [x,y,z]` | `Format_Transform.sql:54` |
| `Format_Rotation (x, y, z, w)` | `, "dq4Rotation": [x,y,z,w]` | `Format_Transform.sql:73` |
| `Format_Scale (x, y, z)` | `, "dd3Scale": [x,y,z]` | `Format_Transform.sql:91` |
| `Format_Bound (x, y, z)` | `, "dd3Bound": [x,y,z]` | `Format_Bound.sql:34` |
| `Format_Resource (bSubtype, qwResource, sName, sReference)`, `bSubtype <> 255` | `, "Resource": { "qwResource": Q, "sName": ` + JSON string of sName' + `, "sReference": ` + JSON string + ` }` | `Format_Resource.sql:52-65` |
| `Format_Resource`, `bSubtype = 255` | `, "sAttachment": ` + JSON string of sReference (no `Resource` member at all) | `Format_Resource.sql:54-55` |
| `Format_Change (fragment)` | the fragment with its first character (the comma) replaced by `{`, then ` }` appended: `{ "k": v, ... }` | `Format_Change.sql:33` |
| `Format_Control (Self_wClass, Self_twObjectIx, Child_wClass, Child_twObjectIx, wFlags, twEventIz)` | `{ "Self": { "wClass": S, "twObjectIx": SI }, "Child": { "wClass": C, "twObjectIx": CI }, "wFlags": F, "twEventIz": E }` | `Format_Control.sql:37-53` |

sName' (`Format_Resource.sql:41-50`): the stored `Resource_sName`, except when it starts with `~`, contains a `:` at character position n, and its length in bytes equals n + 10. Then it is `https://` + characters 2 to n-1 + `-cdn.rp1.com/sector/` + character n+1 + `/` + characters n+2 to n+4 + `/` + characters n+5 to n+7 + `/` + characters n+1 to n+10 + `.json`. Example: `~abc:0123456789` is sent as `https://abc-cdn.rp1.com/sector/0/123/456/0123456789.json`. Only the sent text changes; the stored value does not.

### 3.4 The object text (the `Object` column)

`Format_RMPObject (ix)` (`Json_RMPObject.sql:28-88`) reads the row and returns, concatenated in this order: `Format_Type_P`, `Format_Name`, `Format_Position`, `Format_Rotation`, `Format_Scale`, `Format_Bound`, `Format_Resource (Type_bSubtype, ...)`. It returns NULL if the row does not exist.

`Json_RMPObject (ix, wFlags)` (`Json_RMPObject.sql:94-130`):

```
nChildren = SELECT COUNT(*) FROM RMPObject WHERE ObjectHead_Parent_wClass = 73 AND ObjectHead_Parent_twObjectIx = ix
text      = '{ ' + Format_ObjectHead (row.Parent_wClass, row.Parent_twObjectIx, row.Self_wClass, row.Self_twObjectIx, wFlags, row.ObjectHead_twEventIz)
                 + Format_RMPObject (ix)
                 + ', "nChildren": ' + nChildren
                 + ' }'
```

The `wFlags` in the text is the argument (32 for the object asked for, 16 for a child), never the stored column. The owner is not in the text. `nChildren` counts RMPObject children only.

Example, byte for byte (the two sample rows on a new database, indexes 1 and 2; the first as result set 0, the second as its child):

```
{ "ObjectHead": { "Parent": { "wClass": 70, "twObjectIx": 1 }, "Self": { "wClass": 73, "twObjectIx": 1 }, "twEventIz": 1, "wFlags": 32 }, "bType": 1, "bSubtype": 0, "bFiction": 1, "bMovable": 0, "wsName": "My First Scene", "dp3Position": [0,0,0], "dq4Rotation": [0,0,0,1], "dd3Scale": [1,1,1], "dd3Bound": [1.5e+2,1.5e+2,1.5e+2], "Resource": { "qwResource": 0, "sName": "", "sReference": "" }, "nChildren": 1 }
```
```
{ "ObjectHead": { "Parent": { "wClass": 73, "twObjectIx": 1 }, "Self": { "wClass": 73, "twObjectIx": 2 }, "twEventIz": 0, "wFlags": 16 }, "bType": 1, "bSubtype": 0, "bFiction": 1, "bMovable": 0, "wsName": "Hello World!", "dp3Position": [0,0,0], "dq4Rotation": [0,0,0,1], "dd3Scale": [1,1,1], "dd3Bound": [1.3465382385253906e+2,1.3596150933846705e+1,1.2960743890149325e+2], "Resource": { "qwResource": 0, "sName": "", "sReference": "/objects/capsule.glb" }, "nChildren": 0 }
```

An attachment point (`Type_bSubtype = 255`) ends `..., "dd3Bound": [..], "sAttachment": "<reference>", "nChildren": 0 }`.

In an acknowledgement this text is the value of a JSON string: `{"nResult":0,"aResultSet":[[{"Object":"{ \"ObjectHead\": { ... }"}],[{"Object":"..."}]]}`.

### 3.5 The event text (the row `etl_Events` selects)

`Procedures/ETL/etl_Events.sql:48-58`:

```
'{ ' + '"sType": ' + '"' + sType + '"' + ', "pControl": ' + Format_Control (...) + ', "pObject": ' + sJSON_Object + ', "pChild": ' + sJSON_Child + ', "pChange": ' + sJSON_Change + ' }'
```

`sType` is not escaped (it is always one of the fixed words). Example, a rename of object 2 whose counter was 0:

```
{ "sType": "NAME", "pControl": { "Self": { "wClass": 73, "twObjectIx": 2 }, "Child": { "wClass": 0, "twObjectIx": 0 }, "wFlags": 16, "twEventIz": 0 }, "pObject": { "wsName": "Second" }, "pChild": { }, "pChange": { } }
```

Events an RMPObject action can queue:

| sType | Self | Child | wFlags | twEventIz | pObject | pChild | pChange |
|---|---|---|---|---|---|---|---|
| `NAME` | (73, ix) | (0, 0) | 16 | counter of ix before the change | `{ "wsName": "..." }` | `{ }` | `{ }` |
| `TYPE` | (73, ix) | (0, 0) | 16 | same | `{ "bType": T, "bSubtype": S, "bFiction": F, "bMovable": M }` | `{ }` | `{ }` |
| `RESOURCE` | (73, ix) | (0, 0) | 16 | same | `{ "Resource": { "qwResource": Q, "sName": "...", "sReference": "..." } }`, or `{ "sAttachment": "..." }` when the object's stored subtype is 255 | `{ }` | `{ }` |
| `TRANSFORM` | (73, ix) | (0, 0) | 16 | same | `{ "dp3Position": [x,y,z], "dq4Rotation": [x,y,z,w], "dd3Scale": [x,y,z] }` | `{ }` | `{ }` |
| `BOUND` | (73, ix) | (0, 0) | 16 | same | `{ "dd3Bound": [x,y,z] }` | `{ }` | `{ }` |
| `RMPOBJECT_OPEN` | (parent class, parent ix) | (73, child ix) | 1 | counter of the parent before the change | `{ }` | `{ "bType": .., "bSubtype": .., "bFiction": .., "bMovable": .., "wsName": "..", "dp3Position": [..], "dq4Rotation": [..], "dd3Scale": [..], "dd3Bound": [..], "Resource": { .. } }` (the child's `Format_RMPObject`, no head, no `nChildren`) | `{ }` |
| `RMPOBJECT_CLOSE` | (parent class, parent ix) | (73, child ix) | 2 | counter of the parent before the change | `{ }` | `{ }` | `{ }` |

There is no `OWNER` event (section 6.5). The values in the attribute events are the procedure's arguments formatted by the same functions, not a re-read of the row; for `RESOURCE` the subtype is read from the row.

### 3.6 What goes on the wire for an event

The service does `JSON.parse` on the event text and emits the resulting object as `refresh` (`svc/utils.js:140-145`). Socket.IO serialises it again (inferred: `JSON.stringify`), so on the wire an event has no spaces, the same key order, and numbers in JavaScript form: `[1.5e+2,1.5e+2,1.5e+2]` in the database text is `[150,150,150]` on the wire. The example of 3.5 is sent as

```
42["refresh",{"sType":"NAME","pControl":{"Self":{"wClass":73,"twObjectIx":2},"Child":{"wClass":0,"twObjectIx":0},"wFlags":16,"twEventIz":0},"pObject":{"wsName":"Second"},"pChild":{},"pChange":{}}]
```

`Object` text in acknowledgements and in `recover` is not parsed; it keeps every space and the `e+2` forms.

---

## 4. Shared procedures

### 4.1 `Procedures/call_Error.sql:25-39`

`call_Error (IN dwError INT, IN sError VARCHAR(255), INOUT nError INT)`: `nError = IFNULL (nError, 0)`; insert `(dwError, sError)` into `Error`; `nError = nError + 1`. Three arguments are required.

### 4.2 `Procedures/ETL/call_Event_Push.sql:29-41`

`call_Event_Push (OUT bError INT)`: copies every row of `Event` into `RMEvent` in `nOrder` order (so `twEventIx` rises in the order the events were queued); `bError = IF (ROW_COUNT () > 0, 0, 1)`. Zero events is reported as an error (section 8, item B1).

### 4.3 `Procedures/ETL/etl_Events.sql:29-75`

`etl_Events (OUT bError INT)`, called by the service about once a second:

1. `CREATE TEMPORARY TABLE Events (twEventIx BIGINT)`.
2. `START TRANSACTION`.
3. Insert into `Events` the 100 lowest `twEventIx` of `RMEvent`.
4. Result set 1: one column `Object` (section 3.5) for those rows, `ORDER BY e.twEventIx`.
5. Delete those rows from `RMEvent`.
6. Result set 2: `SELECT COUNT(*) AS nCount FROM RMEvent` (what is left).
7. `COMMIT`; drop `Events`; `bError = 0`.

An event is delivered once; reading it deletes it.

---

## 5. RMPObject helper procedures (`Procedures/RMPObject/`)

### 5.1 `call_RMPObject_Event (IN twRMPObjectIx, OUT twEventIz, OUT bError)` (`:25-44`)

Reads `ObjectHead_twEventIz` of the row into `twEventIz`, then `UPDATE ... SET ObjectHead_twEventIz = ObjectHead_twEventIz + 1`; `bError = 0` if one row. The value returned and put in the event is the counter before the increment.

### 5.2 `call_RMPObject_Log (IN bOp, IN sIPAddress VARCHAR(16), IN twRPersonaIx, IN twRMPObjectIx, OUT bError)` (`:25-41`)

`dwIPAddress = IPstob (sIPAddress)` = `UNHEX (HEX (INET_ATON (sIPAddress)))` (`Functions/IPstob.sql:32`); inserts `(bOp, dwIPAddress, twRPersonaIx, twRMPObjectIx)` into `RMPObjectLog`; `bError = 0` if one row. A text that `INET_ATON` cannot read gives NULL and the insert fails with an SQL error (inferred), which the service reports as `-1`. An address whose first octet is 0 is stored with its bytes shifted left and a zero byte at the end (inferred: `HEX` drops leading zero bytes); `0.0.0.0` is stored as four zero bytes.

### 5.3 `call_RMPObject_Select (IN nResultSet INT)` (`:25-36`)

`SELECT Json_RMPObject (x.ObjectHead_Self_twObjectIx, IF (nResultSet = 0, 32, 16)) AS Object FROM Results AS x WHERE x.nResultSet = nResultSet`. No `ORDER BY`; rows come in the order they were put in `Results` (inferred).

### 5.4 `call_RMPObject_Validate (IN twRPersonaIx, IN twRMPObjectIx, OUT ObjectHead_Parent_wClass, OUT ObjectHead_Parent_twObjectIx, INOUT nError)` (`:25-62`)

Reads: `Admin` (is `twRPersonaIx` in it), then the object's parent class and index. Then exactly one of, first match wins:

| Order | Condition | Error |
|---|---|---|
| 1 | `twRPersonaIx <= 0` | `1`, `twRPersonaIx is invalid` |
| 2 | `twRMPObjectIx <= 0` | `2`, `twRMPObjectIx is invalid` |
| 3 | object row not found | `3`, `twRMPObjectIx is unknown` |
| 4 | persona not in `Admin` | `4`, `Invalid rights` |

A socket that has not logged in has persona 0, so every write answers `{ nResult: -2, aResultSet: [[{ dwError: 1, sError: 'twRPersonaIx is invalid' }]] }`.

### 5.5 Attribute validators

All take `(ObjectHead_Parent_wClass, ObjectHead_Parent_twObjectIx, twRMPObjectIx, <values>, INOUT nError)`. Inside one validator the checks are independent `IF`s unless written as "else"; every failing check adds a row (errors accumulate). Every error number is `21`.

`call_RMPObject_Validate_Name` (`:25-38`): `Name_wsRMPObjectId IS NULL` -> `Name_wsRMPObjectId is NULL`. Nothing else; an empty name is accepted; names need not be unique.

`call_RMPObject_Validate_Owner` (`:25-41`): NULL -> `Owner_twRPersonaIx is NULL`; else not between 1 and 0x0000FFFFFFFFFFFC (281474976710652) -> `Owner_twRPersonaIx is invalid`.

`call_RMPObject_Validate_Resource` (`:25-50`), three independent checks: `Resource_qwResource is NULL`, `Resource_sName is NULL`, `Resource_sReference is NULL`.

`call_RMPObject_Validate_Transform` (`:25-91`), ten independent checks in this order, each "NULL or not equal to itself": `Transform_Position_dX is NULL or NaN`, `Transform_Position_dY is NULL or NaN`, `Transform_Position_dZ is NULL or NaN`, `Transform_Rotation_dX is NULL or NaN`, `Transform_Rotation_dY is NULL or NaN`, `Transform_Rotation_dZ is NULL or NaN`, `Transform_Rotation_dW is NULL or NaN`, `Transform_Scale_dX is NULL or NaN`, `Transform_Scale_dY is NULL or NaN`, `Transform_Scale_dZ is NULL or NaN`. No check of quaternion length, scale sign or position against any bound (the place for it is an empty block, 86-90).

`call_RMPObject_Validate_Bound` (`:25-66`), for X then Y then Z: NULL or NaN -> `Bound_dX is NULL or NaN`; else `< 0` -> `Bound_dX is invalid` (and the same with `dY`, `dZ`). Zero is accepted. No check against parent or children (empty block, 60-65).

`call_RMPObject_Validate_Type` (`:25-114`). Reads first: if the given parent class is 72, the parent RMTObject's `Type_bType`; if 73, the parent RMPObject's type and subtype (unused); if `twRMPObjectIx > 0`, the object's own type and subtype. Then, in this order:

| Order | Condition | Message |
|---|---|---|
| 1 | `Type_bType IS NULL` | `Type_bType is NULL` |
| 2 | `Type_bSubtype IS NULL` | `Type_bSubtype is NULL` |
| 2, else | `twRMPObjectIx > 0` and exactly one of (new subtype = 255), (stored subtype = 255) | `Type_bSubtype can't change to or from 255` |
| 3 | `Type_bFiction IS NULL` | `Type_bFiction is NULL` |
| 3, else | not 0 or 1 | `Type_bFiction is invalid` |
| 4 | `Type_bMovable IS NULL` | `Type_bMovable is NULL` |
| 4, else | not 0 or 1 | `Type_bMovable is invalid` |
| 5 | parent class is 72 and the parent's `Type_bType <> 11` | `Parent's Type_bType must be equal to PARCEL when its parent's class is RMTOBJECT` |

`Type_bType` has no range check. The two comparisons with the parent's type for a class-73 parent are commented out (105-112).

Values that do not fit the parameter type (a name over 48 characters, a reference over 128, a type above 255 or below 0, a non-numeric string for a number) raise an SQL error before the procedure body runs (inferred: strict SQL mode, the MySQL default), so nothing is left behind and the acknowledgement is `{ nResult: -1, aResultSet: [] }`. The trees set no SQL mode.

### 5.6 `call_RMPObject_Event_*` (attribute events)

`call_RMPObject_Event_Name` (`:25-69`), `_Type` (`:25-75`), `_Resource` (`:25-76`), `_Transform` (`:25-95`), `_Bound` (`:25-73`) have one shape:

1. `call_RMPObject_Event` (5.1): counter read, counter + 1.
2. `UPDATE RMPObject` setting the attribute columns from the arguments; one row or `bError = 1`.
3. Insert one row in `Event` as in the table of 3.5; one row or `bError = 1`.

`call_RMPObject_Event_Owner` (`:26-38`) only updates `Owner_twRPersonaIx`. It does not touch the counter and queues nothing (source comment: "The owner is not sent to the client, so a change of owner queues no event.").

### 5.7 `call_RMPObject_Event_RMPObject_Open (IN twRMPObjectIx, <22 attribute values>, INOUT twRMPObjectIx_Open, OUT bError, IN bReparent)` (`:25-97`)

1. `call_RMPObject_Event (twRMPObjectIx)`: the parent's counter read and + 1.
2. If `bReparent = 0`: insert the new row: parent `(73, twRMPObjectIx)`, `ObjectHead_Self_wClass` 73, `ObjectHead_twEventIz` 0, `ObjectHead_wFlags` 32, the 22 values; `twRMPObjectIx_Open = LAST_INSERT_ID ()`. If `bReparent <> 0`: no insert; `twRMPObjectIx_Open` is the caller's value.
3. Insert the `RMPOBJECT_OPEN` event (3.5), whose `pChild` is `Format_Change (Format_RMPObject (twRMPObjectIx_Open))`, read back from the row.

### 5.8 `call_RMPObject_Event_RMPObject_Close (IN twRMPObjectIx, IN twRMPObjectIx_Close, OUT bError, IN bReparent)` (`:25-75`)

1. Create `PObject`.
2. `call_RMPObject_Event (twRMPObjectIx)`: the parent's counter read and + 1.
3. If ok and `bReparent = 0`: `call_RMPObject_Delete_Descendants (twRMPObjectIx_Close)`.
4. If ok: insert the `RMPOBJECT_CLOSE` event.
5. Drop `PObject`.

### 5.9 `call_RMPObject_Delete_Descendants (IN twRMPObjectIx, OUT bError)` (`:25-93`)

* Argument not NULL: fill `PObject` with the object itself (class 73, that index) and, recursively, every RMPObject whose parent is `(73, a row already in the set)`. Delete all of them from `RMPObject` in one statement. `bError = 0` if at least 1 row was deleted, else 1.
* Argument NULL (used when a terrestrial or celestial subtree is deleted): fill `PObject` with every RMPObject whose parent is `(72, an index in the caller's temporary table TObject)` and all their RMPObject descendants; delete them; any count is success.

Descendants get no event of their own, no log row, and their old log rows stay.

---

## 6. The actions

### 6.0 The attribute setter skeleton

`set_RMPObject_Bound`, `_Name`, `_Owner`, `_Resource`, `_Transform`, `_Type` are one text with the attribute parts swapped (line numbers below are those of `set_RMPObject_Bound.sql`; `_Name` and `_Owner` are 2 lines earlier, `_Resource` the same, `_Transform` 7 later, `_Type` 1 later).

Signature: `(IN sIPAddress VARCHAR(16), IN twRPersonaIx BIGINT, IN twRMPObjectIx BIGINT, <attribute values>, OUT nResult INT)`.

In order:

1. Create `Error` and `Event` (46-67).
2. `twRPersonaIx = IFNULL (twRPersonaIx, 0)`, `twRMPObjectIx = IFNULL (twRMPObjectIx, 0)` (69-70).
3. `START TRANSACTION` (72).
4. `call_RMPObject_Validate` (74). One error at most; stop on error.
5. The attribute validator with the object's real parent class and index (77). Errors accumulate; stop if any.
6. `call_RMPObject_Event_<Attr>` (82). On `bError`: `call_Error (-1, 'Failed to update RMPObject', nError)` (87).
7. `call_RMPObject_Log (<op>, sIPAddress, twRPersonaIx, twRMPObjectIx)` (95). On failure: `call_Error (-8, 'Failed to log action', nError)` (106).
8. `call_Event_Push` (98). On failure: `call_Error (-9, 'Failed to push events', nError)` (103).
9. Success: `COMMIT`. Otherwise `SELECT dwError, sError FROM Error;` then `ROLLBACK` (110-117).
10. Drop `Error`, `Event`; `nResult = bCommit - 1 - nError` (119-122).

Writes on success, in order: `RMPObject.ObjectHead_twEventIz + 1`; the attribute columns; `RMPObjectLog` + 1 row; `RMEvent` + 1 row.
Acknowledgement on success: `{ nResult: 0, aResultSet: [] }`. On a check failure: `{ nResult: -1 - k, aResultSet: [[ { dwError, sError }, ... k rows ]] }`.

### 6.1 `RMPObject:name` -> `set_RMPObject_Name (sIPAddress, twRPersonaIx, twRMPObjectIx, Name_wsRMPObjectId VARCHAR(48), OUT nResult)`

Checks: 5.4, then `call_RMPObject_Validate_Name`. Log op 1. Event `NAME`, `pObject` = `{ "wsName": <JSON string of the argument> }`.

### 6.2 `RMPObject:type` -> `set_RMPObject_Type (..., Type_bType, Type_bSubtype, Type_bFiction, Type_bMovable TINYINT UNSIGNED, OUT nResult)`

Checks: 5.4, then `call_RMPObject_Validate_Type` with the object's own parent (so a child of a terrestrial object fails check 5 unless that parent is a parcel). Log op 2. Event `TYPE`.

### 6.3 `RMPObject:resource` -> `set_RMPObject_Resource (..., Resource_qwResource BIGINT, Resource_sName VARCHAR(48), Resource_sReference VARCHAR(128), OUT nResult)`

Checks: 5.4, then `call_RMPObject_Validate_Resource`. Log op 4. Event `RESOURCE`; its `pObject` is `Format_Change (Format_Resource (<stored Type_bSubtype>, <arguments>))`.

### 6.4 `RMPObject:transform` -> `set_RMPObject_Transform (..., 10 DOUBLE, OUT nResult)`

Checks: 5.4, then `call_RMPObject_Validate_Transform`. Log op 5. Event `TRANSFORM` with position, rotation and scale in that order. Children are not moved or told; their transforms are relative to the parent and stay as stored.

### 6.5 `RMPObject:owner` -> `set_RMPObject_Owner (..., Owner_twRPersonaIx BIGINT, OUT nResult)`

Checks: 5.4, then `call_RMPObject_Validate_Owner`.

Literal behaviour: `call_RMPObject_Event_Owner` updates the owner and queues no event; the log row (op 3) is written; `call_Event_Push` finds no events and reports failure; error `-9`, `Failed to push events`; everything is rolled back. Every otherwise valid call answers `{ nResult: -2, aResultSet: [[ { dwError: -9, sError: 'Failed to push events' } ]] }` and the owner does not change.

Intended behaviour (section 8, item B1): owner updated, log row op 3 written, counter unchanged, no event, `{ nResult: 0, aResultSet: [] }`.

### 6.6 `RMPObject:bound` -> `set_RMPObject_Bound (..., Bound_dX, Bound_dY, Bound_dZ DOUBLE, OUT nResult)`

Checks: 5.4, then `call_RMPObject_Validate_Bound`. Log op 8. Event `BOUND`.

### 6.7 `RMPObject:rmpobject_open` -> `set_RMPObject_RMPObject_Open` (`:25-152`)

Signature: `(sIPAddress, twRPersonaIx, twRMPObjectIx, Name_wsRMPObjectId VARCHAR(48), Type_bType, Type_bSubtype, Type_bFiction, Type_bMovable TINYINT UNSIGNED, Owner_twRPersonaIx BIGINT, Resource_qwResource BIGINT, Resource_sName VARCHAR(48), Resource_sReference VARCHAR(128), 10 transform DOUBLE, 3 bound DOUBLE, OUT nResult INT)`. `twRMPObjectIx` is the parent.

In order:

1. Create `Error`, `Event`; IFNULL the persona and the parent index to 0; `START TRANSACTION` (68-94).
2. `call_RMPObject_Validate` on the parent (96): persona valid, parent exists, persona is admin. Stop on error.
3. All six validators run, each with parent `(73, twRMPObjectIx)` and object index 0, in this order (99-104): Name, Type, Owner, Resource, Transform, Bound. Their errors accumulate across validators. With object index 0 the "to or from 255" check does not apply, and with parent class 73 the parcel check does not apply, so a physical object accepts a child of any type and subtype.
4. `call_RMPObject_Event_RMPObject_Open (..., bReparent 0)` (109): parent counter + 1; insert the child row; queue `RMPOBJECT_OPEN`. On failure `call_Error (-1, 'Failed to insert RMPObject', nError)` (116).
5. `SELECT twRMPObjectIx_Open AS twRMPObjectIx;` (112): the result set.
6. Log: op 16, `twRMPObjectIx` = the parent (124). Then `call_Event_Push`. Failures `-8`, `-9` as in 6.0.
7. `COMMIT`, or error set and `ROLLBACK`; drop tables; `nResult = bCommit - 1 - nError`.

Writes on success, in order: parent `ObjectHead_twEventIz + 1`; new `RMPObject` row (counter 0, flags 32, next AUTO_INCREMENT index); `RMPObjectLog` + 1; `RMEvent` + 1.
Acknowledgement on success: `{ nResult: 0, aResultSet: [[ { twRMPObjectIx: <new index> } ]] }`.
The parent's `nChildren` in later reads is one more. The new child's own counter starts at 0.

### 6.8 `RMPObject:rmpobject_close` -> `set_RMPObject_RMPObject_Close (sIPAddress, twRPersonaIx, twRMPObjectIx, twRMPObjectIx_Close BIGINT, bDeleteAll TINYINT UNSIGNED, OUT nResult)` (`:25-139`)

In order:

1. Create tables; IFNULL persona, `twRMPObjectIx`, `twRMPObjectIx_Close`, `bDeleteAll` to 0; `START TRANSACTION` (48-76).
2. `call_RMPObject_Validate` on `twRMPObjectIx` (78). Stop on error.
3. Count the RMPObject children of `twRMPObjectIx_Close` (81-85). Then one of: `twRMPObjectIx_Close <= 0` -> `5`, `twRMPObjectIx_Close is invalid`; else `bDeleteAll = 0` and the count is above 0 -> `6`, `twRMPObjectIx_Close is not empty` (87-93).
4. `call_RMPObject_Event_RMPObject_Close (twRMPObjectIx, twRMPObjectIx_Close, bError, 0)` (98): counter of `twRMPObjectIx` + 1; delete the closed object and all its RMPObject descendants; queue one `RMPOBJECT_CLOSE` with Self `(73, twRMPObjectIx)`, Child `(73, twRMPObjectIx_Close)`. On failure `call_Error (-1, 'Failed to delete RMPObject', nError)` (103); this is what a `twRMPObjectIx_Close` that does not exist gets (nothing deleted): `{ nResult: -2, aResultSet: [[ { dwError: -1, sError: 'Failed to delete RMPObject' } ]] }`.
5. Log op 17 with `twRMPObjectIx` = the parent; push; commit or roll back; `nResult`.

Acknowledgement on success: `{ nResult: 0, aResultSet: [] }`.
Descendants: with `bDeleteAll` not 0 the whole subtree is deleted in one statement; one event, for the closed object only. With `bDeleteAll = 0` the object must have no RMPObject children.
Not checked: that `twRMPObjectIx_Close` is a child of `twRMPObjectIx` (section 8, item U1).

### 6.9 `RMPObject:parent` -> `set_RMPObject_Parent (sIPAddress, twRPersonaIx, twRMPObjectIx, wClass SMALLINT, twObjectIx BIGINT, OUT nResult)` (`:27-275`)

`twRMPObjectIx` is the object moved; `(wClass, twObjectIx)` is the new parent.

In order:

1. Create `Error`, `Event`; IFNULL persona and `twRMPObjectIx` to 0 (76-100).
2. `GET_LOCK ('parent', 10)` (102): a server-wide named lock, waited for up to 10 seconds; the result is not looked at, so after a timeout the procedure goes on without the lock.
3. `START TRANSACTION` (104).
4. `call_RMPObject_Validate` on the moved object (106); it returns the current parent. Stop on error.
5. One of, first match wins (110-133), all error number `99`:
   * new parent equals current parent -> `The new parent is the same as the current parent`
   * `wClass = 70` and no such RMRoot -> `twObjectIx is invalid`
   * `wClass = 72` and no such RMTObject -> `twObjectIx is invalid`
   * `wClass = 73` and no such RMPObject -> `twObjectIx is invalid`
   * any other `wClass` (71 included, NULL included) -> `wClass is invalid`
6. Read all 22 attribute values of the moved object (138-183), then `call_RMPObject_Validate_Type (wClass, twObjectIx, twRMPObjectIx, <its own type values>)` (185): with the object's own values only check 5 can fail, so the one new rule is "a terrestrial parent must be a parcel".
7. Close on the old parent, with `bReparent = 1` (190-201): `call_RMRoot_Event_RMPObject_Close`, `call_RMTObject_Event_RMPObject_Close` or `call_RMPObject_Event_RMPObject_Close` by the old parent's class: old parent's counter + 1, nothing deleted, `RMPOBJECT_CLOSE` queued with Self = old parent, Child `(73, twRMPObjectIx)`.
8. `UPDATE RMPObject SET ObjectHead_Parent_wClass = wClass, ObjectHead_Parent_twObjectIx = twObjectIx` for the moved object (205-208).
9. Open on the new parent, with `bReparent = 1` and `twRMPObjectIx_Open` = the moved object (214-225): new parent's counter + 1, nothing inserted, `RMPOBJECT_OPEN` queued with Self = new parent, Child `(73, twRMPObjectIx)`, `pChild` = the moved object's `Format_RMPObject`.
10. Log op 18 with `twRMPObjectIx` = the moved object (245); push (248); `-8` / `-9` as in 6.0.
11. `COMMIT`, or error set and `ROLLBACK` (260-267). `RELEASE_LOCK ('parent')` (269). Drop tables; `nResult = bCommit - 1 - nError`.

Writes on success, in order: old parent counter + 1; moved row's two parent columns; new parent counter + 1; `RMPObjectLog` + 1; `RMEvent` + 2 (close first, then open).
Acknowledgement on success: `{ nResult: 0, aResultSet: [] }`.
The moved object's own counter does not change. Its transform is not changed. Its descendants are not touched: they still point at it and move with it.
Not checked: that the new parent is not the object itself or one of its descendants (section 8, item U2).
The failure branches at 231, 234 and 237 cannot run as written (section 8, item B3).

### 6.10 `RMPObject:update` -> `get_RMPObject_Update (sIPAddress, twRPersonaIx, twRMPObjectIx, OUT nResult BIGINT)` (`:25-102`)

Also what `subscribe` runs for class 73 (`service.md` section 2).

1. Create `Error`, `Results`; IFNULL persona and index to 0 (37-52).
2. Two independent checks (both can fire): `twRPersonaIx < 0` -> `1`, `Session is invalid`; `twRMPObjectIx <= 0` -> `2`, `PObject is invalid` (54-62). Persona 0 (not logged in) is accepted: reads need no login and no rights.
3. If no error: put the object in `Results` as set 0. If one row went in: put its children in as set 1 — RMPObject rows whose parent class equals the object's class (73) and whose parent index is the object — `ORDER BY ObjectHead_Self_twObjectIx ASC`; then `call_RMPObject_Select (0)`, `call_RMPObject_Select (1)`. If no row went in: `3`, `PObject does not exist` (64-90).
4. On failure `SELECT dwError, sError FROM Error;` (92-95). Drop tables. `nResult = bCommit - 1 - nError`.

Success: `{ nResult: 0, aResultSet: [ [ { Object: "<text, wFlags 32>" } ], [ { Object: "<child text, wFlags 16>" }, ... ] ] }`. The second set is always there, empty for a leaf. Children are in rising index order. Grandchildren are not included; each child's `nChildren` tells whether it has any.
Failure examples: unknown index `{ nResult: -2, aResultSet: [[ { dwError: 3, sError: 'PObject does not exist' } ]] }`; index 0 or NULL `{ nResult: -2, aResultSet: [[ { dwError: 2, sError: 'PObject is invalid' } ]] }`.
No counter, log or event is written.

### 6.11 REST `update` -> `get_RMPObject (sIPAddress, twRMPObjectIx, OUT nResult BIGINT)` (`:25-90`)

1. Create `Error`, `Results`.
2. Read the object's `Type_bType`; if none, `bError = 1` (56-63). No error row is written.
3. If found: set 0 = the object; set 1 = RMPObject rows with parent `(73, the object)`, no `ORDER BY` (rising index in practice, inferred); `call_RMPObject_Select (0)`, `(1)`.
4. Drop tables; `nResult = bCommit - bError - 1`.

Success: the same two result sets as 6.10, `nResult` 0. Unknown, zero or NULL index: `{"nResult":-2,"aResultSet":[]}` (no error set). The `Error` table is created and never selected.

### 6.12 `RMPObject:info`

No database access. See `service.md` section 3: with the stock settings it always answers `{ nResult: -2 }`.

---

## 7. Appendix: other classes that touch RMPObject

### 7.1 Called by `set_RMPObject_Parent`

`Procedures/RMRoot/call_RMRoot_Event.sql:25-44` and `Procedures/RMTObject/call_RMTObject_Event.sql:25-44`: the same as 5.1 on `RMRoot` / `RMTObject`.

`Procedures/RMRoot/call_RMRoot_Event_RMPObject_Close.sql:25-75` and `Procedures/RMTObject/call_RMTObject_Event_RMPObject_Close.sql:25-75`: the same as 5.8 with the parent's counter in its own table and event Self `(70, root)` / `(72, terrestrial)`.

`Procedures/RMRoot/call_RMRoot_Event_RMPObject_Open.sql` and `Procedures/RMTObject/call_RMTObject_Event_RMPObject_Open.sql` (both `:25-97`): the same as 5.7; the inserted row's parent is `(70, root)` / `(72, terrestrial)`, and the event Self likewise. sType `RMPOBJECT_OPEN`, wFlags 1, Child `(73, new or moved index)`.

### 7.2 Other makers and deleters of RMPObject rows (actions of other handlers, listed for completeness)

* `RMRoot:rmpobject_open` -> `set_RMRoot_RMPObject_Open`, `RMTObject:rmpobject_open` -> `set_RMTObject_RMPObject_Open`: the text of 6.7 with the parent validated by `call_RMRoot_Validate` / `call_RMTObject_Validate`, the six RMPObject validators called with parent class 70 / 72, the log written to the parent class's log table with op 16. Under a terrestrial parent check 5 of the type validator applies: the parent must be a parcel.
  (`set_RMTObject_RMPObject_Open` was compared line by line with 6.7; `set_RMRoot_RMPObject_Open` only for its validator calls, lines 99-100.)
* `RMRoot:rmpobject_close` -> `set_RMRoot_RMPObject_Close`, `RMTObject:rmpobject_close` -> `set_RMTObject_RMPObject_Close`: as 6.8 on those parents (inferred from the event procedures of 7.1; the two setters were not read line by line for this file).
* Closing a terrestrial or celestial object deletes the RMPObjects under the deleted terrestrial objects through `call_RMPObject_Delete_Descendants (NULL)` (`Procedures/RMRoot/call_RMRoot_Event_RMCObject_Close.sql:70`, `call_RMRoot_Event_RMTObject_Close.sql:59`, `Procedures/RMCObject/call_RMCObject_Event_RMCObject_Close.sql:69`, `call_RMCObject_Event_RMTObject_Close.sql:60`, `Procedures/RMTObject/call_RMTObject_Event_RMTObject_Close.sql:60`).
* `set_RMTObject_Fabric_*` and `set_RMTObject_Campus_*` exist in the database and have no service action; not examined here.

---

## 8. Plainly broken

For each: what happens as written, what was evidently intended, the evidence. Implement the intended behaviour.

**B1. Changing an owner always fails.**
Literal: `call_RMPObject_Event_Owner` queues no event (`call_RMPObject_Event_Owner.sql:25-37`), and `call_Event_Push` treats "no rows copied" as failure (`ETL/call_Event_Push.sql:40`, `ROW_COUNT () > 0`). `set_RMPObject_Owner` therefore always ends `{ nResult: -2, aResultSet: [[{ dwError: -9, sError: 'Failed to push events' }]] }` and rolls back.
Intended: the owner is stored, the log row (op 3) is written, the counter does not move, no event is queued, `{ nResult: 0, aResultSet: [] }`.
Evidence: the source comment "a change of owner queues no event"; `Docs/RMPObject-Call.md:89` "no event is recorded and `ObjectHead_twEventIz` does not advance"; `Docs/Event-System.md:97` "The owner is not sent to clients, so a change of owner records no event and does not advance `ObjectHead_twEventIz`"; `Docs/Core-Concepts.md:183` "(`_Owner` records no event)"; the SQL Server `call_Event_Push` succeeds with no rows (`SQL_Server/Procedures/ETL/call_Event_Push.sql:41`, `IIF (@@ERROR = 0, 0, 1)`).
Specification of the intent: `call_Event_Push` succeeds when there is nothing to push. This changes no other RMPObject action, because every other one queues at least one event before it pushes.

**B2. Strings are stored with the service's escape characters in them.**
Literal: the service turns `'` into `''`, `\` into `\\` and `"` into `\"` and then binds the result through a placeholder, so the database stores the changed text (`service.md` section 4.3). In version-003 the database escapes strings itself with `JSON_QUOTE`, so a name sent as `say "hi"` is stored as `say \"hi\"` and sent to every client as the JSON string `"say \\\"hi\\\""`, which reads back as `say \"hi\"`. `O'Brien` comes back as `O''Brien`.
Intended (inferred): a client reads back the string it sent, less the removed control characters.
Evidence: `Functions/Format_Json_String.sql:25` "s as a JSON string: in quotes, with quotes, backslashes and control characters escaped" — the database now does the JSON escaping that on main only the stored backslashes provided; the escaping in the adapter predates it and is unchanged since main.
Specification of the intent: remove characters U+0000 to U+001F and U+007F to U+009F; store the rest unchanged; write it with the JSON string rule of 3.2. Whether the removal of control characters is itself wanted cannot be determined from the sources; it is an explicit step in the adapter, so keep it.

**B3. Three failure branches of `set_RMPObject_Parent` call `call_Error` with two arguments.**
Literal: `call_Error (-3, 'Failed to update new parent')` (`set_RMPObject_Parent.sql:231`), `call_Error (-2, 'Failed to update RMPObject')` (234), `call_Error (-1, 'Failed to update old parent')` (237). `call_Error` has three parameters (`call_Error.sql:25-30`), so reaching any of them is an SQL error (inferred: wrong number of arguments): the procedure stops with the transaction open, the lock held and the temporary tables left, and the service answers `{ nResult: -1, aResultSet: [] }`.
Intended: an error row with that number and text, and a rollback.
Evidence: every sibling passes `nError` (for example `set_RMPObject_Bound.sql:87`); the SQL Server text has the same two-argument calls but its `call_Error` has a default for the third (`SQL_Server/Procedures/call_Error.sql:28`).
Specification of the intent: error row `(-3 | -2 | -1, text)`, rollback, lock released, `aResultSet: [[{ dwError, sError }]]`. `nResult`: `-2` if the count is passed as in the MySQL siblings; the SQL Server text would give `-1` because its count is not passed back. The vendor's documentation settles it for MySQL: the documented pattern is `CALL call_Error (2, 'Root is invalid', nError);` and `SET nResult = bCommit - 1 - nError;` (`Docs/Core-Concepts.md:242`, `:256`), with "If the work did not complete, return the Error rows as a result set and roll back" (`:203`). So: the count is passed, `nResult` is `-2`. The SQL Server text of the third message is `Failed to delete from old parent` (`SQL_Server/Procedures/RMPObject/set_RMPObject_Parent.sql:178`).
These branches are reached only if a counter update, the row update or an event insert fails, which does not happen with valid data, so the choice is not observable in normal use.

**B4. `bError` is not initialised in `set_RMPObject_Parent`.**
Literal: `DECLARE bError INT;` (45). If the old parent's class is none of 70, 72, 73 the code records `99`, `Internal error` (200) and then tests `IF bError = 0` (203) on a NULL, which is not true, and falls into the broken branch of B3. The same at 224.
Intended: error `99`, `Internal error`, rollback, `nResult -2`.
Not reachable with rows made by the procedures (a parent class is always 70, 72 or 73).

**B5. The result of `GET_LOCK` is ignored.**
Literal: after waiting 10 seconds without getting the lock the re-parent goes on unlocked (`set_RMPObject_Parent.sql:102`).
Intended (inferred): re-parent operations run one at a time. Implement them serially; then the timeout cannot occur.

**B6. Stale comments and unused things** (no behaviour): the `bOp` list in `Tables/RMPObject.sql:81-93`; the `RMPType` table (read by nothing); the `Error` table in `get_RMPObject` (never selected); `Parent_bSubtype`, `Self_bType` in the type validator (read and unused).

Places where the code does something questionable and the intent cannot be determined (reproduce the literal behaviour, or decide):

**U1. `rmpobject_close` does not check that the closed object is a child of the named parent.** Any existing RMPObject index is deleted with its subtree, and the close event is queued on `twRMPObjectIx` whether or not it was the parent. The SQL Server text is the same. An object can also close itself. The documentation names the arguments "Parent object index" and "Child object to delete" and says the procedure "Deletes a physical child object" (`Docs/RMPObject-Set.md:390`, `:398-399`), and that an event "is about the parent (Self) and names the child that was added or removed" (`Docs/Event-System.md:113`). So the stated intent is that the closed object is a child of the named parent. No document states a check, an error number or a message for the other case; what to answer then stays undetermined (section 11).

**U2. `parent` does not check for cycles.** (Measured, `measured.md`: an object made its own ancestor can never be closed afterwards. The close answers `-1`.) The new parent may be the object itself or one of its descendants; the object and its subtree then hang from themselves and are reachable from no root. The SQL Server text is the same. No document mentions cycles. The documentation does state a type rule that would exclude them if it were enforced (section 11, D1), and the code does not enforce it.

**U3. A missing object on REST `update`** answers `-2` with no error row, unlike the Socket.IO form, which gives error 3.

**U4. Type values are not checked against `RMPType`.**

---

## 9. Changed since main

Compared with the `main` tree the earlier `physical.md` described (`stock/db`):

Text shape (all new):
* The object text is flat. Old: `{ "pObjectHead": { "wClass_Parent", "twParentIx", "wClass_Object", "twObjectIx", "wFlags", "twEventIz" }, "twRMPObjectIx": n, "pName": { "wsRMPObjectId": ".." }, "pType": { .. }, "pOwner": { "twRPersonaIx": n }, "pResource": { .. }, "pTransform": { "Position": .., "Rotation": .., "Scale": .. }, "pBound": { "Max": [..] }, "nChildren":  n }`. New: section 3.4 — `ObjectHead` with nested `Parent` and `Self` and `twEventIz` before `wFlags`; `bType`, `bSubtype`, `bFiction`, `bMovable`, `wsName`, `dp3Position`, `dq4Rotation`, `dd3Scale`, `dd3Bound`, `Resource` or `sAttachment`, `nChildren` at the top level. `twRMPObjectIx` and the owner are no longer in the text.
* `pControl` in events is `{ "Self": { "wClass", "twObjectIx" }, "Child": { "wClass", "twObjectIx" }, "wFlags", "twEventIz" }`; it was `{ "wClass_Object", "twObjectIx", "wClass_Child", "twChildIx", "wFlags", "twEventIz" }`.
* Event `pObject` is the bare changed members (`{ "wsName": ".." }`), built with the new `Format_Change`; it was a wrapper (`{ "pName": { .. } }`).
* The open event's `pChild` is the child's flat fields read back from the row; it was six wrapped groups built from the arguments, including the owner.
* Strings are escaped by the database (`JSON_QUOTE`, new `Format_Json_String`); on main they were concatenated raw between quotes.
* Numbers: `Format_Double` is rewritten on the new `Format_Digits` (shortest digits, mantissa and exponent); on main it used `FORMAT (d, 16)` for non-integers.
* Attachment points: subtype 255 sends `sAttachment` in place of `Resource` (`Format_Resource` takes the subtype); the type validator forbids changing a subtype to or from 255.

Behaviour:
* `call_RMPObject_Event_Owner` no longer advances the counter or queues an `OWNER` event; with the unchanged `call_Event_Push` this makes `RMPObject:owner` always fail (B1). On main it worked and sent `OWNER`.
* `get_RMPObject` exists in MySQL, so `POST /rmpobject/update` works; on main the procedure was missing.
* `call_RMPObject_Select` is one call to the new `Json_RMPObject`; the child count is computed per row in the function.
* `call_RMPObject_Event_Resource` reads the stored subtype to choose `Resource` or `sAttachment`.
* Functions removed: `Format_Name_P` (and `_C`, `_T`, `_R`), `Format_Owner`. Functions added: `Format_Change`, `Format_Digits`, `Format_Json_String`, `Format_Name`, `Format_Position`, `Format_Rotation`, `Format_Scale`, `Json_RMPObject`, `Format_RMPObject`.
* Data: `Version/003-Convert_to_Z_up.sql:171-192` converts stored RMPObject rows from Y-up to Z-up: position `(x, y, z)` becomes `(x, -z, y)`, rotation `(qx, qy, qz, qw)` becomes `(qx, -qz, qy, qw)`, scale `(x, y, z)` becomes `(x, z, y)`, bound `(x, y, z)` becomes `(x, z, y)`. New rows are stored as sent.

Unchanged: tables `RMPObject`, `RMPObjectLog`, `RMEvent`, `Admin`; the `RMPType` rows; every `set_RMPObject_*` text, including the two-argument `call_Error` calls in `set_RMPObject_Parent`; the validators other than Type; `call_Error`, `call_Event_Push`, `etl_Events`; the eleven handler actions and their field lists; the error numbers and messages.

---

## 10. Checklist

Service

| File | Covered |
|---|---|
| `svc/Handlers/RMPObject.js` | covered (section 0, 6.12) |

`MySQL/Procedures/RMPObject/` (30 files)

| File | Covered |
|---|---|
| `call_RMPObject_Delete_Descendants.sql` | covered (5.9) |
| `call_RMPObject_Event.sql` | covered (5.1) |
| `call_RMPObject_Event_Bound.sql` | covered (5.6, 3.5) |
| `call_RMPObject_Event_Name.sql` | covered (5.6, 3.5) |
| `call_RMPObject_Event_Owner.sql` | covered (5.6, 6.5, B1) |
| `call_RMPObject_Event_Resource.sql` | covered (5.6, 3.5) |
| `call_RMPObject_Event_RMPObject_Close.sql` | covered (5.8) |
| `call_RMPObject_Event_RMPObject_Open.sql` | covered (5.7) |
| `call_RMPObject_Event_Transform.sql` | covered (5.6, 3.5) |
| `call_RMPObject_Event_Type.sql` | covered (5.6, 3.5) |
| `call_RMPObject_Log.sql` | covered (5.2) |
| `call_RMPObject_Select.sql` | covered (5.3) |
| `call_RMPObject_Validate.sql` | covered (5.4) |
| `call_RMPObject_Validate_Bound.sql` | covered (5.5) |
| `call_RMPObject_Validate_Name.sql` | covered (5.5) |
| `call_RMPObject_Validate_Owner.sql` | covered (5.5) |
| `call_RMPObject_Validate_Resource.sql` | covered (5.5) |
| `call_RMPObject_Validate_Transform.sql` | covered (5.5) |
| `call_RMPObject_Validate_Type.sql` | covered (5.5) |
| `get_RMPObject.sql` | covered (6.11) |
| `get_RMPObject_Update.sql` | covered (6.10) |
| `set_RMPObject_Bound.sql` | covered (6.0, 6.6) |
| `set_RMPObject_Name.sql` | covered (6.0, 6.1) |
| `set_RMPObject_Owner.sql` | covered (6.0, 6.5) |
| `set_RMPObject_Parent.sql` | covered (6.9, B3-B5) |
| `set_RMPObject_Resource.sql` | covered (6.0, 6.3) |
| `set_RMPObject_RMPObject_Close.sql` | covered (6.8) |
| `set_RMPObject_RMPObject_Open.sql` | covered (6.7) |
| `set_RMPObject_Transform.sql` | covered (6.0, 6.4) |
| `set_RMPObject_Type.sql` | covered (6.0, 6.2) |

Shared procedures, functions, tables

| File | Covered |
|---|---|
| `Procedures/call_Error.sql` | covered (4.1) |
| `Procedures/ETL/call_Event_Push.sql` | covered (4.2, B1) |
| `Procedures/ETL/etl_Events.sql` | covered (4.3, 3.5) |
| `Functions/Format_Bound.sql` | covered (3.3) |
| `Functions/Format_Change.sql` | covered (3.3) |
| `Functions/Format_Control.sql` | covered (3.3) |
| `Functions/Format_Digits.sql` | covered (3.1) |
| `Functions/Format_Double.sql` | covered (3.1) |
| `Functions/Format_Double3.sql`, `Format_Double4.sql` | covered (3.1) |
| `Functions/Format_Json_String.sql` | covered (3.2) |
| `Functions/Format_Name.sql` | covered (3.3) |
| `Functions/Format_ObjectHead.sql` | covered (3.3) |
| `Functions/Format_Resource.sql` | covered (3.3) |
| `Functions/Format_Transform.sql` | covered for `Format_Position`, `Format_Rotation`, `Format_Scale` (3.3); `Format_Precession` and `Format_Placement_C` are celestial, not used here |
| `Functions/Format_Type_P.sql` | covered (3.3) |
| `Functions/Json_RMPObject.sql` | covered (3.4) |
| `Functions/IPstob.sql` | covered (5.2); `IPbtos` is used by nothing here |
| `Functions/Table_Error.sql`, `Table_Event.sql`, `Table_Object.sql`, `Table_Results.sql` | covered: comment-only files; the shapes are in 1.2 |
| `Functions/Format_Float.sql` | read; not used by RMPObject |
| `Tables/RMPObject.sql` | covered (2.1) |
| `Tables/RMEvent.sql` | covered (2.2) |
| `Tables/Admin.sql`, `Tables/Version.sql` | covered (2.3) |
| `Version/000-Initialize_database.sql` | covered (2.1, 2.3) |
| `Version/003-Convert_to_Z_up.sql` | covered for RMPObject (section 9) |
| `_Notes/Constants.sql` | covered (1.1) |
| `_Create/Create.sh`, `_Create/Database.sql` | read: build order Tables, Version, Functions, Procedures, ETL, RMPObject, RMTMatrix, RMTObject, RMCObject, RMRoot; no behaviour |
| `Procedures/RMRoot/call_RMRoot_Event.sql`, `call_RMRoot_Event_RMPObject_Close.sql`, `call_RMRoot_Event_RMPObject_Open.sql` | covered (7.1) |
| `Procedures/RMTObject/call_RMTObject_Event.sql`, `call_RMTObject_Event_RMPObject_Close.sql`, `call_RMTObject_Event_RMPObject_Open.sql` | covered (7.1) |
| `SQL_Server/Procedures/call_Error.sql`, `ETL/call_Event_Push.sql`, `RMPObject/call_RMPObject_Event_Owner.sql`, `RMPObject/set_RMPObject_Parent.sql`, `RMPObject/set_RMPObject_RMPObject_Close.sql` | read for intent only (section 8) |

Not covered, out of scope for this file: the other `SQL_Server/` RMPObject files (not compared line by line), the RMRoot / RMCObject / RMTObject / RMTMatrix procedures other than those named, `Docs/` (consulted only for B1).

---

## 11. Against the vendor's documentation

Read for this section (as data, nothing run): `stock003/MSF_Map_Db/Docs/` — `RMPObject.md`, `RMPObject-Get.md`, `RMPObject-Set.md`, `RMPObject-Call.md`, `Core-Concepts.md`, `Event-System.md`, `Database-Schema.md`, `Glossary.md`, `MSF_Map_Db.md`; the commit message of `8fd1361`; the draft `SneezeDoc/docs/spec/msf-node-tree.md`. Citations are `file:line`. These documents are in the same commit as the code and say of themselves "Docs updated in both dialects" (commit message of `8fd1361`, 2026-12-23T02:57:06Z).

### 11.1 What the documentation says about each broken or undetermined item

| Item | The documentation | Result |
|---|---|---|
| B1 owner change always fails | "The owner is not sent to clients, so a change of owner records no event and does not advance `ObjectHead_twEventIz`." (`Event-System.md:97`); "Changes the owner of the physical object. The owner is not sent to clients, so no event is recorded and `ObjectHead_twEventIz` does not advance." (`RMPObject-Call.md:89`); "`_Owner` records no event" (`Core-Concepts.md:183`); "set_RMPObject_Owner - Transfer ownership" (`RMPObject.md:59`) | Settled: the owner is changed, no event, the counter does not move, the action succeeds. Section 6.5 "Intended behaviour" stands; it is no longer inferred. |
| B2 stored escapes | "Format_Json_String escapes names and resource strings" (commit message `8fd1361`). No document mentions the service's escaping, the removal of control characters, or what a client reads back. The draft format says a name is "At most 47 characters (UTF-16 code units)" and that "A text value longer than its limit" is cut to the limit by the browser (`msf-node-tree.md:135`, `:429`). | The database is meant to do the JSON escaping: settled. That the service should store the text unescaped is still inferred from that. The removal of control characters is documented nowhere. |
| B3 two-argument `call_Error` in re-parent | The documented MySQL pattern passes the count and computes `nResult = bCommit - 1 - nError` (`Core-Concepts.md:242`, `:256`); "If the work did not complete, return the Error rows as a result set and roll back." (`:203`) | Settled: error row, rollback, `nResult -2`. The three messages are documented nowhere; the MySQL texts stand. |
| B4 `bError` not initialised | Not mentioned. | Unchanged. |
| B5 `GET_LOCK` result ignored | The lock is not mentioned in any document. | Unchanged (inferred). |
| B6 stale `bOp` comment | The log table is described without op numbers (`Database-Schema.md:212-220`). | Unchanged. |
| U1 close of a non-child | Arguments "Parent object index", "Child object to delete"; "Deletes a physical child object"; "Validates the parent object and access permissions"; "Generates a single RMPOBJECT_CLOSE event on the parent" (`RMPObject-Set.md:390`, `:398-399`, `:425`, `:428`); "An open or close event is about the parent (Self) and names the child that was added or removed" (`Event-System.md:113`) | The intent that the object is a child of the named parent is stated. A check, an error number and a message are not. A faithful implementation of the stated intent refuses a non-child; the error to give is not documented (the nearest existing one is `5`, `twRMPObjectIx_Close is invalid`). |
| U2 re-parent cycles | "Rejects if the new parent equals the current parent / Validates the new parent exists and can contain physical objects / Runs `call_RMPObject_Validate_Type` against the new parent / Updates the object's `ObjectHead_Parent_*` fields / Generates Close/Open events on old and new parent with `bReparent=1` (reparent, not actual delete) / Does NOT automatically adjust transform (object keeps same local position)" (`RMPObject-Set.md:297-302`). Cycles are not mentioned. | Not settled directly. See D1: the documented type rule would make a cycle impossible, and the code does not apply that rule. |
| U3 REST `update` of a missing object | "The same read without a session." "The same two result sets as `get_RMPObject_Update`." (`RMPObject-Get.md:57`, `:68`). Error codes are listed only for `get_RMPObject_Update` (`:49-53`). | Not settled. |
| U4 type not checked against `RMPType` | "`Type_bType` ... Physical type (see RMPType)" (`Database-Schema.md:110`); "Physical type (1=Transport, 2=Other)" (`RMPObject-Set.md:53`). The validation rules list no range (`RMPObject-Call.md:510-518`). The draft format says of a physical `sType` "The browser does not keep the name; to it, the node is simply physical." (`msf-node-tree.md:218-220`) | Not settled; no document states a check. |
| Descendants on close | "A close also deletes all of the child's descendants, without events of their own." (`Event-System.md:124`); "1 = delete all descendants, 0 = fail if has children" (`RMPObject-Set.md:400`) | Agrees with section 6.8. |
| Re-parent events | "Moving an object to a new parent (`set_RMPObject_Parent`) produces a close on the old parent followed by an open on the new one." (`Event-System.md:126`) | Agrees with section 6.9. |
| Object text | Key order and members (`Core-Concepts.md:121-148`); "`ObjectHead.wFlags` is `0x20` for the object a client asked for and `0x10` for its children. The owner (`Owner_twRPersonaIx`) is stored but never written." (`:148`); the `~<prefix>:<10 digits>` expansion (`:146`) | Agrees with sections 3.3 and 3.4. |
| Events | "`sJSON_Object` holds only the fields that changed, written exactly as they appear in the object JSON, never with `ObjectHead` or `nChildren`" (`Event-System.md:71`); the nested `pControl` example (`:140-153`); "`sJSON_Change` ... Unused (`{ }`)" (`:65`) | Agrees with section 3.5. |

### 11.2 Where the documentation and the version-003 code disagree

**D1. Type order between a physical parent and child.**
Documentation: "RMPObject (Class 73) - Nested objects. A child's type must be at least its parent's; with the same type, its subtype must be greater" (`RMPObject.md:43`); "Within a tier a child's type must be greater than or equal to its parent's, and if equal its subtype must be greater." (`Core-Concepts.md:76`); the example gives the child subtype 1, "Greater than the building's" (`RMPObject.md:116`).
Code: both comparisons are inside a comment block (`call_RMPObject_Validate_Type.sql:105-112`); a child of any type and subtype is accepted. The service's own sample makes a child with the same type and subtype as its parent, 1 and 0 (`svc/config/MySQL/sample.js:105-111`), which the documented rule would refuse. The documentation's own list of the validator's rules leaves the rule out (`RMPObject-Call.md:510-518`).
Which is newer: `RMPObject.md` last changed 2026-12-15, `Core-Concepts.md` and the validator 2026-12-23 (same commit); the comparisons were already commented out on main. It cannot be told from dates. The documentation states the rule twice and omits it once; the code and the shipped sample do not follow it.
Consequence for U2: under the documented rule every descendant has a strictly greater (type, subtype) than its ancestor, so an object could never be moved under itself or its own descendant; `set_RMPObject_Parent` "Runs `call_RMPObject_Validate_Type` against the new parent" (`RMPObject-Set.md:299`). With the rule off, as in the code, nothing prevents a cycle.

**D2. An attachment point has children.**
Documentation: "An object with subtype 255 is an attachment point: it stands for another fabric (named by its resource reference) and has no children of its own." (`Core-Concepts.md:76`); the draft format: "The attachment node ... has no `aChild` of its own." (`msf-node-tree.md:404-405`).
Code: nothing refuses a child under a subtype-255 parent; the place for it is a comment, `-- attachment points can't have cildren` (`call_RMPObject_Validate_Type.sql:70`).
Newer: same commit. The intent is stated; the check is unwritten.

**D3. What `twEventIz` in an event is.**
Documentation: "Calls `call_<Class>_Event`, which advances the object's `ObjectHead_twEventIz` and returns it." (`Event-System.md:39`); "`ObjectHead_twEventIz` ... Sequence number of the object's last event" (`Database-Schema.md:24`); "Gets the next event sequence number for the object." (`RMPObject-Call.md:768`).
Code: the value is read before the increment (`call_RMPObject_Event.sql:32-41`); the event carries the old value and the row holds old + 1.
The three documented phrasings do not agree with each other ("returns it" after advancing; "last event"; "next"). The code is the only exact statement; implement section 5.1.

**D4. Event type names.**
`Glossary.md:229-235` lists `RMPOBJECT_NAME`, `RMPOBJECT_TYPE`, `RMPOBJECT_TRANSFORM`, `RMPOBJECT_BOUND`, `RMPOBJECT_RESOURCE`. `Event-System.md:83-91` and the code use `NAME`, `TYPE`, `TRANSFORM`, `BOUND`, `RESOURCE` (`call_RMPObject_Event_Name.sql:51` and siblings). The glossary is the stale one (the code used the short names on main too).

**D5. Error codes.**
`Glossary.md:245-258` lists "Common error codes": 4 "Parent does not exist", 5 "Permission denied", 10 "Name is invalid", 11 "Type is invalid", 12 "Owner is invalid", 20 to 23, 30, 40. The code uses 1 to 4 (4 is `Invalid rights`), 5 and 6 on close, 21 for every attribute check, 99 in re-parent, and -1, -2, -3, -8, -9 (sections 5 and 6). `RMPObject-Get.md:49-53` (1, 2, 3 with the exact messages) does match the code. The glossary table matches no procedure of this class.

**D6. Number text.**
Documentation examples write arrays with spaces and plain numbers: `"dd3Bound": [1500000000, 1500000000, 1500000000]`, `"d3Precession": [0, 0, 0]`, `"fMass": 6.0457e24` (`Core-Concepts.md:153-162`), `{ "dd3Bound": [2.5, 2.5, 1.2] }` (`RMPObject-Call.md:207`).
Code: no space after the commas, and mantissa-exponent form: `[1.5e+9,1.5e+9,1.5e+9]`, `[2.5,2.5,1.2]` (section 3.1; `Format_Double3.sql:34`, `Format_Digits.sql:79`).
The same JSON values; the bytes differ. The commit message names the code's rule ("Format_Double and Format_Float write the fewest digits that read back exactly"), and `Format_Digits.sql:25-27` gives `1.49598023e+11` as its own example. For byte-exact output follow the code; the documentation examples are illustrations.

**D7. Column types.** `Event-System.md:63-65` and `Database-Schema.md` give `sJSON_*` as `NVARCHAR(4000)` and names as `NVARCHAR(48)` (the SQL Server types); MySQL has `TEXT` and `VARCHAR(48)` (`Tables/RMEvent.sql:34-36`, `Tables/RMPObject.sql:44`).

**D8. Bound meaning (documentation against documentation; the code stores three numbers and attaches no meaning).** Database documentation: a physical bound is "full widths X and Y, height Z. The origin sits at the bottom of the box, in the middle of X and Y" (`RMPObject.md:36`, `Core-Concepts.md:85`). Draft format: "its half-widths along x, y and z ... (an ellipsoid for celestial objects, a box otherwise)" (`msf-node-tree.md:142`). The database documentation is newer (2026-12-23 against 2026-12-10).

**D9. The draft "map-service form" against the version-003 object text.** See `service.md` section 12.3 and `fabric.md`: the draft's `ObjectHead` is flat (`wClass_Self`, `twObjectIx_Self`, `wClass_Parent`, `twObjectIx_Parent`, `wFlags`, `twEventIz`; `msf-node-tree.md:531-536`) and its body uses `sType` and `sName`; version-003 writes nested `Parent` / `Self` and `bType`, `bSubtype`, `wsName` (section 3.4; `Core-Concepts.md:125-128`). Version-003 is newer and is what the client reads.

No other disagreement was found between the eleven RMPObject pages of documentation and sections 0 to 7 of this file: parameters, validation rules, result sets, the `twRMPObjectIx` result of open, the log, the close and re-parent behaviour all match.

### 11.3 Is there a normative specification

No. For the database there is only descriptive documentation (`Docs/`), written alongside the code. The closest thing to a specification of the object text is `Docs/Core-Concepts.md:119-163` ("Object JSON") with `Docs/Event-System.md:67-155`; neither is versioned, neither fixes spacing or number form, and where they differ from the code in bytes (D6) the code decides. The one document that calls itself a specification, `SneezeDoc/docs/spec/msf-node-tree.md`, is marked "Status: DRAFT" (line 13) and describes another shape (D9).
