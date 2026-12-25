# spec003/celestial.md — RMCObject actions of version-003

Sources and notation: as in `root.md` (same directory). Read its "Conventions" block first. These parts of
`root.md` apply here unchanged and are not repeated:

- §0.2 (how a call is composed, the answer object), §0.3 (how a bound value becomes a parameter, SQL errors);
- §1 (`call_Error`, `call_Event_Push`, `etl_Events` and the wire text of an event, `IPstob`);
- §2 (tables Admin, RMEvent, Version, RMTObject, RMPObject, RMTSubsurface, RMTMatrix, the T and P type tables);
- §3 (every shared format function: `Format_Digits`, `Format_Double`, `Format_Float`, `Format_Json_String`,
  `Format_Name`, `Format_Bound`, `Format_Change`, `Format_Control`, `Format_ObjectHead`, `Format_Resource`,
  `Format_Precession`, `Format_Position`, `Format_Rotation`, `Format_Scale`, `Json_RMTObject`);
- §4.2 ("row count of an UPDATE": an update that matches its row succeeds);
- §5.2 (validators of a new terrestrial object), §5.4 (deleting a subtree), §5.5 (matrix and stored transform of a
  new terrestrial object).

DB = `stock003/MSF_Map_Db/MySQL/`, SS = `stock003/MSF_Map_Db/SQL_Server/`, SVC = `stock003/MSF_Map_Svc/svc/`.
`<I>`, `<D>`, `<F>`, `<S>` = integer text, `Format_Double`, `Format_Float`, `Format_Json_String`.
`ERR(code, 'msg')` appends an error row and adds 1 to `nError`. Apostrophes in messages are plain `'`
(the source writes them `''` or `\'`).

Type constants (`_Notes/Constants.sql` 62-69, repeated in the files that use them):
`MVO_RMCOBJECT_TYPE_STAR = 10`, `_PLANET = 12`, `_MOON = 14`, `_DEBRIS = 16`, `_SATELLITE = 18`, `_SURFACE = 20`,
`MVO_RMCOBJECT_SUBTYPE_DEBRIS_RING = 1`.

---------------------------------------------------------------------------------------------------------------

## 0. The handler — `SVC/Handlers/RMCObject.js`

REST name `'rmcobject'` (32). REST actions use `RunQuery` (49); Socket.IO actions use `RunQuery2` (248).
**2 REST actions, 20 Socket.IO actions.** `update` and `search` exist on both carriers but call different
procedures for `update`; no other Socket.IO action is a REST route.

| # | carrier | event / route | procedure | ordered `aData` | lines |
|---|---|---|---|---|---|
| R1 | REST | `update` (`POST /rmcobject/update`) | `get_RMCObject` | `twRMCObjectIx` | 34-40 |
| R2 | REST | `search` (`POST /rmcobject/search`) | `search_RMCObject` | `twRMCObjectIx`, `dX`, `dY`, `dZ`, `sText` | 41-47 |
| 1 | IO | `RMCObject:update` | `get_RMCObject_Update` | `twRMCObjectIx` | 51-57 |
| 2 | IO | `RMCObject:search` | `search_RMCObject` | `twRMCObjectIx`, `dX`, `dY`, `dZ`, `sText` | 58-64 |
| 3 | IO | `RMCObject:info` | none — method `Info` (252-255) | reads `sType`, `twRMCObjectIx` | 66-68 |
| 4 | IO | `RMCObject:bound` | `set_RMCObject_Bound` | `twRMCObjectIx`, `Bound_dX`, `Bound_dY`, `Bound_dZ` | 70-76 |
| 5 | IO | `RMCObject:name` | `set_RMCObject_Name` | `twRMCObjectIx`, `Name_wsRMCObjectId` | 78-84 |
| 6 | IO | `RMCObject:orbit` | `set_RMCObject_Orbit` | `twRMCObjectIx`, `Orbit_dttxPeriod`, `Orbit_dttxOrigin`, `Orbit_dA`, `Orbit_dB`, `Orbit_Precession_dX`, `Orbit_Precession_dY`, `Orbit_Precession_dZ`, `Orbit_Axis_dX`, `Orbit_Axis_dY` | 86-94 |
| 7 | IO | `RMCObject:owner` | `set_RMCObject_Owner` | `twRMCObjectIx`, `Owner_twRPersonaIx` | 96-102 |
| 8 | IO | `RMCObject:properties` | `set_RMCObject_Properties` | `twRMCObjectIx`, `Properties_fMass`, `Properties_fGravity`, `Properties_fColor`, `Properties_fBrightness`, `Properties_fReflectivity` | 104-112 |
| 9 | IO | `RMCObject:resource` | `set_RMCObject_Resource` | `twRMCObjectIx`, `Resource_qwResource`, `Resource_sName`, `Resource_sReference` | 114-122 |
| 10 | IO | `RMCObject:rmcobject_close` | `set_RMCObject_RMCObject_Close` | `twRMCObjectIx`, `twRMCObjectIx_Close`, `bDeleteAll` | 124-132 |
| 11 | IO | `RMCObject:rmcobject_open` | `set_RMCObject_RMCObject_Open` | `twRMCObjectIx`, then the same 30 fields as `RMRoot:rmcobject_open` after its first (`Name_wsRMCObjectId` … `Properties_fReflectivity`, `root.md` §0.1 row 5) (31) | 134-149 |
| 12 | IO | `RMCObject:rmtobject_close` | `set_RMCObject_RMTObject_Close` | `twRMCObjectIx`, `twRMTObjectIx_Close`, `bDeleteAll` | 151-159 |
| 13 | IO | `RMCObject:rmtobject_open` | `set_RMCObject_RMTObject_Open` | `twRMCObjectIx`, then the same 29 fields as `RMRoot:rmtobject_open` after its first (`Name_wsRMTObjectId` … `dC`, `root.md` §0.1 row 9) (30) | 161-176 |
| 14 | IO | `RMCObject:position` | `set_RMCObject_Position` | `twRMCObjectIx`, `Transform_Position_dX`, `Transform_Position_dY`, `Transform_Position_dZ` | 178-186 |
| 15 | IO | `RMCObject:precession` | `set_RMCObject_Precession` | `twRMCObjectIx`, `Precession_dX`, `Precession_dY`, `Precession_dZ` | 188-196 |
| 16 | IO | `RMCObject:ring` | `set_RMCObject_Ring` | `twRMCObjectIx`, `Ring_dInner`, `Ring_dOuter` | 198-206 |
| 17 | IO | `RMCObject:rotation` | `set_RMCObject_Rotation` | `twRMCObjectIx`, `Transform_Rotation_dX`, `Transform_Rotation_dY`, `Transform_Rotation_dZ`, `Transform_Rotation_dW` | 208-216 |
| 18 | IO | `RMCObject:scale` | `set_RMCObject_Scale` | `twRMCObjectIx`, `Transform_Scale_dX`, `Transform_Scale_dY`, `Transform_Scale_dZ` | 218-226 |
| 19 | IO | `RMCObject:spin` | `set_RMCObject_Spin` | `twRMCObjectIx`, `Spin_dttxPeriod`, `Spin_dttxOrigin`, `Transform_Position_dX`, `Transform_Position_dY`, `Transform_Position_dZ` | 228-236 |
| 20 | IO | `RMCObject:type` | `set_RMCObject_Type` | `twRMCObjectIx`, `Type_bType`, `Type_bSubtype`, `Type_bFiction` | 238-246 |

Every `aData` list matches the procedure's parameters one for one, except `search_RMCObject` (§4.3, §6 C1).
Leading parameters (`root.md` §0.2): REST adds `sIPAddress`; Socket.IO adds `sIPAddress`, `twRPersonaIx`.

`subscribe` with `{ wClass_Object: 71, twObjectIx: <ix> }` (`SVC/Handlers/RMBase.js` 32-35, 67-95) calls
`get_RMCObject_Update` and, on success, joins the room `71-<ix>` and emits `recover` (`root.md` §0.1).

`RMCObject:info` (3) is not a database action: `GetInfo (pData.sType, pData.twRMCObjectIx, …)` (`SVC/utils.js` 174-197)
answers `{ nResult: -2 }` when the service has no `Info` setting (the sample settings have none:
`SVC/config/MySQL/settings.json.sample`), else reads the file
`<Info[sType]><sType>\<d1>\<d2-4>\<d5-7>\<index zero-padded to 10 digits>.json` and answers
`{ nResult: 0, sData: <file text> }` or `{ nResult: -1 }` on a read error.

---------------------------------------------------------------------------------------------------------------

## 1. Tables (`DB/Tables/RMCObject.sql`) and the object model

### 1.1 `RMCType` (21-31) — the celestial type table

`bType TINYINT UNSIGNED NOT NULL` (primary key), `sType VARCHAR (31) NOT NULL`.
Rows after the version 3 migration (`Version/003-Convert_to_Z_up.sql` 109-133, which deletes the rows of
`Version/000` 40-59 and inserts these):

| bType | sType | | bType | sType |
|---|---|---|---|---|
| 0 | `''` | | 11 | `Planet System` |
| 1 | `Universe` | | 12 | `Planet` |
| 2 | `Supercluster` | | 13 | `Moon System` |
| 3 | `Galaxy Cluster` | | 14 | `Moon` |
| 4 | `Galaxy` | | 15 | `Debris System` |
| 5 | `Galaxy Sector` | | 16 | `Debris` |
| 6 | `Nebula` | | 17 | `Satellite System` |
| 7 | `Star Cluster` | | 18 | `Satellite` |
| 8 | `Black Hole` | | 19 | `Transport` |
| 9 | `Star System` | | 20 | `Surface` |
| 10 | `Star` | | | |

The migration maps old numbers on existing rows: 5 -> 8, 13 -> 14, 14 -> 16, 15 -> 18, 16 -> 19, 17 -> 20, and
refuses to run if a row has old type 8 (Constellation) or above 17 (`003` 92-98, 151-159).
**No procedure reads this table.** A type is never checked against it; any value 0..255 is storable. The numbers
that carry meaning in code are 10, 12, 14, 16, 18, 20 and subtype 1 of 16, and subtype 255 of anything.

### 1.2 `RMCObject` (35-90), as left by versions 2 and 3

All columns NOT NULL. Primary key `ObjectHead_Self_twObjectIx`; indexes on `ObjectHead_Parent_twObjectIx` and on
`Name_wsRMCObjectId`. Names are not unique.

| column | type | meaning |
|---|---|---|
| ObjectHead_Parent_wClass | SMALLINT | 70 (child of a root) or 71 (child of a celestial object) |
| ObjectHead_Parent_twObjectIx | BIGINT | index of that parent |
| ObjectHead_Self_wClass | SMALLINT | always 71 |
| ObjectHead_Self_twObjectIx | BIGINT AUTO_INCREMENT | the object's index (`twRMCObjectIx`) |
| ObjectHead_twEventIz | BIGINT | event counter: 0 at creation, +1 for every event this object is the Self of |
| ObjectHead_wFlags | SMALLINT | stored 32; never sent |
| Name_wsRMCObjectId | VARCHAR (48) | name, sent as `wsName` |
| Type_bType | TINYINT UNSIGNED | type number (§1.1), sent as `bType` |
| Type_bSubtype | TINYINT UNSIGNED | subtype, sent as `bSubtype`; 255 = attachment point; 1 on a Debris = ring |
| Type_bFiction | TINYINT UNSIGNED | 0 or 1, sent as `bFiction` |
| Owner_twRPersonaIx | BIGINT | owner; never sent |
| Resource_qwResource | BIGINT | sent in `Resource.qwResource` |
| Resource_sName | VARCHAR (48) DEFAULT '' | sent in `Resource.sName` (possibly expanded, `root.md` §3.11) |
| Resource_sReference | VARCHAR (128) DEFAULT '' | sent in `Resource.sReference`, or alone as `sAttachment` when subtype is 255 |
| Transform_Position_dX, _dY, _dZ | DOUBLE | **depends on the form** (§1.3): a position, a body's precession vector, or an orbit's precession |
| Transform_Rotation_dX, _dY, _dZ, _dW | DOUBLE | quaternion, sent as `dq4Rotation` |
| Transform_Scale_dX, _dY, _dZ | DOUBLE | sent as `dd3Scale` |
| Orbit_Spin_dttxPeriod | BIGINT | period of the orbit or of the spin; 0 when neither (was `Orbit_Spin_tmPeriod`: `003` 100-105) |
| Orbit_Spin_dttxOrigin | BIGINT | origin of the orbit or spin, 0..|period| (was `Orbit_Spin_tmStart`, then `_tmOrigin`: `002` 31-32) |
| Orbit_Spin_dA | DOUBLE | orbit: `dA`. Ring: the OUTER radius. Otherwise 0 |
| Orbit_Spin_dB | DOUBLE | orbit: `dB`. Ring: the INNER radius. Otherwise 0 |
| Bound_dX, _dY, _dZ | DOUBLE | sent as `dd3Bound` |
| Properties_fMass | FLOAT | sent as `fMass` |
| Properties_fGravity | FLOAT | sent as `fGravity` |
| Properties_fColor | FLOAT | a Star (type 10): temperature in kelvin, sent as `fTemperature`. Anything else: 0xRRGGBB, sent as `rgbColor` |
| Properties_fBrightness | FLOAT | orbit form: the orbit axis X. Otherwise brightness, sent only when >= 0 |
| Properties_fReflectivity | FLOAT | orbit form: the orbit axis Y. Otherwise reflectivity, sent only when >= 0 |

`Tables/RMCObject.sql` itself still declares `Orbit_Spin_tmPeriod` / `Orbit_Spin_tmStart` (62-63, with comments
announcing the renames); the migrations rename them, and every procedure uses the `dttx` names.

### 1.3 The object model

Classes: 70 RMRoot, 71 RMCObject (celestial), 72 RMTObject (terrestrial), 73 RMPObject (physical); 52 is the class
of the seed root's parent. A celestial object's parent is a root or a celestial object; its children are celestial
objects or — only if it is a Surface (type 20) — terrestrial objects.

Two predicates (each a count on the stored row; 0 for an index that names nothing):

- `IsBody_C (ix)` (`Functions/IsBody_C.sql` 25-48): 1 when `Type_bType` is 10, 12, 14, 16 or 18 (star, planet,
  moon, debris, satellite). "Its Position columns hold its axial precession" (40).
- `IsRing_C (ix)` (`Functions/IsRing_C.sql` 25-46): 1 when `Type_bType = 16` and `Type_bSubtype = 1`. A ring is
  also a body by the first predicate; every validator tests the ring first.

**Placement forms.** The nine placement columns (`Orbit_Spin_*` x4, `Transform_Position_*` x3,
`Properties_fBrightness`, `Properties_fReflectivity`) hold one of five forms. The form is decided from the
stored values when the text is built (§2.3), and each form has one action that writes it:

| form | who may have it | period | dA, dB | Position columns | fBrightness, fReflectivity | written by |
|---|---|---|---|---|---|---|
| ring | a ring (16 / 1) | 0 | outer > inner > 0 | 0, 0, 0 | brightness, reflectivity | `ring` |
| precession | any other body (10, 12, 14, 16, 18) | 0 | 0, 0 | precession vector | brightness, reflectivity | `precession` |
| orbit | a non-body | <> 0 | > 0, > 0 | orbit precession | axis X, axis Y | `orbit` |
| spin | a non-body | <> 0 | 0, 0 | position | brightness, reflectivity | `spin` |
| position | a non-body | 0 | 0, 0 | position | brightness, reflectivity | `position` |

A type cannot be changed after creation (§4.17), so an object stays on its side of the body / non-body line.

Units and meanings, from the vendor (not derivable from the code): a period or origin is "in ticks of 1/64 s"
(`Docs/Database-Schema.md` 55-56); "Orbit and spin phases are measured from J2000.0 (2000-01-01 12:00:00 TT): the
phase at time t is `(dttxOrigin + t) mod dttxPeriod`" (76); precession is in "rad/tick" (70, 73); an orbit's
`dA` / `dB` are "the ellipse's semi-axes" and its axis is the "node axis (Z is derived)" (70); radii and bounds
are metres (57-59); "A body sits at its system's origin, so it has no position of its own" (`Docs/RMCObject-Set.md`
291). The form table above is the vendor's own, in the same order (`Docs/Database-Schema.md` 66-74).

**Parent and child type rules** (`call_RMCObject_Validate_Type`, §3.2.2; applied when a celestial object is
opened under a celestial parent; under a root there is no rule):

1. the parent is a Surface (type 20) -> refused: `A surface can't have celestial children`;
2. else the child's type is lower than the parent's -> refused:
   `Type_bType must be greater than or equal to its parent's Type_bType`;
3. else the types are equal and the child's subtype is not greater than the parent's -> refused:
   `Type_bSubtype must be greater than its parent's Type_bType` (the message says "Type_bType"; verbatim).

A terrestrial object opened under a celestial parent requires that parent to be a Surface (`root.md` §5.2).

### 1.4 `RMCObjectLog` (116-131)

`dtCreated DATETIME DEFAULT CURRENT_TIMESTAMP, twLogIx BIGINT AUTO_INCREMENT (primary key), bOp TINYINT UNSIGNED,
dwIPAddress BINARY(4), twRPersonaIx BIGINT, twRMCObjectIx BIGINT`, all NOT NULL. One row per successful
`set_RMCObject_*`; nothing reads it. `bOp` (the table comment 94-114, `_Notes/Constants.sql` 71-94 and the
procedures agree): Name 1, Type 2, Owner 3, Resource 4, Bound 7, Properties 8, RMCObject_Open 11,
RMCObject_Close 12, RMTObject_Open 13, RMTObject_Close 14, Position 17, Orbit 18, Spin 19, Ring 20, Rotation 21,
Scale 22, Precession 23 (5 Transform and 6 Orbit_Spin are retired).

---------------------------------------------------------------------------------------------------------------

## 2. Celestial format functions

### 2.1 `Format_Type_C.sql` — `Format_Type_C (bType, bSubtype, bFiction TINYINT UNSIGNED)` (25-35)

```
, "bType": <I(bType)>, "bSubtype": <I(bSubtype)>, "bFiction": <I(bFiction)>
```

### 2.2 `Format_Properties_C.sql`

`Format_Color_C (bType TINYINT UNSIGNED, fColor FLOAT)` (27-41): "A star's fColor holds its temperature in kelvin;
everything else holds 0xRRGGBB" (37).

```
nColor = fColor rounded to an integer                                           -- 38: CAST (ROUND (fColor) AS SIGNED)
if bType = 10:  , "fTemperature": <I(nColor)>                                   -- 40
else:           , "rgbColor": "<the low 24 bits of nColor as exactly six UPPERCASE hex digits>"
```

`LPAD (HEX (nColor & 0xFFFFFF), 6, '0')`: 255 -> `0000FF`, 16777215 -> `FFFFFF`. `rgbColor` is a quoted string;
`fTemperature` is a bare integer. Rounding of an exact half: §8 item 2.

`nColor` is declared `INT` (38), which is 32 bits. A colour of 2147483647.5 or more doesn't fit it, and under the
strict mode of `root.md` §0.3 the assignment is an SQL error (inferred). The function then can't be evaluated
for that row: an open or a `properties` action that stores such a colour fails when it builds its event text,
and the answer is `{ nResult: -1, aResultSet: [] }`. Both validators accept any colour that isn't negative
(§3.2.7), so nothing else stops one.

`Format_Properties_C (bType TINYINT UNSIGNED, fMass FLOAT, fGravity FLOAT, fColor FLOAT)` (48-64):
"fBrightness and fReflectivity are sent with the placement" (47).

```
, "fMass": <F(fMass)>, "fGravity": <F(fGravity)><Format_Color_C (bType, fColor)>
```

### 2.3 `Format_Orbit_Spin.sql` and `Format_Placement_C` (`Format_Transform.sql` 102-143)

`Format_Orbit (dttxPeriod BIGINT, dttxOrigin BIGINT, dA DOUBLE, dB DOUBLE, Precession_dX, _dY, _dZ DOUBLE, Axis_dX DOUBLE, Axis_dY DOUBLE)`
(`Format_Orbit_Spin.sql` 27-56):

```
Axis_dZ = SQRT (GREATEST (1 - Axis_dX * Axis_dX - Axis_dY * Axis_dY, 0))        -- 42
, "Orbit": { "dttxPeriod": <I>, "dttxOrigin": <I>, "dA": <D(dA)>, "dB": <D(dB)>, "d3Precession": [<D>,<D>,<D>], "dv3Axis": [<D(Axis_dX)>,<D(Axis_dY)>,<D(Axis_dZ)>] }
```

`Format_Spin (dttxPeriod BIGINT, dttxOrigin BIGINT)` (64-73):

```
, "Spin": { "dttxPeriod": <I>, "dttxOrigin": <I> }
```

`Format_Ring (dA DOUBLE, dB DOUBLE)` (81-90) — note the swap, dB first:

```
, "Ring": { "dInner": <D(dB)>, "dOuter": <D(dA)> }
```

`Format_Placement_C (bType, dttxPeriod, dttxOrigin, dA, dB, Position_dX, _dY, _dZ, fBrightness FLOAT, fReflectivity FLOAT)`
(102-143): "A celestial object's Orbit_Spin columns, Transform_Position, fBrightness and fReflectivity, sent as
its form reads them. A change to any of them sends all of them." (100-101)

```
if dttxPeriod <> 0 and dA > 0 and dB > 0:                                       -- 126-127  ORBIT
    Format_Orbit (dttxPeriod, dttxOrigin, dA, dB, Position_dX, Position_dY, Position_dZ, fBrightness, fReflectivity)
    (nothing else: no fBrightness, no fReflectivity member)
else:
    first matching of                                                           -- 130-138
        dttxPeriod <> 0 and dA = 0 and dB = 0   -> Format_Spin (dttxPeriod, dttxOrigin) + Format_Position (Position)   SPIN
        dttxPeriod  = 0 and dA > 0 and dB > 0   -> Format_Ring (dA, dB)                                                 RING
        bType in (10, 12, 14, 16, 18)           -> Format_Precession (Position)                                         BODY
        otherwise                               -> Format_Position (Position)                                           POSITION
    then  ', "fBrightness": <F(fBrightness)>'     if fBrightness   >= 0, else nothing                                   -- 139
    then  ', "fReflectivity": <F(fReflectivity)>' if fReflectivity >= 0, else nothing                                   -- 140
```

The five texts:

```
, "Orbit": { "dttxPeriod": 31557600, "dttxOrigin": 0, "dA": 1.496e+11, "dB": 1.4958e+11, "d3Precession": [0,0,0], "dv3Axis": [0,0,1] }
, "Spin": { "dttxPeriod": 86400, "dttxOrigin": 0 }, "dp3Position": [1,2,3], "fBrightness": 1
, "Ring": { "dInner": 7e+7, "dOuter": 1.4e+8 }, "fReflectivity": 5e-1
, "dv3Precession": [0,0,0], "fBrightness": 0, "fReflectivity": 3e-1
, "dp3Position": [1,2,3]
```

Details that change bytes:

- In the orbit form the precession member is `d3Precession`; a body's is `dv3Precession`. Verbatim.
- The orbit axis X and Y come from FLOAT columns and are printed with `Format_Double` after widening: an axis
  stored from 0.1 prints `1.0000000149011612e-1`. Z is computed in double from the widened values, in the order
  `((1 - x*x) - y*y)`, clamped at 0 before the square root.
- A negative brightness or reflectivity is the way to say "none": the member is left out.
- A row whose columns fit no form (for example a period with only one of dA, dB positive) falls to the BODY or
  POSITION line by its type.

### 2.4 `Json_RMCObject.sql` — `Format_RMCObject (twRMCObjectIx BIGINT) RETURNS TEXT` (28-101)

"The object's fields, without its head or child count: an open event's child." (27) Concatenation, in this order:

1. `Format_Type_C (Type_bType, Type_bSubtype, Type_bFiction)` (39-44)
2. `Format_Name (Name_wsRMCObjectId)` (45-48)
3. `Format_Placement_C (Type_bType, Orbit_Spin_dttxPeriod, Orbit_Spin_dttxOrigin, Orbit_Spin_dA, Orbit_Spin_dB, Transform_Position_dX, _dY, _dZ, Properties_fBrightness, Properties_fReflectivity)` (49-61)
4. `Format_Rotation (Transform_Rotation_dX, _dY, _dZ, _dW)` (62-68)
5. `Format_Scale (Transform_Scale_dX, _dY, _dZ)` (69-74)
6. `Format_Bound (Bound_dX, _dY, _dZ)` (75-80)
7. `Format_Resource (Type_bSubtype, Resource_qwResource, Resource_sName, Resource_sReference)` (81-87)
8. `Format_Properties_C (Type_bType, Properties_fMass, Properties_fGravity, Properties_fColor)` (88-94)

The result starts with `, "bType": …`. NULL if the row is missing.

### 2.5 `Json_RMCObject (twRMCObjectIx BIGINT, wFlags SMALLINT) RETURNS TEXT` (107-144)

```
nChildren = (RMCObject rows with parent class 71 and parent index = this)
          + (RMTObject rows with parent class 71 and parent index = this)       -- 120-121
'{ ' + Format_ObjectHead (Parent_wClass, Parent_twObjectIx, Self_wClass, Self_twObjectIx, wFlags, twEventIz)
     + Format_RMCObject (twRMCObjectIx) + ', "nChildren": ' + <I(nChildren)> + ' }'      -- 123-137
```

A complete celestial object (a planet, index 5, child of root 1, asked for directly, one child):

```
{ "ObjectHead": { "Parent": { "wClass": 70, "twObjectIx": 1 }, "Self": { "wClass": 71, "twObjectIx": 5 }, "twEventIz": 0, "wFlags": 32 }, "bType": 12, "bSubtype": 0, "bFiction": 0, "wsName": "Earth", "dv3Precession": [0,0,0], "fBrightness": 0, "fReflectivity": 3e-1, "dq4Rotation": [0,0,0,1], "dd3Scale": [1,1,1], "dd3Bound": [6.371e+6,6.371e+6,6.371e+6], "Resource": { "qwResource": 0, "sName": "", "sReference": "" }, "fMass": 5.972e+24, "fGravity": 9.81, "rgbColor": "2A5CAA", "nChildren": 1 }
```

Member order: `ObjectHead`, `bType`, `bSubtype`, `bFiction`, `wsName`, the placement members (§2.3),
`dq4Rotation`, `dd3Scale`, `dd3Bound`, `Resource` (or `sAttachment`), `fMass`, `fGravity`,
`rgbColor` (or `fTemperature`), `nChildren`. The same object as a child in someone else's answer differs only in
`"wFlags": 16`.

---------------------------------------------------------------------------------------------------------------

## 3. Helper procedures (`DB/Procedures/RMCObject/`)

### 3.1 Event, Log, Select

- `call_RMCObject_Event.sql` (25-44): `(IN twRMCObjectIx BIGINT, OUT twEventIz BIGINT, OUT bError INT)`.
  `twEventIz` = the object's counter (32-35); then the counter + 1 (39-41); `bError = IF (ROW_COUNT () = 1, 0, 1)` (43).
  The value returned is the one BEFORE the increment.
- `call_RMCObject_Log.sql` (25-41): `(IN bOp TINYINT UNSIGNED, IN sIPAddress VARCHAR (16), IN twRPersonaIx BIGINT, IN twRMCObjectIx BIGINT, OUT bError INT)`:
  one RMCObjectLog row `(bOp, IPstob (sIPAddress), twRPersonaIx, twRMCObjectIx)` (34-38); `bError` by row count (40).
- `call_RMCObject_Select.sql` (25-36): `(IN nResultSet INT)`:
  `SELECT Json_RMCObject (ix, IF (nResultSet = 0, 32, 16)) AS Object FROM Results WHERE nResultSet = <n>` (33-35).
  See `root.md` §4.5.

### 3.2 Validators

All append with `ERR(21, …)` unless stated. Every "IS NULL OR x <> x" test is in effect "is NULL" (`root.md` §5.2,
last paragraph); the message text still says "NULL or NaN".

#### 3.2.1 `call_RMCObject_Validate.sql` (25-62)

`(IN twRPersonaIx BIGINT, IN twRMCObjectIx BIGINT, OUT ObjectHead_Parent_wClass SMALLINT, OUT ObjectHead_Parent_twObjectIx BIGINT, INOUT nError INT)`

```
bAdmin = 1 if Admin has a row with this twRPersonaIx                            -- 37-40
read the object's (Parent_wClass, Parent_twObjectIx) ; nCount = 1 if the row exists else 0   -- 42-47
chain:
    twRPersonaIx  <= 0  -> ERR(1, 'twRPersonaIx is invalid')                    -- 49-51
    twRMCObjectIx <= 0  -> ERR(2, 'twRMCObjectIx is invalid')                   -- 52-54
    nCount <> 1         -> ERR(3, 'twRMCObjectIx is unknown')                   -- 55-57
    bAdmin = 0          -> ERR(4, 'Invalid rights')                             -- 58-60
```

#### 3.2.2 `call_RMCObject_Validate_Type.sql` (25-97)

`(IN ObjectHead_Parent_wClass SMALLINT, IN ObjectHead_Parent_twObjectIx BIGINT, IN twRMCObjectIx BIGINT, IN Type_bType, Type_bSubtype, Type_bFiction TINYINT UNSIGNED, INOUT nError INT)`

```
if parent class = 71: read the parent's (Type_bType, Type_bSubtype)             -- 45-51
if twRMCObjectIx > 0: read this object's stored (Type_bType, Type_bSubtype)     -- 53-61
four groups, accumulate between groups, chain inside:
  Type_bType IS NULL     -> ERR(21, 'Type_bType is NULL')                                             -- 65-68
  Type_bSubtype IS NULL  -> ERR(21, 'Type_bSubtype is NULL')                                          -- 71-73
    else twRMCObjectIx > 0 and (Type_bSubtype = 255) <> (stored subtype = 255)
                         -> ERR(21, 'Type_bSubtype can't change to or from 255')                      -- 74-76
  Type_bFiction IS NULL  -> ERR(21, 'Type_bFiction is NULL')                                          -- 79-81
    else NOT BETWEEN 0 AND 1 -> ERR(21, 'Type_bFiction is invalid')                                   -- 82-84
  parent class = 71 and parent's type = 20
                         -> ERR(21, 'A surface can't have celestial children')                        -- 87-89
    else parent class = 71 and Type_bType < parent's type
                         -> ERR(21, 'Type_bType must be greater than or equal to its parent's Type_bType')   -- 90-92
    else parent class = 71 and Type_bType = parent's type and Type_bSubtype <= parent's subtype
                         -> ERR(21, 'Type_bSubtype must be greater than its parent's Type_bType')     -- 93-95
```

No range check on `Type_bType` or `Type_bSubtype` and no lookup in RMCType. For a new object the index passed is 0,
so the "to or from 255" rule does not apply. A NULL type makes the comparisons of the last group false.

#### 3.2.3 Name, Owner, Resource

- `call_RMCObject_Validate_Name.sql` (34-36): `Name_wsRMCObjectId IS NULL -> ERR(21, 'Name_wsRMCObjectId is NULL')`.
- `call_RMCObject_Validate_Owner.sql` (34-40), chain: `IS NULL -> ERR(21, 'Owner_twRPersonaIx is NULL')`;
  `NOT BETWEEN 1 AND 0x0000FFFFFFFFFFFC` (281474976710652) `-> ERR(21, 'Owner_twRPersonaIx is invalid')`.
- `call_RMCObject_Validate_Resource.sql` (36-49), accumulate: `ERR(21, 'Resource_qwResource is NULL')`,
  `ERR(21, 'Resource_sName is NULL')`, `ERR(21, 'Resource_sReference is NULL')`. Nothing else is checked
  ("do we want to check sName and sReference for length or invalid characters", 51).

The terrestrial and physical Owner, Resource and Bound validators are these same texts (`root.md` §5.2, §5.3).

#### 3.2.4 `call_RMCObject_Validate_Transform.sql` (43-84) — used by the open action only

For each of `Transform_Position_dX`, `_dY`, `_dZ`, `Transform_Rotation_dX`, `_dY`, `_dZ`, `_dW`,
`Transform_Scale_dX`, `_dY`, `_dZ`, in that order, accumulate:
`IS NULL OR x <> x -> ERR(21, '<full column name> is NULL or NaN')`, e.g. `'Transform_Scale_dX is NULL or NaN'`.
(The SQL Server text pads the three scale messages with extra spaces, `'Transform_Scale_dX    is NULL or NaN'`;
the MySQL text has one space. Use one.)

#### 3.2.5 `call_RMCObject_Validate_Orbit_Spin.sql` (39-66) — used by the open action only

`(…, IN Orbit_Spin_dttxPeriod BIGINT, IN Orbit_Spin_dttxOrigin BIGINT, IN Orbit_Spin_dA DOUBLE, IN Orbit_Spin_dB DOUBLE, INOUT nError INT)`.
Four groups, accumulate between, chain inside. "a negative period turns the other way (retrograde)" (37).

```
Orbit_Spin_dttxPeriod IS NULL                                  -> ERR(21, 'Orbit_Spin_dttxPeriod is NULL')
Orbit_Spin_dttxOrigin IS NULL                                  -> ERR(21, 'Orbit_Spin_dttxOrigin is NULL')
  else NOT BETWEEN 0 AND ABS (Orbit_Spin_dttxPeriod)           -> ERR(21, 'Orbit_Spin_dttxOrigin is invalid')
Orbit_Spin_dA IS NULL (or NaN)                                 -> ERR(21, 'Orbit_Spin_dA is NULL or NaN')
  else Orbit_Spin_dA < 0                                       -> ERR(21, 'Orbit_Spin_dA is invalid')
Orbit_Spin_dB IS NULL (or NaN)                                 -> ERR(21, 'Orbit_Spin_dB is NULL or NaN')
  else Orbit_Spin_dB < 0                                       -> ERR(21, 'Orbit_Spin_dB is invalid')
```

With a NULL period the origin range test is false (no second error). With period 0 the origin must be 0.
`ABS` of the most negative period, -9223372036854775808, is an SQL error, here and in the spin and orbit
validators of §3.2.9 (measured: `measured.md`). It is reached only where the origin is not NULL, and only by a
period sent as a string. The model takes no string for a number (rule 8 of `README.md`), so it never reaches it.

#### 3.2.6 `call_RMCObject_Validate_Bound.sql` (36-58)

For each of `Bound_dX`, `Bound_dY`, `Bound_dZ`, accumulate between, chain inside:
`IS NULL (or NaN) -> ERR(21, 'Bound_dX is NULL or NaN')`; else `< 0 -> ERR(21, 'Bound_dX is invalid')` (and `_dY`, `_dZ`).

#### 3.2.7 `call_RMCObject_Validate_Properties.sql` (38-70)

Accumulate between, chain inside:

```
Properties_fMass          NULL -> ERR(21, 'Properties_fMass is NULL or NaN')         ; else < 0 -> ERR(21, 'Properties_fMass is invalid')
Properties_fGravity       NULL -> ERR(21, 'Properties_fGravity is NULL or NaN')      ; else < 0 -> ERR(21, 'Properties_fGravity is invalid')
Properties_fColor         NULL -> ERR(21, 'Properties_fColor is NULL or NaN')        ; else < 0 -> ERR(21, 'Properties_fColor is invalid')
Properties_fBrightness    NULL -> ERR(21, 'Properties_fBrightness is NULL or NaN')   (a negative value is allowed)
Properties_fReflectivity  NULL -> ERR(21, 'Properties_fReflectivity is NULL or NaN') (a negative value is allowed)
```

#### 3.2.8 `call_RMCObject_Validate_Placement.sql` (25-85) — used by the open actions only

`(IN Type_bType, Type_bSubtype TINYINT UNSIGNED, IN Transform_Position_dX, _dY, _dZ DOUBLE, IN Orbit_Spin_dttxPeriod BIGINT, IN Orbit_Spin_dA, Orbit_Spin_dB DOUBLE, IN Properties_fBrightness, Properties_fReflectivity FLOAT, INOUT nError INT)`.
"A new object's placement columns must hold one of the five forms … Its type and subtype decide which." (47-49)

**Runs only when `nError = 0`** (50), that is when every validator before it passed. Then one chain; inside each
arm at most one error:

```
if Type_bType = 16 and Type_bSubtype = 1:                                       -- 52   a ring
    if   period <> 0 or Position_dX <> 0 or Position_dY <> 0 or Position_dZ <> 0
                          -> ERR(21, 'A ring has no orbit, spin or position')                              -- 54-56
    elif Orbit_Spin_dB <= 0 or Orbit_Spin_dA <= Orbit_Spin_dB
                          -> ERR(21, 'A ring needs 0 < Orbit_Spin_dB < Orbit_Spin_dA')                     -- 57-59
elif Type_bType in (10, 12, 14, 16, 18):                                        -- 61   any other body
    if period <> 0 or Orbit_Spin_dA <> 0 or Orbit_Spin_dB <> 0
                          -> ERR(21, 'A body has no orbit or spin')                                        -- 63-65
elif period <> 0 and Orbit_Spin_dA > 0 and Orbit_Spin_dB > 0:                   -- 67   an orbit
    if fBrightness * fBrightness + fReflectivity * fReflectivity > 1
                          -> ERR(21, 'An orbit's axis (Properties_fBrightness, Properties_fReflectivity) is invalid')   -- 70-72
elif period <> 0:                                                               -- 74   a spin
    if Orbit_Spin_dA <> 0 or Orbit_Spin_dB <> 0
                          -> ERR(21, 'An orbit needs Orbit_Spin_dA and Orbit_Spin_dB, a spin neither')     -- 76-78
elif Orbit_Spin_dA <> 0 or Orbit_Spin_dB <> 0:                                  -- 80   a position
                          -> ERR(21, 'A position has no Orbit_Spin_dA or Orbit_Spin_dB')                   -- 82
```

The axis test squares the two FLOAT parameters (the caller's numbers already rounded to single) in double
arithmetic. So an open refuses the pair 0.6, 0.8: as singles their squares add to 1.0000000476837165.

#### 3.2.9 Validators of the five placement actions and of rotation and scale

Each starts with a class test (a chain of its own), then value tests (accumulate). Messages of the class tests:

- R = `A ring's placement is set by set_RMCObject_Ring`
- B = `A body's placement is set by set_RMCObject_Precession`

`call_RMCObject_Validate_Position.sql` (37-58): `IsRing_C = 1 -> ERR(21, R)` else `IsBody_C = 1 -> ERR(21, B)` (37-43);
then `ERR(21, 'Transform_Position_dX is NULL or NaN')`, `…_dY…`, `…_dZ…` (45-58).

`call_RMCObject_Validate_Spin.sql` (39-77): the same class test (39-45); then

```
Spin_dttxPeriod IS NULL -> ERR(21, 'Spin_dttxPeriod is NULL') ; else = 0 -> ERR(21, 'Spin_dttxPeriod is invalid')        -- 48-54
Spin_dttxOrigin IS NULL -> ERR(21, 'Spin_dttxOrigin is NULL')
  else NOT BETWEEN 0 AND ABS (Spin_dttxPeriod) -> ERR(21, 'Spin_dttxOrigin is invalid')                                 -- 56-62
ERR(21, 'Transform_Position_dX is NULL or NaN'), '…_dY…', '…_dZ…'                                                       -- 64-77
```

`call_RMCObject_Validate_Orbit.sql` (43-113): the same class test (43-49); then

```
Orbit_dttxPeriod IS NULL -> ERR(21, 'Orbit_dttxPeriod is NULL') ; else = 0 -> ERR(21, 'Orbit_dttxPeriod is invalid')     -- 52-58
Orbit_dttxOrigin IS NULL -> ERR(21, 'Orbit_dttxOrigin is NULL')
  else NOT BETWEEN 0 AND ABS (Orbit_dttxPeriod) -> ERR(21, 'Orbit_dttxOrigin is invalid')                               -- 60-66
Orbit_dA NULL -> ERR(21, 'Orbit_dA is NULL or NaN') ; else <= 0 -> ERR(21, 'Orbit_dA is invalid')                        -- 68-74
Orbit_dB NULL -> ERR(21, 'Orbit_dB is NULL or NaN') ; else <= 0 -> ERR(21, 'Orbit_dB is invalid')                        -- 76-82
ERR(21, 'Orbit_Precession_dX is NULL or NaN'), '…_dY…', '…_dZ…'                                                         -- 84-97
ERR(21, 'Orbit_Axis_dX is NULL or NaN'), ERR(21, 'Orbit_Axis_dY is NULL or NaN')                                         -- 99-107
if nError = 0 and Orbit_Axis_dX * Orbit_Axis_dX + Orbit_Axis_dY * Orbit_Axis_dY > 1 -> ERR(21, 'Orbit_Axis is invalid') -- 110-112
```

(the axis test here is on the DOUBLE parameters, before they are stored as singles). The two tests don't agree
at the edge. The `orbit` action accepts 0.6, 0.8, because 0.36 and 0.6400000000000001 add to exactly 1 in
doubles. The row then holds two singles whose squares pass 1, and the clamp of §2.3 sends a third axis number of
0. An open refuses the same pair (§3.2.8). A square that isn't finite (an axis number above about 1.3e154) is
an SQL error (inferred), answer -1.

`call_RMCObject_Validate_Precession.sql` (37-58): `IsRing_C = 1 -> ERR(21, R)` else
`IsBody_C = 0 -> ERR(21, 'The object isn't a body')` (37-43); then `ERR(21, 'Precession_dX is NULL or NaN')`,
`'Precession_dY is NULL or NaN'`, `'Precession_dZ is NULL or NaN'` (45-58).

`call_RMCObject_Validate_Ring.sql` (36-55): `IsRing_C = 0 -> ERR(21, 'The object isn't a ring')` (36-39); then

```
Ring_dInner NULL -> ERR(21, 'Ring_dInner is NULL or NaN') ; else <= 0           -> ERR(21, 'Ring_dInner is invalid')    -- 41-47
Ring_dOuter NULL -> ERR(21, 'Ring_dOuter is NULL or NaN') ; else <= Ring_dInner -> ERR(21, 'Ring_dOuter is invalid')    -- 49-55
```

`call_RMCObject_Validate_Rotation.sql` (37-55): `ERR(21, 'Transform_Rotation_dX is NULL or NaN')`, `_dY`, `_dZ`, `_dW`.
No unit-length test. `call_RMCObject_Validate_Scale.sql` (36-49): `ERR(21, 'Transform_Scale_dX is NULL or NaN')`,
`_dY`, `_dZ`. No sign test.

Which placement action an object accepts:

| object | position | spin | orbit | precession | ring |
|---|---|---|---|---|---|
| ring (16 / 1) | R | R | R | R | accepted |
| other body (10, 12, 14, 16, 18) | B | B | B | accepted | `The object isn't a ring` |
| anything else | accepted | accepted | accepted | `The object isn't a body` | `The object isn't a ring` |

---------------------------------------------------------------------------------------------------------------

## 4. The actions

Shape and result of every `set_RMCObject_*`: exactly the shape of `root.md` §6 with `call_RMCObject_Validate`,
`call_RMCObject_Log` and `twRMCObjectIx` in place of the root's (verified: the text from "IF bCommit = 1" to the
end is byte-identical across the thirteen attribute setters once the log constant's name is masked). So:
success `nResult = 0`; failure `nResult = -1 - (number of error rows)` with one result set of
`{ dwError, sError }` rows; one transaction, all or nothing; errors `-1` (event procedure failed), `-8`
`'Failed to log action'`, `-9` `'Failed to push events'`.

### 4.1 REST `update` — `get_RMCObject.sql`

Signature (25-30): `(IN sIPAddress VARCHAR (16), IN twRMCObjectIx BIGINT, OUT nResult BIGINT)`. No persona, no rights.

```
bType = the object's Type_bType (NULL if no such object)                        -- 57-59
if bType IS NULL: bError = 1                                                    -- 61-64
if bError = 0:
    Results += (0, ix)                                                          -- 68-72
    if bType <> 20: Results += (1, child) for RMCObject rows with parent class 71 and this parent index   -- 74-81
    else:           Results += (1, child) for RMTObject rows with parent class 71 and this parent index   -- 82-88
    CALL call_RMCObject_Select (0)                                              -- 91
    if bType <> 20: CALL call_RMCObject_Select (1) else CALL call_RMTObject_Select (1)    -- 92-97
    bCommit = 1
nResult = bCommit - bError - 1                                                  -- 105
```

- Found: `nResult = 0`; two result sets, column `Object`: [0] the object, `wFlags` 32; [1] its children,
  `wFlags` 16 — celestial children (`Json_RMCObject`), or, for a Surface, terrestrial children (`Json_RMTObject`,
  `root.md` §3.15). Child order: no ORDER BY (ascending index assumed, §8).
- Not found: `nResult = -2` and **no result set at all** (`aResultSet: []`); no error row is selected.
- No transaction, no writes.

### 4.2 `RMCObject:update` (and `subscribe` with class 71) — `get_RMCObject_Update.sql`

Signature (25-31): `(IN sIPAddress VARCHAR (16), IN twRPersonaIx BIGINT, IN twRMCObjectIx BIGINT, OUT nResult BIGINT)`

```
twRPersonaIx = IFNULL (…, 0) ; twRMCObjectIx = IFNULL (…, 0)                    -- 55-56
accumulate:
    twRPersonaIx  < 0   -> ERR(1, 'Session is invalid')                         -- 58-61
    twRMCObjectIx <= 0  -> ERR(2, 'CObject is invalid')                         -- 63-66
if nError = 0:
    bType = the object's Type_bType ; Results += (0, ix)                        -- 70-78
    if one row was added and bType IS NOT NULL:                                 -- 80
        if bType <> 20: Results += (1, child) for celestial children, ascending index     -- 82-91
        else:           Results += (1, child) for terrestrial children, ascending index   -- 92-100
        CALL call_RMCObject_Select (0)                                          -- 103
        if bType <> 20: CALL call_RMCObject_Select (1) else CALL call_RMTObject_Select (1)   -- 104-109
        bCommit = 1
    else: ERR(3, 'CObject does not exist')                                      -- 113
if bCommit = 0: SELECT dwError, sError FROM Error                               -- 117-120
nResult = bCommit - 1 - nError                                                  -- 125
```

- A persona of 0 is accepted (reading needs no rights).
- "Child" = parent class equal to the object's Self class (71) and parent index equal to the object's.
- Success: `nResult = 0`, two result sets as in 4.1, children in ascending index. A non-Surface object never
  lists terrestrial children and a Surface never lists celestial ones, although `nChildren` counts both kinds.
- Failure: one result set of error rows; `nResult = -2`, or `-3` when errors 1 and 2 both apply.

### 4.3 `search` (REST and `RMCObject:search`) — `search_RMCObject.sql`

Signature (25-34): `(IN sIPAddress VARCHAR (16), IN twRPersonaIx BIGINT, IN twRMCObjectIx BIGINT, IN dX DOUBLE, IN dY DOUBLE, IN dZ DOUBLE, IN sText VARCHAR (48))` —
**no OUT parameter**. `dX`, `dY`, `dZ` and `twRPersonaIx` are read by nothing.

INTENDED (the vendor's description, `Docs/RMCObject-Search.md` 7-106, and the SQL Server procedure, `SS/Procedures/RMCObject/search_RMCObject.sql` 24-167, in the MySQL file's own
terms; see §6 C1-C3):

```
bError = 0 ; bCommit = 0
bType = Type_bType of the object twRMCObjectIx (NULL if none)                   -- 54-56
if bType IS NULL: bError = 1                                                    -- 58-61
if bError = 0:
    sText = TRIM (IFNULL (sText, ''))            (leading and trailing spaces)  -- 65
    if sText <> '':
        Result = the first 10 rows of                                           -- 77-91
            every RMCObject o
            where o.Name_wsRMCObjectId LIKE sText + '%'
              and o.Type_bType BETWEEN bType + 1 AND 18
              and o is a descendant of twRMCObjectIx       (SQL Server only: line 88, 91 there; C3)
            with dFactor = POW (4.0, o.Type_bType - 7), dDistance = -1
            ordered by dFactor * (-1) DESC, o.Name_wsRMCObjectId     (= type ascending, then name)
        RESULT SET 0 (93-107): one row per entry, in that order, columns
            ObjectHead_wClass_Parent  = o.ObjectHead_Parent_wClass
            ObjectHead_twParentIx     = o.ObjectHead_Parent_twObjectIx
            ObjectHead_wClass_Object  = o.ObjectHead_Self_wClass
            ObjectHead_twObjectIx     = o.ObjectHead_Self_twObjectIx
            ObjectHead_wFlags, ObjectHead_twEventIz, Name_wsRMCObjectId, Type_bType, Type_bSubtype, Type_bFiction,
            dFactor, dDistance
        RESULT SET 1 (109-147): the celestial ancestors of every entry: for each entry, walk parent links while
            the parent is a celestial object (parent class and index equal to an RMCObject's Self class and
            index); one row per ancestor with the same first ten columns and  nAncestor  (1 = parent,
            2 = grandparent, …); ordered by the entry's position, then nAncestor. An ancestor shared by several
            entries appears once per entry. Roots are not listed.
    else:
        two empty result sets (each `SELECT NULL AS Unused LIMIT 0`)           -- 151-152
    bCommit = 1
else: ERR(1, 'twRMCObjectIx is invalid')                                        -- 157
if bCommit = 0: SELECT dwError, sError FROM Error                               -- 160-163
nResult = bCommit - bError - 1          (SQL Server: RETURN, line 166 there)
```

- Success: `nResult = 0`, two result sets (plain columns, not JSON text). Unknown object: `nResult = -2`, one
  result set `[ { dwError: 1, sError: 'twRMCObjectIx is invalid' } ]`.
- These columns are the stored values: `ObjectHead_wFlags` is the stored 32. `dFactor` is a number (type 8 -> 4,
  type 18 -> 4194304, type 12 -> 1024); `dDistance` is always -1.
- Only types strictly above the searched object's and at most 18 (Satellite) can match; Transport (19) and
  Surface (20) never do.
- `LIKE`: `%` and `_` inside `sText` are wildcards and `\` escapes; the comparison uses the column's collation
  `utf8mb4_unicode_ci` (`Tables/RMCObject.sql` 90), so it ignores case and accents (inferred), and the name
  ordering is that collation's.
- No transaction, no writes, no rights check.

LITERAL in MySQL: see §6 C1 and C2 — through the stock service the Socket.IO action always answers
`{ nResult: -1, aResultSet: [] }` and the REST route runs with its arguments shifted by one and reports
`'twRMCObjectIx is invalid'`.

### 4.4 `RMCObject:name` — `set_RMCObject_Name.sql`

Signature (25-32): `(IN sIPAddress VARCHAR (16), IN twRPersonaIx BIGINT, IN twRMCObjectIx BIGINT, IN Name_wsRMCObjectId VARCHAR (48), OUT nResult INT)`. `bOp` 1 (34).
Validate (72) -> `call_RMCObject_Validate_Name` (75) -> `call_RMCObject_Event_Name` (80), failure `ERR(-1, 'Failed to update RMCObject')` (85).

`call_RMCObject_Event_Name.sql` (25-69): `call_RMCObject_Event` (38); UPDATE the name (41-43); append
`('NAME', 71, ix, 0, 0, 16, twEventIz, Format_Change (Format_Name (name)), '{ }', '{ }')` (49-64).
Event object text: `{ "wsName": <S(name)> }`.

### 4.5 `RMCObject:owner` — `set_RMCObject_Owner.sql`

Signature (25-32): `(…, IN twRMCObjectIx BIGINT, IN Owner_twRPersonaIx BIGINT, OUT nResult INT)`. `bOp` 3 (34).
Validate (72) -> `call_RMCObject_Validate_Owner` (75) -> `call_RMCObject_Event_Owner` (80), failure
`ERR(-1, 'Failed to update RMCObject')` (85).

`call_RMCObject_Event_Owner.sql` (26-38): "The owner is not sent to the client, so a change of owner queues no
event." (25) Only `UPDATE RMCObject SET Owner_twRPersonaIx` (33-35) and the row-count test (37). It does not call
`call_RMCObject_Event`.

INTENDED: the owner is set, one log row, **no event, twEventIz unchanged**, no result set, `nResult = 0`.
LITERAL: `call_Event_Push` finds nothing to push and reports an error (`root.md` §1.2):
`ERR(-9, 'Failed to push events')`, ROLLBACK, `nResult = -2`. Every valid call fails (§6 C4).

### 4.6 `RMCObject:resource` — `set_RMCObject_Resource.sql`

Signature (25-34): `(…, IN twRMCObjectIx BIGINT, IN Resource_qwResource BIGINT, IN Resource_sName VARCHAR (48), IN Resource_sReference VARCHAR (128), OUT nResult INT)`. `bOp` 4 (36).
Validate (74) -> `call_RMCObject_Validate_Resource` (77) -> `call_RMCObject_Event_Resource` (82), `ERR(-1, 'Failed to update RMCObject')` (87).

`call_RMCObject_Event_Resource.sql` (25-76): Event (40); UPDATE the three columns (43-47); append
`('RESOURCE', 71, ix, 0, 0, 16, twEventIz, Format_Change (Format_Resource (<stored Type_bSubtype>, qwResource, sName, sReference)), '{ }', '{ }')` (53-71).
Event object text: `{ "Resource": { "qwResource": <I>, "sName": <S>, "sReference": <S> } }`, or for an attachment
point `{ "sAttachment": <S(sReference)> }`.

### 4.7 `RMCObject:bound` — `set_RMCObject_Bound.sql`

Signature (25-34): `(…, IN twRMCObjectIx BIGINT, IN Bound_dX DOUBLE, IN Bound_dY DOUBLE, IN Bound_dZ DOUBLE, OUT nResult INT)`. `bOp` 7 (36).
Validate (74) -> `call_RMCObject_Validate_Bound` (77) -> `call_RMCObject_Event_Bound` (82), `ERR(-1, 'Failed to update RMCObject')` (87).

`call_RMCObject_Event_Bound.sql` (25-73): Event (40); UPDATE (43-47); append
`('BOUND', …, Format_Change (Format_Bound (dX, dY, dZ)), '{ }', '{ }')` (53-68).
Event object text: `{ "dd3Bound": [<D>,<D>,<D>] }`.

### 4.8 `RMCObject:properties` — `set_RMCObject_Properties.sql`

Signature (25-36): `(…, IN twRMCObjectIx BIGINT, IN Properties_fMass, Properties_fGravity, Properties_fColor, Properties_fBrightness, Properties_fReflectivity FLOAT, OUT nResult INT)`. `bOp` 8 (38).
Validate (76) -> `call_RMCObject_Validate_Properties` (79) -> `call_RMCObject_Event_Properties` (84), `ERR(-1, 'Failed to update RMCObject')` (89).

`call_RMCObject_Event_Properties.sql` (25-88): "fBrightness and fReflectivity hold an orbit's axis, which only
set_RMCObject_Orbit changes." (45)

```
CALL call_RMCObject_Event                                                       -- 42
UPDATE: fMass, fGravity, fColor = the parameters ;
        fBrightness, fReflectivity = the parameters UNLESS the stored row is in orbit form
        (Orbit_Spin_dttxPeriod <> 0 and Orbit_Spin_dA > 0 and Orbit_Spin_dB > 0), in which case both are kept   -- 46-52
append ('PROPERTIES', 71, ix, 0, 0, 16, twEventIz,
        Format_Change (Format_Properties_C (<stored type>, fMass, fGravity, fColor) + Format_Placement_C (<the row after the update>)),
        '{ }', '{ }')                                                           -- 58-83
```

Event object text: `{ "fMass": <F>, "fGravity": <F>, "rgbColor": "RRGGBB"` (or `"fTemperature": <I>`) followed by
the whole placement (§2.3) and ` }`. In orbit form the caller's brightness and reflectivity are silently dropped.

### 4.9 `RMCObject:position` — `set_RMCObject_Position.sql`

Signature (27-36): `(…, IN twRMCObjectIx BIGINT, IN Transform_Position_dX, _dY, _dZ DOUBLE, OUT nResult INT)`. `bOp` 17 (38).
(The file first drops the old `set_RMCObject_Transform`, 21.)
Validate (76) -> `call_RMCObject_Validate_Position` (79) -> `call_RMCObject_Event_Position` (84), `ERR(-1, 'Failed to update RMCObject')` (89).

`call_RMCObject_Event_Position.sql` (27-89):

```
CALL call_RMCObject_Event                                                       -- 42
UPDATE, reading the OLD row for the test:                                       -- 47-57
    if the old row was in orbit form: fBrightness = 0, fReflectivity = 0 (else both kept)
    Orbit_Spin_dttxPeriod = 0 ; Orbit_Spin_dttxOrigin = 0 ; Orbit_Spin_dA = 0 ; Orbit_Spin_dB = 0
    Transform_Position = the parameters
append ('POSITION', 71, ix, 0, 0, 16, twEventIz, Format_Change (Format_Placement_C (<the row after the update>)), '{ }', '{ }')   -- 63-84
```

"fBrightness and fReflectivity hold an orbit's axis, so they reset to 0 when the orbit goes." (45)
Event object text for a valid target: `{ "dp3Position": [<D>,<D>,<D>]` + optional `, "fBrightness": <F>` +
optional `, "fReflectivity": <F>` + ` }`.

### 4.10 `RMCObject:spin` — `set_RMCObject_Spin.sql`

Signature (25-36): `(…, IN twRMCObjectIx BIGINT, IN Spin_dttxPeriod BIGINT, IN Spin_dttxOrigin BIGINT, IN Transform_Position_dX, _dY, _dZ DOUBLE, OUT nResult INT)`. `bOp` 19 (38).
Validate (76) -> `call_RMCObject_Validate_Spin` (79) -> `call_RMCObject_Event_Spin` (84), `ERR(-1, 'Failed to update RMCObject')` (89).

`call_RMCObject_Event_Spin.sql` (25-89): as 4.9 but the UPDATE (47-57) sets
`Orbit_Spin_dttxPeriod = Spin_dttxPeriod`, `Orbit_Spin_dttxOrigin = Spin_dttxOrigin`, `dA = 0`, `dB = 0`, the
position, and the same orbit-axis reset; sType `SPIN` (65).
Event object text: `{ "Spin": { "dttxPeriod": <I>, "dttxOrigin": <I> }, "dp3Position": [<D>,<D>,<D>]` + the optional
brightness and reflectivity + ` }`.

### 4.11 `RMCObject:orbit` — `set_RMCObject_Orbit.sql`

Signature (27-42): `(…, IN twRMCObjectIx BIGINT, IN Orbit_dttxPeriod BIGINT, IN Orbit_dttxOrigin BIGINT, IN Orbit_dA DOUBLE, IN Orbit_dB DOUBLE, IN Orbit_Precession_dX, _dY, _dZ DOUBLE, IN Orbit_Axis_dX DOUBLE, IN Orbit_Axis_dY DOUBLE, OUT nResult INT)`. `bOp` 18 (44).
(The file first drops the old `set_RMCObject_Orbit_Spin`, 21.)
Validate (82) -> `call_RMCObject_Validate_Orbit` (85) -> `call_RMCObject_Event_Orbit` (90), `ERR(-1, 'Failed to update RMCObject')` (95).

`call_RMCObject_Event_Orbit.sql` (27-94): "An orbit keeps its precession in Transform_Position and its axis in
fBrightness and fReflectivity." (51)

```
CALL call_RMCObject_Event                                                       -- 48
UPDATE: Properties_fBrightness = Orbit_Axis_dX ; Properties_fReflectivity = Orbit_Axis_dY   (rounded to single)
        Orbit_Spin_dttxPeriod, _dttxOrigin, _dA, _dB = the parameters
        Transform_Position = Orbit_Precession                                   -- 52-62
append ('ORBIT', 71, ix, 0, 0, 16, twEventIz, Format_Change (Format_Placement_C (<the row after the update>)), '{ }', '{ }')   -- 68-89
```

Event object text: `{ "Orbit": { "dttxPeriod": <I>, "dttxOrigin": <I>, "dA": <D>, "dB": <D>, "d3Precession": [<D>,<D>,<D>], "dv3Axis": [<D>,<D>,<D>] } }`.
The previous brightness and reflectivity are overwritten and lost.

### 4.12 `RMCObject:precession` — `set_RMCObject_Precession.sql`

Signature (25-34): `(…, IN twRMCObjectIx BIGINT, IN Precession_dX, Precession_dY, Precession_dZ DOUBLE, OUT nResult INT)`. `bOp` 23 (36).
Validate (74) -> `call_RMCObject_Validate_Precession` (77) -> `call_RMCObject_Event_Precession` (82), `ERR(-1, 'Failed to update RMCObject')` (87).

`call_RMCObject_Event_Precession.sql` (25-87): as 4.9 with the position columns set from `Precession_*` (45-55);
sType `PRECESSION` (63). Event object text: `{ "dv3Precession": [<D>,<D>,<D>]` + optional brightness and
reflectivity + ` }`.

### 4.13 `RMCObject:ring` — `set_RMCObject_Ring.sql`

Signature (25-33): `(…, IN twRMCObjectIx BIGINT, IN Ring_dInner DOUBLE, IN Ring_dOuter DOUBLE, OUT nResult INT)`. `bOp` 20 (35).
Validate (73) -> `call_RMCObject_Validate_Ring` (76) -> `call_RMCObject_Event_Ring` (81), `ERR(-1, 'Failed to update RMCObject')` (86).

`call_RMCObject_Event_Ring.sql` (25-86): Event (39); UPDATE (44-54): the orbit-axis reset, period 0, origin 0,
`Orbit_Spin_dA = Ring_dOuter`, `Orbit_Spin_dB = Ring_dInner`, position 0, 0, 0; sType `RING` (62).
Event object text: `{ "Ring": { "dInner": <D>, "dOuter": <D> }` + optional brightness and reflectivity + ` }`.

### 4.14 `RMCObject:rotation` — `set_RMCObject_Rotation.sql`

Signature (25-35): `(…, IN twRMCObjectIx BIGINT, IN Transform_Rotation_dX, _dY, _dZ, _dW DOUBLE, OUT nResult INT)`. `bOp` 21 (37).
Validate (75) -> `call_RMCObject_Validate_Rotation` (78) -> `call_RMCObject_Event_Rotation` (83), `ERR(-1, 'Failed to update RMCObject')` (88).
`call_RMCObject_Event_Rotation.sql` (25-81): Event (41); UPDATE (44-49); sType `ROTATION` (57).
Event object text: `{ "dq4Rotation": [<D>,<D>,<D>,<D>] }`. Any object, any form.

### 4.15 `RMCObject:scale` — `set_RMCObject_Scale.sql`

Signature (25-34): `(…, IN twRMCObjectIx BIGINT, IN Transform_Scale_dX, _dY, _dZ DOUBLE, OUT nResult INT)`. `bOp` 22 (36).
Validate (74) -> `call_RMCObject_Validate_Scale` (77) -> `call_RMCObject_Event_Scale` (82), `ERR(-1, 'Failed to update RMCObject')` (87).
`call_RMCObject_Event_Scale.sql` (25-79): Event (40); UPDATE (43-47); sType `SCALE` (55).
Event object text: `{ "dd3Scale": [<D>,<D>,<D>] }`.

For 4.4 and 4.6-4.15, the writes on success, in order: the object's twEventIz + 1; the column update; one
RMCObjectLog row; one RMEvent row with Self (71, the object), Child (0, 0), wFlags 16, twEventIz = the counter
before the increment, sJSON_Child `{ }`, sJSON_Change `{ }`. No result set.

### 4.16 Open and close under a celestial object

`set_RMCObject_RMCObject_Open.sql` — `RMCObject:rmcobject_open`. Same text as `set_RMRoot_RMCObject_Open.sql`
(`root.md` §6.4), same line numbers, with (diffed): first data parameter `twRMCObjectIx` (the parent);
`bOp` 11 (64); `call_RMCObject_Validate` (104); every validator called with `(71, twRMCObjectIx, 0, …)` (107-114),
so the parent/child type rules of §1.3 apply; `call_RMCObject_Validate_Placement` (115) unchanged;
`call_RMCObject_Event_RMCObject_Open` (120); result set `SELECT twRMCObjectIx_Open AS twRMCObjectIx` (123);
`ERR(-1, 'Failed to insert RMCObject')` (127); `call_RMCObject_Log` (135).

`call_RMCObject_Event_RMCObject_Open.sql` (25-100): `call_RMCObject_Event` on the parent (67); INSERT RMCObject with
parent `(71, twRMCObjectIx)`, Self class 71, twEventIz 0, wFlags 32 (71-72); `LAST_INSERT_ID ()` (78); append
`('RMCOBJECT_OPEN', 71, twRMCObjectIx, 71, new, 1, twEventIz, '{ }', Format_Change (Format_RMCObject (new)), '{ }')` (80-95).

`set_RMCObject_RMCObject_Close.sql` — `RMCObject:rmcobject_close`. Same text as `root.md` §6.5 with `bOp` 12 (36),
`call_RMCObject_Validate` (78), the same two counts (81-91), `ERR(5, 'twRMCObjectIx_Close is invalid')` (95),
`ERR(6, 'twRMCObjectIx_Close is not empty')` (98), `call_RMCObject_Event_RMCObject_Close` (104),
`ERR(-1, 'Failed to delete RMCObject')` (109). `call_RMCObject_Event_RMCObject_Close.sql` (25-97): lists (38-53),
`call_RMCObject_Event` on the parent (55), the three deletes (59, 64, 69), event
`('RMCOBJECT_CLOSE', 71, twRMCObjectIx, 71, twRMCObjectIx_Close, 2, twEventIz, '{ }', '{ }', '{ }')` (74-89).
Nothing stops `twRMCObjectIx_Close` from being the parent itself or an ancestor of it: the parent's counter is
incremented, then the subtree including the parent is deleted, the event is queued, and the log row names the
deleted parent.

`set_RMCObject_RMTObject_Open.sql` — `RMCObject:rmtobject_open`. Same text as `root.md` §6.6 with `bOp` 13 (63),
`call_RMCObject_Validate` (107), the terrestrial validators called with `(71, twRMCObjectIx, 0, …)` (110-129) — so
`call_RMTObject_Validate_Type` requires the parent to be a Surface (`root.md` §5.2) — `ERR(99, 'bCoord is invalid')` (131),
`call_RMCObject_Event_RMTObject_Open` (137), the matrix (140-152), `call_RMTMatrix_Relative (71, twRMCObjectIx, new)`
(154; the copy branch, `root.md` §5.5 and §9 B4), result set `SELECT twRMTObjectIx_Open AS twRMTObjectIx` (156),
`ERR(-1, 'Failed to insert RMTObject')` (160). `call_RMCObject_Event_RMTObject_Open.sql` (25-96):
`call_RMCObject_Event` (63); INSERT RMTObject with parent `(71, twRMCObjectIx)` (66-68); event
`('RMTOBJECT_OPEN', 71, twRMCObjectIx, 72, new, 1, twEventIz, '{ }', Format_Change (Format_RMTObject (new)), '{ }')` (76-91).

`set_RMCObject_RMTObject_Close.sql` — `RMCObject:rmtobject_close`. Same text as `root.md` §6.7 with `bOp` 14 (36),
`ERR(5, 'twRMTObjectIx_Close is invalid')` (95), `ERR(6, 'twRMTObjectIx_Close is not empty')` (98),
`ERR(-1, 'Failed to delete RMTObject')` (109). `call_RMCObject_Event_RMTObject_Close.sql` (25-87): lists (40-49),
`call_RMCObject_Event` (51), deletes (55, 60), event
`('RMTOBJECT_CLOSE', 71, twRMCObjectIx, 72, twRMTObjectIx_Close, 2, twEventIz, '{ }', '{ }', '{ }')` (65-80; the
sType here is correctly upper case, line 67).

As under a root: a close does not check that the closed object exists (it then fails with -1) or that it is a
child of the named parent.

### 4.17 `RMCObject:type` — `set_RMCObject_Type.sql`

Signature (25-34): `(…, IN twRMCObjectIx BIGINT, IN Type_bType, Type_bSubtype, Type_bFiction TINYINT UNSIGNED, OUT nResult INT)`. `bOp` 2 (36).

```
CALL call_RMCObject_Validate                                                    -- 74
if nError = 0: ERR(21, 'A celestial object's type can't be changed')            -- 77-80
```

"Several columns mean different things for different types, so a new type would misread them." (76)
So the action **always fails**: with a valid caller and object the answer is `nResult = -2` and
`[ { dwError: 21, sError: 'A celestial object's type can't be changed' } ]`; otherwise the one error of
`call_RMCObject_Validate`. Nothing is written. This is deliberate and the same in SQL Server
(`SS/Procedures/RMCObject/set_RMCObject_Type.sql` 62). The rest of the procedure (82-96: `call_RMCObject_Validate_Type`,
`call_RMCObject_Event_Type`) and `call_RMCObject_Event_Type.sql` (25-85) can never run; for the record that
procedure would update the three type columns and queue `TYPE` with the object text
`{ "bType": …, "bSubtype": …, "bFiction": …` + placement + colour + resource + ` }` (64-73).

---------------------------------------------------------------------------------------------------------------

## 5. Summary of celestial events

Self is always (71, the object or the parent), `sJSON_Change` is always `{ }`, `twEventIz` is Self's counter
before the action's increment.

| action | sType | Child | wFlags | sJSON_Object | sJSON_Child |
|---|---|---|---|---|---|
| name | `NAME` | 0, 0 | 16 | `{ "wsName": <S> }` | `{ }` |
| owner | none (intended) | | | | |
| resource | `RESOURCE` | 0, 0 | 16 | `{ "Resource": {…} }` or `{ "sAttachment": <S> }` | `{ }` |
| bound | `BOUND` | 0, 0 | 16 | `{ "dd3Bound": […] }` | `{ }` |
| properties | `PROPERTIES` | 0, 0 | 16 | `{ "fMass", "fGravity", "rgbColor" or "fTemperature", placement }` | `{ }` |
| position | `POSITION` | 0, 0 | 16 | `{ placement }` | `{ }` |
| spin | `SPIN` | 0, 0 | 16 | `{ placement }` | `{ }` |
| orbit | `ORBIT` | 0, 0 | 16 | `{ placement }` | `{ }` |
| precession | `PRECESSION` | 0, 0 | 16 | `{ placement }` | `{ }` |
| ring | `RING` | 0, 0 | 16 | `{ placement }` | `{ }` |
| rotation | `ROTATION` | 0, 0 | 16 | `{ "dq4Rotation": […] }` | `{ }` |
| scale | `SCALE` | 0, 0 | 16 | `{ "dd3Scale": […] }` | `{ }` |
| type | none (always refused) | | | | |
| rmcobject_open | `RMCOBJECT_OPEN` | 71, new | 1 | `{ }` | celestial fields (§2.4 in braces) |
| rmcobject_close | `RMCOBJECT_CLOSE` | 71, closed | 2 | `{ }` | `{ }` |
| rmtobject_open | `RMTOBJECT_OPEN` | 72, new | 1 | `{ }` | terrestrial fields |
| rmtobject_close | `RMTOBJECT_CLOSE` | 72, closed | 2 | `{ }` | `{ }` |

"placement" = the whole `Format_Placement_C` text of the row after the change (§2.3), so a placement event always
carries the complete form, including brightness and reflectivity when they are not negative.

---------------------------------------------------------------------------------------------------------------

## 6. Plainly broken (celestial scope; see also `root.md` §9 B2, B4, B5, which apply here too)

We implement the INTENDED column.

| # | where | what literally happens | what was evidently intended | evidence |
|---|---|---|---|---|
| C1 | `search_RMCObject.sql` 25-34: no `OUT nResult`; 167: `SET nError = bCommit - bError - 1` | The service always appends `@result` as a last argument (`root.md` §0.2). Socket.IO sends 8 arguments to a 7-parameter procedure: SQL error, answer `{ nResult: -1, aResultSet: [] }`. REST sends 7 (no persona), so every value lands one parameter early: `twRPersonaIx` gets the object index, `twRMCObjectIx` gets `dX`, `dX` gets `dY`, `dY` gets `dZ`, `dZ` gets `sText` (an SQL error if it is not numeric), `sText` gets NULL. `@result` is never assigned, so `nResult` is whatever an earlier call left on that pooled connection, or null. | An eighth parameter `OUT nResult` receiving `bCommit - bError - 1`. | `SS/Procedures/RMCObject/search_RMCObject.sql` 166: `RETURN @bCommit - @bError - 1`; every other MySQL top-level procedure has `OUT nResult`; line 167 computes the value and stores it in an unrelated local. The Socket.IO parameter list (`RMCObject.js` 61) plus persona matches the seven IN parameters exactly. The vendor is of two minds: "Return 0 on success, negative otherwise (SQL Server's return value; MySQL's `nResult` output)" for "every procedure" (`Docs/Core-Concepts.md` 198-205), but its MySQL example is `CALL search_RMCObject('127.0.0.1', 1, 1, 0, 0, 0, 'Ear');` with no output argument (`Docs/RMCObject-Search.md` 79) — the signature as it stands. See §9.1. |
| C2 | `search_RMCObject.sql` 38: `DECLARE bError INT;` (no default) | `bError` is NULL unless the object is missing (then 1). `IF bError = 0` (63) is never true, so every call takes the ELSE branch: one error row `1, 'twRMCObjectIx is invalid'`, no search. | `DEFAULT 0`: a known object searches. | `SS` line 44: `@bError INT = 0`; the sibling `get_RMCObject.sql` 35: `DECLARE bError INT DEFAULT 0`. The vendor: an error result set only "if validation fails", its one code "1, twRMCObjectIx is invalid" (`Docs/RMCObject-Search.md` 23, 97-106); a known object returns the two result sets. |
| C3 | `search_RMCObject.sql` 83-91: no descendant test | (If C1 and C2 were repaired) the search would cover every celestial object in the database; `twRMCObjectIx` would only supply the type floor. | Only descendants of `twRMCObjectIx`. | `SS` 88, 91: `CROSS APPLY (SELECT dbo.Descendant_C (71, @twRMCObjectIx, o.ObjectHead_Self_wClass, o.ObjectHead_Self_twObjectIx) AS bDescendant)` … `AND i.bDescendant = 1`. `Functions/Descendant_C.sql` exists in the MySQL tree (25-64) and nothing calls it. `Descendant_C (A_class, A_ix, D_class, D_ix)` = the number of rows on the path from D up through its celestial ancestors (D included) whose Self is A: 1 when A is D or an ancestor of D, else 0. Settled by the vendor: "Searches for celestial objects by name within a subtree" (`Docs/RMCObject-Search.md` 7) and "Searches descendants of the specified object (not ancestors or siblings)" (86). |
| C4 | `set_RMCObject_Owner.sql` 96 with `ETL/call_Event_Push.sql` 40 | A valid owner change fails with `-9 'Failed to push events'` and is rolled back. | It succeeds with no event (§4.5). | `root.md` §9 B2. Vendor: "Changes the owner of the celestial object. The owner is not sent to clients, so no event is recorded and `ObjectHead_twEventIz` does not advance." (`Docs/RMCObject-Call.md` 89). |
| C5 | REST route `search` (`RMCObject.js` 41-47, `RunQuery`) | Even with C1 repaired the REST call would send no persona and so one argument too few. | Not determinable (§8 item 3). | The SQL Server adapter has the same gap (named parameter `@twRPersonaIx` not supplied). The vendor documentation never mentions the REST routes. |

Deliberate, not broken: `set_RMCObject_Type` always refuses (§4.17); the code after the refusal is dead on
purpose.

---------------------------------------------------------------------------------------------------------------

## 7. Changed since main (against `scratchpad/spec/celestial.md`)

Actions

- Removed: `RMCObject:transform` (`set_RMCObject_Transform`) and `RMCObject:orbit_spin` (`set_RMCObject_Orbit_Spin`).
- New (7): `RMCObject:position`, `RMCObject:rotation`, `RMCObject:scale` (the old transform, split);
  `RMCObject:orbit`, `RMCObject:spin` (the old orbit_spin, split and extended with precession, axis and
  position); `RMCObject:precession`; `RMCObject:ring`. Socket.IO action count 15 -> 20.
- The REST route `POST /rmcobject/update` now has its procedure (`get_RMCObject.sql` is new).
- `RMCObject:type` now always refuses.
- `RMCObject:owner` no longer queues an `OWNER` event.
- `rmcobject_open` field names: `Orbit_Spin_tmPeriod` -> `Orbit_Spin_dttxPeriod`, `Orbit_Spin_tmOrigin` ->
  `Orbit_Spin_dttxOrigin`; a new validator `call_RMCObject_Validate_Placement` ties the placement columns to the
  type.

Procedures: new `call_RMCObject_Validate_Orbit`, `_Placement`, `_Position`, `_Precession`, `_Ring`, `_Rotation`,
`_Scale`, `_Spin`; new `call_RMCObject_Event_Orbit`, `_Position`, `_Precession`, `_Ring`, `_Rotation`, `_Scale`,
`_Spin`; removed `call_RMCObject_Event_Transform`, `call_RMCObject_Event_Orbit_Spin`
(`call_RMCObject_Validate_Transform` and `_Orbit_Spin` remain, used only when opening). New functions `IsBody_C`,
`IsRing_C`, `Format_Digits`, `Format_Json_String`, `Format_Change`, `Format_Placement_C`, `Format_Orbit`,
`Format_Spin`, `Format_Ring`, `Format_Precession`, `Format_Position`, `Format_Rotation`, `Format_Scale`,
`Format_Color_C`, `Format_RMCObject`, `Json_RMCObject`.

Types

- Renumbered: Black Hole 5 -> 8, Moon 13 -> 14, Debris 14 -> 16, Satellite 15 -> 18, Transport 16 -> 19,
  Surface 17 -> 20. New: 5 Galaxy Sector, 13 Moon System, 15 Debris System, 17 Satellite System. Gone:
  Constellation (old 8). The constants follow: Satellite 15 -> 18 (search ceiling), Surface 17 -> 20.
- New rules: subtype 255 (attachment point) cannot be entered or left by a type change; bodies and rings.

Object shape (the old text was `{ pObjectHead, twRMCObjectIx, pName, pType, pOwner, pResource, pTransform,
pOrbit_Spin, pBound, pProperties, nChildren }`, each `p…` a sub-object)

- Now one flat object: `ObjectHead` (nested Parent / Self), `bType`, `bSubtype`, `bFiction`, `wsName`, the
  placement, `dq4Rotation`, `dd3Scale`, `dd3Bound`, `Resource` or `sAttachment`, `fMass`, `fGravity`,
  `rgbColor` or `fTemperature`, `nChildren`.
- `wsRMCObjectId` -> `wsName`. Owner removed. The repeated index member `twRMCObjectIx` removed. `nChildren`
  kept (one space after its colon now; the old text had two).
- `pTransform { Position, Rotation, Scale }` -> the form-dependent placement plus `dq4Rotation`, `dd3Scale`.
- `pOrbit_Spin { tmPeriod, tmOrigin, dA, dB }` -> one of `Orbit { dttxPeriod, dttxOrigin, dA, dB, d3Precession,
  dv3Axis }`, `Spin { dttxPeriod, dttxOrigin }` + `dp3Position`, `Ring { dInner, dOuter }`, `dv3Precession`,
  `dp3Position`.
- `pProperties { fMass, fGravity, fColor, fBrightness, fReflectivity }` -> `fMass`, `fGravity`, and `fColor`
  replaced by `rgbColor` (six hex digits, a string) or `fTemperature` (an integer, stars); `fBrightness` and
  `fReflectivity` move next to the placement, are omitted when negative, and in the orbit form are reused as
  the orbit axis.
- `pBound { Max }` -> `dd3Bound`.
- Numbers and strings: `root.md` §8.

Events: `pObject` of a change is the flat fragment in braces; the placement events always carry the whole
placement; the control block is nested (`root.md` §8). New sTypes `POSITION`, `ROTATION`, `SCALE`, `ORBIT`,
`SPIN`, `PRECESSION`, `RING`; gone `TRANSFORM`, `ORBIT_SPIN`, `OWNER`, and in practice `TYPE`.

Storage: the meaning of the position, orbit and brightness/reflectivity columns now depends on the form (§1.3);
stored transforms were converted from Y-up to Z-up by the version 3 migration (`003` 141-169 for celestial rows:
position `(x, -z, y)`, rotation `(qx, -qz, qy, qw)`, scale and bound `(x, z, y)`).

Search: the same procedure text apart from the Satellite constant (15 -> 18); it was and is unusable in MySQL
(the old spec recorded the same missing OUT parameter and NULL `bError`).

---------------------------------------------------------------------------------------------------------------

## 8. Could not be determined from the source

1. (Settled, §9.1.) The search covers descendants only: the vendor says "Searches descendants of the specified
   object (not ancestors or siblings)" (`Docs/RMCObject-Search.md` 86).
2. How `ROUND (fColor)` treats an exact half in MySQL for a FLOAT (to even, or away from zero); SQL Server's
   `ROUND (@fColor, 0)` (`SS/Functions/Format_Properties_C.sql` 39) rounds away from zero. A colour or a
   temperature is normally a whole number, so this shows only for values ending in `.5`. MySQL's manual says
   `ROUND` of an approximate value follows the C library, which on most systems rounds a half to the even
   integer (inferred). The Lean model takes the even integer. Measured since: 0.5, 1.5, 2.5 and 3.5 give 0, 2, 2
and 4 (`measured.md`), and two steps of the script hold it.
3. What the REST `search` route should pass as persona (§6 C5). The procedure does not use the persona, so any
   value gives the same answer.
4. Engine and driver behaviour listed in `root.md` §10 (sql_mode, number text, JSON_QUOTE details, libm,
   unordered result rows, matched-versus-changed row counts).
5. Collation effects in `search` (case and accent folding, name order): the column's declared collation is
   `utf8mb4_unicode_ci`, but its exact comparison tables are the engine's.
6. Whether a close may name an object outside the parent's children, or the parent itself (§4.16). Both trees
   allow it; nothing states it is wanted.

---------------------------------------------------------------------------------------------------------------

## 9. Against the vendor's documentation

Read: `stock003/MSF_Map_Db/Docs/` — `RMCObject.md`, `RMCObject-Get.md`, `RMCObject-Set.md`, `RMCObject-Call.md`,
`RMCObject-Search.md`, `Core-Concepts.md`, `Event-System.md`, `Database-Schema.md`, `Glossary.md`. The documentation
describes version-003 (`root.md` §11, "Vintage"): it has the seven new placement procedures, the five forms, types
0-20 and the flat object text. The general disagreements of `root.md` §11.3 (items 2, 3, 4, 9, 10, 12, 14, 15, 16)
apply to celestial objects in the same way and are not repeated.

### 9.1 What it says about each "plainly broken" item (§6)

| item | documentation | settles it? |
|---|---|---|
| C1 search has no `OUT nResult` | General rule: "Every procedure follows the same pattern … Return 0 on success, negative otherwise (SQL Server's return value; MySQL's `nResult` output)." (`Docs/Core-Concepts.md` 198-205). Specific example: `CALL search_RMCObject('127.0.0.1', 1, 1, 0, 0, 0, 'Ear');` (`Docs/RMCObject-Search.md` 79) — seven arguments, no output | Not cleanly. The example documents the MySQL signature exactly as it is (and as the stock service cannot call it). The general rule, the SQL Server `RETURN` and the service's fixed `@result` argument all point to an `nResult`. We keep: `nResult = 0` on success, `-2` with the error row on an unknown object. |
| C2 `bError` without default | "Two result sets (or an error result set if validation fails)" (`Docs/RMCObject-Search.md` 23); the only error is "1, twRMCObjectIx is invalid" (104-106) | Yes: a known object searches. |
| C3 no descendant filter | "Searches for celestial objects by name within a subtree" (`Docs/RMCObject-Search.md` 7); "`@twRMCObjectIx` … Root object to search from" (15); "Searches descendants of the specified object (not ancestors or siblings)" (86) | **Yes: descendants only.** |
| C4 owner fails at the push | "Changes the owner of the celestial object. The owner is not sent to clients, so no event is recorded and `ObjectHead_twEventIz` does not advance." (`Docs/RMCObject-Call.md` 89); `Docs/Event-System.md` 97 | Yes: success, no event, counter unchanged. |
| C5 REST search without persona | The documentation does not mention the service or its REST routes | No. |
| `set_RMCObject_Type` always refuses | "Always fails: a celestial object's type can't be changed" (`Docs/RMCObject.md` 87); "once the object is validated, the procedure fails with error 21, "A celestial object's type can't be changed", and changes nothing" (`Docs/RMCObject-Set.md` 44); "Its only caller … always fails" (`Docs/RMCObject-Call.md` 46); `Docs/Event-System.md` 85, 95 lists `TYPE` for RMTObject and RMPObject only | Yes: deliberate, as §4.17 has it. |

### 9.2 What it says about each undeterminable item (§8)

| item | documentation |
|---|---|
| 1 descendant filter | Settled: descendants only (C3 above). |
| 2 rounding of a half colour | Nothing: "Colour as 0xRRGGBB; a star's temperature in kelvin" (`Docs/Database-Schema.md` 62). Not settled. |
| 3 REST search persona | Nothing. Not settled. |
| 4 engine and driver behaviour | Nothing (`root.md` §11.2). |
| 5 collation in search | "Matches objects where `Name_wsRMCObjectId` starts with `@sText`" and ranking by "Alphabetical name" (`Docs/RMCObject-Search.md` 87, 92). Nothing on case or accents. Not settled. |
| 6 close of a non-child or of the parent | "Deletes a celestial child object." / "`@twRMCObjectIx_Close` … Child object to delete" (`Docs/RMCObject-Set.md` 701, 710). The intent is that it is a child; no check and no error is documented, and neither tree has one. Behaviour on violation not settled. |

Also confirmed where the first pass relied on the code alone: the form table and its order
(`Docs/Database-Schema.md` 66-74); which action places which object (`Docs/RMCObject-Set.md` 120-126;
`Docs/RMCObject-Call.md` 1324); "leaving an orbit resets them to 0" (`Docs/RMCObject-Set.md` 118); brightness and
reflectivity "ignored on an orbit" in `properties` (481, 493-494); "plus `fBrightness` and `fReflectivity` outside
an orbit when they are not negative" (`Docs/Event-System.md` 75); "An orbit's precession key is `d3Precession`
while a body's is `dv3Precession`; both are as written" (`Docs/Core-Concepts.md` 147); the placement validator
"Runs after the other validators and only if they passed" (`Docs/RMCObject-Call.md` 1260); "Brightness and
reflectivity may have any sign" (1171); "no object's subtype can change to or from 255" (`Docs/Event-System.md` 95);
`get_RMCObject_Update` returning "terrestrial objects if it is a surface (type 20), celestial objects otherwise"
(`Docs/RMCObject-Get.md` 20); the `PROPERTIES` event carrying "`fMass`, `fGravity`, the colour, the placement"
(`Docs/Event-System.md` 92) and the `TYPE` event order type, placement, colour, resource
(`Docs/RMCObject-Call.md` 79-83).

### 9.3 Where documentation and code disagree (celestial)

| # | documentation | version-003 code | which to follow |
|---|---|---|---|
| 1 | Search result column `dDistance`: "Distance from search origin"; `@dX` "Search origin X (for proximity ranking)"; results "ranked by: Type factor (closer types ranked higher), Distance from search origin, Alphabetical name" (`Docs/RMCObject-Search.md` 16, 40, 89-92) | `dX`, `dY`, `dZ` are read by nothing; `dDistance` is the constant -1; the order is `dFactor * (-1) DESC`, name — lower type number first, then name (`search_RMCObject.sql` 85-90; the distance expression is commented out in SQL Server, lines 86-87 there) | Code. Distance ranking is documented intent that neither tree implements. |
| 2 | "Only searches objects of type greater than the root" (`Docs/RMCObject-Search.md` 88) | Also an upper limit: type at most 18, Satellite (`search_RMCObject.sql` 89) | Code. |
| 3 | Search MySQL call has no `@nResult` (`Docs/RMCObject-Search.md` 79) | Same in the code; the service cannot call it (§6 C1) | See 9.1 C1. |
| 4 | `get_RMCObject`: "The same two result sets as `get_RMCObject_Update`." (`Docs/RMCObject-Get.md` 68) and nothing about a missing object | Missing object: no result set at all and `nResult = -2`, no error row (§4.1); and no ORDER BY on the children | Code. |
| 5 | Number and array text in examples: `"dA": 149598023000`, `"dd3Bound": [6371000, 6371000, 6371000]`, `"fReflectivity": 0.3`, `"dq4Rotation": [0, 0, 0.119, 0.993]`, `"fMass": 3e-06` (`Docs/RMCObject-Call.md` 82, 193, 344, 422, 517) | `1.49598023e+11`, `[6.371e+6,6.371e+6,6.371e+6]`, `3e-1`, `[0,0,1.19e-1,9.93e-1]`, `3e-6` (`root.md` §3.1-3.4) | Code. The examples show values, not bytes. |
| 6 | Resource event example: under the sentence "An attachment point (subtype 255) writes `sAttachment` instead of `Resource`" the example shows a `Resource` (`Docs/RMCObject-Call.md` 467-470) | An attachment point's event is `{ "sAttachment": … }` (§4.6) | Code; the sentence agrees, the example is of the other case. |
| 7 | "Generates close events for all deleted objects" (`Docs/RMCObject-Set.md` 739, 784); "All set procedures generate events." (3) | One close event; owner and (always-refused) type queue none | Code and `Docs/Event-System.md` 97, 124. |
| 8 | MySQL examples of internal procedures without `OUT bError`: `CALL call_RMCObject_Event_Name(4, 'Terra');` (`Docs/RMCObject-Call.md` 31), `call_RMCObject_Event(4, @twEventIz)` (1379); `call_RMCObject_Event_RMCObject_Open(…, @twMoonIx)` with one output where the code has two (601-611) | Trailing `OUT bError INT` on each (§3.1, §4.16) | Code. Internal only. |
| 9 | `call_RMCObject_Delete_Descendants` NULL branch uses "`#Roots`" (`Docs/RMCObject-Call.md` 1478, 1488) | MySQL reads `Root` (`call_RMCObject_Delete_Descendants.sql` 43); SQL Server `#Roots` | Dead code either way (`root.md` §9 B5). |
| 10 | "RMCObject can contain … RMTObject - Terrestrial objects, on a surface (type 20) only" and "a surface (type 20) holds RMTObjects instead" (`Docs/RMCObject.md` 71; `Docs/Core-Concepts.md` 73) | Agrees for opening. But `nChildren` and the "not empty" test of a close count both kinds for any type (§2.5, `root.md` §6.5) | No conflict in valid data. |
| 11 | `Type_bType` "Celestial type (0-20)" (`Docs/RMCObject.md` 40; `Docs/RMCObject-Set.md` 548) | No range check (§3.2.2) | Code. |

No disagreement was found on: the parameter names and order of all seventeen `set_RMCObject_*` procedures and both
readers; the readers' error codes and messages (`Docs/RMCObject-Get.md` 49-53); the search result columns and the
error row (`Docs/RMCObject-Search.md` 27-56, 104-106); the type table (`Docs/RMCObject.md` 16-27); every event's
sType, flag and object text keys (`Docs/Event-System.md` 81-93, 115-122); every validation rule listed in
`Docs/RMCObject-Call.md` 841-1327 (name, type and the three parent rules, owner, transform, bound, resource,
properties, orbit_spin, placement, the seven placement and transform validators).

### 9.4 Documented but not implemented; implemented but not documented

Documented, absent from the code:

- Proximity ranking in search (9.3 item 1).
- Attachment points having no children; type ranges (`root.md` §11.3 items 14, 15).
- The physical meaning of the numbers (ticks of 1/64 s, the J2000.0 phase formula, rad/tick, metres, a bound as
  semi-axes): the code stores and prints them and computes nothing from them. Recorded in §1.3.

Implemented, never mentioned:

- The texts of the writers' errors 1-4 (`twRPersonaIx is invalid`, `twRMCObjectIx is invalid`,
  `twRMCObjectIx is unknown`, `Invalid rights`), 5 and 6 of the close actions, 99, -1, -8, -9, and the exact text of
  each code-21 message (the documentation gives rules, and for the type refusal the one message,
  `Docs/RMCObject-Set.md` 44).
- The search's upper type limit of 18 and its `LIKE` wildcards.
- That the orbit axis is stored as singles and printed after widening, and that Z is clamped at 0 (§2.3).
- That a row fitting no form falls to the body or position line (§2.3) — though the documented order "chosen in
  this order" (`Docs/Database-Schema.md` 66) implies it.
- `rgbColor` being exactly six upper-case hex digits of the low 24 bits (the documentation says only `"RRGGBB"`,
  `Docs/Core-Concepts.md` 140) and `fTemperature` being a rounded integer.
- That a close may delete the parent itself (§4.16).
- `RMCObject:info`, `subscribe` / `recover` and everything else in the service.

---------------------------------------------------------------------------------------------------------------

## 10. Coverage checklist

Vendor documentation read for §9: [x] Docs/RMCObject.md  [x] RMCObject-Get.md  [x] RMCObject-Set.md
[x] RMCObject-Call.md  [x] RMCObject-Search.md  [x] Core-Concepts.md  [x] Event-System.md  [x] Database-Schema.md
[x] Glossary.md.

`DB/Procedures/RMCObject/` — 58 files, 58 covered:

- [x] call_RMCObject_Delete_Descendants.sql (`root.md` §5.4, §9 B5)
- [x] call_RMCObject_Event.sql (§3.1)
- [x] call_RMCObject_Event_Bound.sql (§4.7)
- [x] call_RMCObject_Event_Name.sql (§4.4)
- [x] call_RMCObject_Event_Orbit.sql (§4.11)
- [x] call_RMCObject_Event_Owner.sql (§4.5)
- [x] call_RMCObject_Event_Position.sql (§4.9)
- [x] call_RMCObject_Event_Precession.sql (§4.12)
- [x] call_RMCObject_Event_Properties.sql (§4.8)
- [x] call_RMCObject_Event_Resource.sql (§4.6)
- [x] call_RMCObject_Event_Ring.sql (§4.13)
- [x] call_RMCObject_Event_RMCObject_Close.sql (§4.16)
- [x] call_RMCObject_Event_RMCObject_Open.sql (§4.16)
- [x] call_RMCObject_Event_RMTObject_Close.sql (§4.16)
- [x] call_RMCObject_Event_RMTObject_Open.sql (§4.16)
- [x] call_RMCObject_Event_Rotation.sql (§4.14)
- [x] call_RMCObject_Event_Scale.sql (§4.15)
- [x] call_RMCObject_Event_Spin.sql (§4.10)
- [x] call_RMCObject_Event_Type.sql (§4.17; unreachable)
- [x] call_RMCObject_Log.sql (§3.1)
- [x] call_RMCObject_Select.sql (§3.1)
- [x] call_RMCObject_Validate.sql (§3.2.1)
- [x] call_RMCObject_Validate_Bound.sql (§3.2.6)
- [x] call_RMCObject_Validate_Name.sql (§3.2.3)
- [x] call_RMCObject_Validate_Orbit.sql (§3.2.9)
- [x] call_RMCObject_Validate_Orbit_Spin.sql (§3.2.5)
- [x] call_RMCObject_Validate_Owner.sql (§3.2.3)
- [x] call_RMCObject_Validate_Placement.sql (§3.2.8)
- [x] call_RMCObject_Validate_Position.sql (§3.2.9)
- [x] call_RMCObject_Validate_Precession.sql (§3.2.9)
- [x] call_RMCObject_Validate_Properties.sql (§3.2.7)
- [x] call_RMCObject_Validate_Resource.sql (§3.2.3)
- [x] call_RMCObject_Validate_Ring.sql (§3.2.9)
- [x] call_RMCObject_Validate_Rotation.sql (§3.2.9)
- [x] call_RMCObject_Validate_Scale.sql (§3.2.9)
- [x] call_RMCObject_Validate_Spin.sql (§3.2.9)
- [x] call_RMCObject_Validate_Transform.sql (§3.2.4)
- [x] call_RMCObject_Validate_Type.sql (§3.2.2)
- [x] get_RMCObject.sql (§4.1)
- [x] get_RMCObject_Update.sql (§4.2)
- [x] search_RMCObject.sql (§4.3)
- [x] set_RMCObject_Bound.sql (§4.7)
- [x] set_RMCObject_Name.sql (§4.4)
- [x] set_RMCObject_Orbit.sql (§4.11)
- [x] set_RMCObject_Owner.sql (§4.5)
- [x] set_RMCObject_Position.sql (§4.9)
- [x] set_RMCObject_Precession.sql (§4.12)
- [x] set_RMCObject_Properties.sql (§4.8)
- [x] set_RMCObject_Resource.sql (§4.6)
- [x] set_RMCObject_Ring.sql (§4.13)
- [x] set_RMCObject_RMCObject_Close.sql (§4.16)
- [x] set_RMCObject_RMCObject_Open.sql (§4.16)
- [x] set_RMCObject_RMTObject_Close.sql (§4.16)
- [x] set_RMCObject_RMTObject_Open.sql (§4.16)
- [x] set_RMCObject_Rotation.sql (§4.14)
- [x] set_RMCObject_Scale.sql (§4.15)
- [x] set_RMCObject_Spin.sql (§4.10)
- [x] set_RMCObject_Type.sql (§4.17)

`DB/Functions/` touched by celestial actions:

- [x] IsBody_C.sql (§1.3)  - [x] IsRing_C.sql (§1.3)
- [x] Format_Type_C.sql (§2.1)  - [x] Format_Properties_C.sql: Format_Color_C, Format_Properties_C (§2.2)
- [x] Format_Orbit_Spin.sql: Format_Orbit, Format_Spin, Format_Ring (§2.3)
- [x] Format_Transform.sql: Format_Placement_C (§2.3); Format_Precession, Format_Position, Format_Rotation,
      Format_Scale (`root.md` §3.12)
- [x] Json_RMCObject.sql: Format_RMCObject (§2.4), Json_RMCObject (§2.5)
- [x] Json_RMTObject.sql (`root.md` §3.15; children of a Surface, and the open event's child)
- [x] Format_Digits.sql, Format_Double.sql, Format_Float.sql, Format_Double3.sql, Format_Double4.sql,
      Format_Json_String.sql, Format_Name.sql, Format_Bound.sql, Format_Change.sql, Format_Control.sql,
      Format_ObjectHead.sql, Format_Resource.sql, Format_Type_T.sql, Format_Properties_T.sql, IPstob.sql —
      `root.md` §1.4, §3
- [x] Descendant_C.sql — read; called by nothing in MySQL; its meaning is given in §6 C3 because the intended
      search needs it

Shared and other classes' procedures the celestial actions call: [x] call_Error, call_Event_Push, etl_Events
(`root.md` §1); [x] call_RMTObject_Validate_* and call_RMTObject_Select, call_RMTObject_Delete_Descendants,
call_RMPObject_Delete_Descendants, call_RMTMatrix_* (`root.md` §5).

Tables: [x] RMCType  [x] RMCObject  [x] RMCObjectLog  (others: `root.md` §2).
Seeds and migrations: [x] Version/000 (old type rows)  [x] 002, 003 (renames, new type rows, conversion).
Service: [x] Handlers/RMCObject.js  [x] Handlers/RMBase.js (subscribe)  [x] utils.js (GetInfo).
