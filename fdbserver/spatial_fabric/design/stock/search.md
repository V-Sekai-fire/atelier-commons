# search.md — search across all classes in version-003, both dialects

Sources, read as text and never run: `stock003/MSF_Map_Db` at `8fd13614cf66a068da11f2593d7a855050b74df7`.

| | MySQL | SQL Server |
|---|---|---|
| C (celestial, class 71) | `MySQL/Procedures/RMCObject/search_RMCObject.sql` | `SQL_Server/Procedures/RMCObject/search_RMCObject.sql` |
| T (terrestrial, class 72) | `MySQL/Procedures/RMTObject/search_RMTObject.sql` | `SQL_Server/Procedures/RMTObject/search_RMTObject.sql` |
| helpers | `MySQL/Functions/ArcLength.sql`, `Descendant_C.sql`, `Descendant_T.sql` | `SQL_Server/Functions/ArcLength.sql`, `Descendant_C.sql`, `Descendant_T.sql` |

Line numbers are those of the named file. "inferred" marks what rests on MySQL, SQL Server or driver behaviour and not on text in the tree.

Which classes have a search:

| Class | Procedure | Service actions |
|---|---|---|
| RMRoot (70) | none in either dialect | none |
| RMCObject (71) | `search_RMCObject` | Socket.IO `RMCObject:search`, REST `POST /rmcobject/search` (`svc/Handlers/RMCObject.js:41-47`, `58-64`) |
| RMTObject (72) | `search_RMTObject` | Socket.IO `RMTObject:search`, REST `POST /rmtobject/search` (`svc/Handlers/RMTObject.js:41-47`, `58-64`) |
| RMPObject (73) | none in either dialect | none |

These two procedures are the only files in the database tree whose name or text holds "search" (apart from `Docs/RMCObject-Search.md`, `Docs/RMTObject-Search.md`). Physical objects and roots cannot be searched.

The SQL Server texts are complete. The MySQL texts are a port that cannot return a match (section 5). The intended behaviour is the SQL Server one (sections 2 and 3), with the points of section 6 decided on purpose.

Constants: `SBO_CLASS_RMCOBJECT = 71`, `SBO_CLASS_RMTOBJECT = 72`, `MVO_RMCOBJECT_TYPE_SATELLITE = 18`, `MVO_RMTOBJECT_TYPE_COMMUNITY = 9`, `MVO_RMTOBJECT_TYPE_SECTOR = 10`, `MVO_RMTOBJECT_TYPE_PARCEL = 11`, `dRadius = 6371000` (source comment: `-- where do we get this?`).

Type tables in version-003 (`MySQL/Version/000-Initialize_database.sql:61-74`, `Version/003-Convert_to_Z_up.sql:109-137`):

| RMCType | | RMTType | |
|---|---|---|---|
| 0 `` | 11 `Planet System` | 0 `` | 6 `State` |
| 1 `Universe` | 12 `Planet` | 1 `Mantle` | 7 `County` |
| 2 `Supercluster` | 13 `Moon System` | 2 `Water` | 8 `City` |
| 3 `Galaxy Cluster` | 14 `Moon` | 3 `Land` | 9 `Community` |
| 4 `Galaxy` | 15 `Debris System` | 4 `Country` | 10 `Sector` |
| 5 `Galaxy Sector` | 16 `Debris` | 5 `Territory` | 11 `Parcel` |
| 6 `Nebula` | 17 `Satellite System` | | |
| 7 `Star Cluster` | 18 `Satellite` | | |
| 8 `Black Hole` | 19 `Transport` | | |
| 9 `Star System` | 20 `Surface` | | |
| 10 `Star` | | | |

Neither search reads the type tables; only the numbers matter.

---

## 1. Parameters (same names in both dialects and both classes)

| Parameter | MySQL type | SQL Server type | Use |
|---|---|---|---|
| sIPAddress | VARCHAR(16) | NVARCHAR(16) | unused |
| twRPersonaIx | BIGINT | BIGINT | unused: no rights check, no log |
| twRMCObjectIx / twRMTObjectIx | BIGINT | BIGINT | the search root; must exist; its `Type_bType` is the lower type bound; in SQL Server a match must be its descendant |
| dX, dY, dZ | DOUBLE | FLOAT(53) | C: not used at all. T: the search origin, section 3.2 |
| sText | VARCHAR(48) | NVARCHAR(48) | name prefix; NULL becomes ''; trimmed; empty gives two empty result sets |

MySQL has no `OUT nResult` parameter on either procedure (C `:25-34`, T `:25-34`). SQL Server returns the code with `RETURN`.

The service passes (handler `aData`): `[ 'twRMCObjectIx', 'dX', 'dY', 'dZ', 'sText' ]` and `[ 'twRMTObjectIx', 'dX', 'dY', 'dZ', 'sText' ]`. Each must be a finite number, a string or null (`service.md` section 4); `sText` passes the string changes described there (control characters removed, `'` doubled, `\` and `"` given a backslash) before it is matched.

Neither procedure writes anything: no counter, no log, no event, no transaction.

---

## 2. `search_RMCObject` — SQL Server (the reference)

```
PROCEDURE dbo.search_RMCObject (@sIPAddress, @twRPersonaIx, @twRMCObjectIx, @dX, @dY, @dZ, @sText)          -- 24-33
  SELECT * INTO #Error FROM dbo.Table_Error ()                                                               -- 42
  @bError = 0, @bCommit = 0, @nError (unset); @bType, @dRange (unused), @nCount = 0 (unused)                 -- 44-50
  SELECT @bType = Type_bType FROM dbo.RMCObject WHERE ObjectHead_Self_twObjectIx = @twRMCObjectIx            -- 52-54
  IF @bType IS NULL SET @bError = 1                                                                          -- 56-57
  IF @bError = 0
      SET @sText = RTRIM (LTRIM (ISNULL (@sText, '')))                                                       -- 61
      IF @sText <> ''
          DECLARE @Result TABLE ( nOrder INT IDENTITY (0, 1), ObjectHead_Self_twObjectIx BIGINT, dFactor FLOAT(53), dDistance FLOAT(53) )   -- 65-71
          INSERT @Result ( ObjectHead_Self_twObjectIx, dFactor, dDistance )                                  -- 73-92
          SELECT TOP 10 o.ObjectHead_Self_twObjectIx, f.dFactor, d.dDistance
            FROM dbo.RMCObject AS o
            CROSS APPLY (SELECT POWER (CAST (4.0 AS FLOAT (53)), o.Type_bType - 7) AS dFactor) AS f
            CROSS APPLY (SELECT -1 AS dDistance) AS d      -- comment: "remove DESC from sort when distance can be properly calculated"
            CROSS APPLY (SELECT dbo.Descendant_C (@SBO_CLASS_RMCOBJECT, @twRMCObjectIx, o.ObjectHead_Self_wClass, o.ObjectHead_Self_twObjectIx) AS bDescendant) AS i
           WHERE o.Name_wsRMCObjectId LIKE @sText + '%'
             AND o.Type_bType BETWEEN @bType + 1 AND @MVO_RMCOBJECT_TYPE_SATELLITE
             AND i.bDescendant = 1
           ORDER BY f.dFactor * d.dDistance DESC, o.Name_wsRMCObjectId
          <RESULT SET 1>                                                                                     -- 94-108
          <RESULT SET 2>                                                                                     -- 112-150
      ELSE
          SELECT TOP 0 NULL AS Unused                                                                        -- 155
          SELECT TOP 0 NULL AS Unused                                                                        -- 156
      SET @bCommit = 1                                                                                       -- 159
  ELSE EXEC dbo.call_Error 1, 'twRMCObjectIx is invalid'                                                     -- 161
  IF @bCommit = 0 SELECT dwError, sError FROM #Error                                                         -- 163-164
  RETURN @bCommit - @bError - 1                                                                              -- 166
```

Return code: `0` on success (empty text and no matches included); `-2` when the root does not exist (0 - 1 - 1).
Error result set: one row `dwError = 1`, `sError = 'twRMCObjectIx is invalid'`.

What is matched:

* Name: `Name_wsRMCObjectId LIKE sText + '%'`, a prefix match. `%` and `_` in the text act as wildcards (they are not escaped). Case and accent rules are those of the column's collation.
* Type: `Type_bType` strictly greater than the root's type and at most 18 (Satellite). Types 19 (Transport) and 20 (Surface) are never returned. A root of type 18 or above matches nothing.
* Subtree: `Descendant_C (71, root, o.class, o.ix) = 1`. `Descendant_C` (`Functions/Descendant_C.sql`, both dialects) starts at the candidate row and walks up: the next row is the RMCObject whose class and index equal the current row's parent class and parent index. It returns the count of rows in that chain equal to (ancestor class, ancestor index). The chain holds the candidate itself, so the root counts as its own descendant (the type rule excludes it anyway). The walk ends at the top celestial object, whose parent is the RMRoot.

Order and limit:

* `dFactor = 4.0 ^ (Type_bType - 7)`; `dDistance = -1` for every row.
* `ORDER BY dFactor * -1 DESC, Name` is rising `Type_bType` (larger kinds of thing first), then rising name by the collation.
* The first 10 rows; `nOrder` is 0 to 9 in that order.
* `dX`, `dY`, `dZ` are not read.

RESULT SET 1 (94-108), the matches, `ORDER BY r.nOrder`. Plain columns, not an `Object` text, in this order:

```
ObjectHead_wClass_Parent   (= o.ObjectHead_Parent_wClass)
ObjectHead_twParentIx      (= o.ObjectHead_Parent_twObjectIx)
ObjectHead_wClass_Object   (= o.ObjectHead_Self_wClass)
ObjectHead_twObjectIx      (= o.ObjectHead_Self_twObjectIx)
ObjectHead_wFlags
ObjectHead_twEventIz
Name_wsRMCObjectId
Type_bType
Type_bSubtype
Type_bFiction
dFactor
dDistance
```

There is no `nOrder` column in the C variant. `dFactor` examples: type 9 -> 16, type 10 -> 64, type 12 -> 1024, type 7 -> 1, type 5 -> 0.0625.

RESULT SET 2 (112-150), the ancestors of every match:

```
WITH Tree AS (
   SELECT oa.ObjectHead_Parent_wClass, oa.ObjectHead_Parent_twObjectIx, oa.ObjectHead_Self_wClass, oa.ObjectHead_Self_twObjectIx, r.nOrder, 0 AS nAncestor
     FROM dbo.RMCObject AS oa JOIN @Result AS r ON r.ObjectHead_Self_twObjectIx = oa.ObjectHead_Self_twObjectIx
   UNION ALL
   SELECT ob.ObjectHead_Parent_wClass, ob.ObjectHead_Parent_twObjectIx, ob.ObjectHead_Self_wClass, ob.ObjectHead_Self_twObjectIx, x.nOrder, x.nAncestor + 1
     FROM dbo.RMCObject AS ob
     JOIN Tree AS x ON x.ObjectHead_Parent_twObjectIx = ob.ObjectHead_Self_twObjectIx AND x.ObjectHead_Parent_wClass = ob.ObjectHead_Self_wClass )
SELECT o.ObjectHead_Parent_wClass AS ObjectHead_wClass_Parent, o.ObjectHead_Parent_twObjectIx AS ObjectHead_twParentIx,
       o.ObjectHead_Self_wClass AS ObjectHead_wClass_Object, o.ObjectHead_Self_twObjectIx AS ObjectHead_twObjectIx,
       o.ObjectHead_wFlags, o.ObjectHead_twEventIz, o.Name_wsRMCObjectId, o.Type_bType, o.Type_bSubtype, o.Type_bFiction,
       x.nAncestor
  FROM dbo.RMCObject AS o JOIN Tree AS x ON x.ObjectHead_Self_twObjectIx = o.ObjectHead_Self_twObjectIx
 WHERE x.nAncestor > 0
 ORDER BY x.nOrder, x.nAncestor
```

For each match (nAncestor 0) follow parent links for as long as the parent is a row of the same table. nAncestor 1 is the parent, 2 the grandparent, and so on. The walk does not stop at the search root: it goes on to the top celestial object. Matches themselves are left out. An ancestor shared by several matches appears once for each. Columns: the same ten head, name and type columns, then `nAncestor`. The C variant has no `nOrder` column here, so the rows of different matches can be told apart only by their order (grouped by match, nearest ancestor first).

---

## 3. `search_RMTObject` — SQL Server (the reference)

```
PROCEDURE dbo.search_RMTObject (@sIPAddress, @twRPersonaIx, @twRMTObjectIx, @dX, @dY, @dZ, @sText)          -- 24-33
  SELECT * INTO #Error FROM dbo.Table_Error ()                                                               -- 44
  @bError = 0, @bCommit = 0                                                                                  -- 46-48
  SELECT @bType = Type_bType FROM dbo.RMTObject WHERE ObjectHead_Self_twObjectIx = @twRMTObjectIx            -- 54-56
  IF @bType IS NULL SET @bError = 1                                                                          -- 58-59
  IF @bError = 0
      SET @sText = RTRIM (LTRIM (ISNULL (@sText, '')))                                                       -- 63
      IF @sText <> ''
          -- positions must be normalized to the surface
          @dRadius = 6371000                                                                                 -- 69
          @dHeight = SQRT ((@dX * @dX) + (@dY * @dY) + (@dZ * @dZ))                                          -- 70
          @dNormal = IIF (@dHeight > 0, @dRadius / @dHeight, 1.0)                                            -- 71
          @dX *= @dNormal; @dY *= @dNormal; @dZ *= @dNormal                                                  -- 73-75
          DECLARE @Result TABLE ( nOrder INT IDENTITY (0, 1), ObjectHead_Self_twObjectIx BIGINT, dFactor FLOAT(53), dDistance FLOAT(53) )   -- 77-83
          INSERT @Result ( ObjectHead_Self_twObjectIx, dFactor, dDistance )                                  -- 85-105
          SELECT TOP 10 o.ObjectHead_Self_twObjectIx, f.dFactor, d.dDistance
            FROM dbo.RMTObject AS o
            JOIN dbo.RMTMatrix AS m ON m.bnMatrix = o.ObjectHead_Self_twObjectIx
            CROSS APPLY (SELECT POWER (CAST (4.0 AS FLOAT (53)), o.Type_bType - 7) AS dFactor) AS f
            CROSS APPLY (SELECT IIF (@dHeight > 0, @dRadius, dbo.ArcLength (@dRadius, @dX, @dY, @dZ, m.d03, m.d13, m.d23)) AS dDistance) AS d
            CROSS APPLY (SELECT dbo.Descendant_T (@SBO_CLASS_RMTOBJECT, @twRMTObjectIx, o.ObjectHead_Self_wClass, o.ObjectHead_Self_twObjectIx) AS bDescendant) AS i
           WHERE o.Name_wsRMTObjectId LIKE @sText + '%'
             AND    (o.Type_bType  BETWEEN @bType + 1 AND @MVO_RMTOBJECT_TYPE_COMMUNITY
                 OR (o.Type_bType        =                @MVO_RMTOBJECT_TYPE_SECTOR  AND  o.Name_wsRMTObjectId NOT LIKE 'Sector (%')
                 OR  o.Type_bType        =                @MVO_RMTOBJECT_TYPE_PARCEL)
             AND i.bDescendant = 1
           ORDER BY f.dFactor * d.dDistance, o.Name_wsRMTObjectId
          <RESULT SET 1>                                                                                     -- 107-122
          <RESULT SET 2>                                                                                     -- 126-165
      ELSE
          SELECT TOP 0 NULL AS Unused ; SELECT TOP 0 NULL AS Unused                                          -- 170-171
      SET @bCommit = 1                                                                                       -- 174
  ELSE EXEC dbo.call_Error 1, 'twRMTObjectIx is invalid'                                                     -- 176
  IF @bCommit = 0 SELECT dwError, sError FROM #Error                                                         -- 178-179
  RETURN @bCommit - @bError - 1                                                                              -- 181
```

Return code `0` or `-2`; error row `dwError = 1`, `sError = 'twRMTObjectIx is invalid'`.

### 3.1 What is matched

* Name prefix as for C, on `Name_wsRMTObjectId`.
* Type: (`Type_bType` from root type + 1 to 9) or (`Type_bType = 10` and the name does not start with `Sector (`) or (`Type_bType = 11`). So parcels always qualify, sectors only when not auto-named, and the coarse kinds only when finer than the root.
* The object must have a row in `RMTMatrix` with `bnMatrix` = its index (inner join; `+index` is the forward transform, `-index` the inverse, `Tables/RMTMatrix.sql:30-31`). `d03`, `d13`, `d23` are the translation column.
* Subtree: `Descendant_T (72, root, o.class, o.ix) = 1`, the same walk as `Descendant_C` over `RMTObject`.
* The first 10 rows.

### 3.2 How dX, dY, dZ are used, and the distance

```
dHeight = |(dX, dY, dZ)|                                                  (before scaling)
(dX, dY, dZ) := (dX, dY, dZ) * (dHeight > 0 ? 6371000 / dHeight : 1.0)    -- put on the sphere of radius 6371000
dDistance = dHeight > 0 ? 6371000 : ArcLength (6371000, dX, dY, dZ, m.d03, m.d13, m.d23)
sort key  = dFactor * dDistance  (rising), then name
```

`ArcLength (dRadius, dX0, dY0, dZ0, dX, dY, dZ)` (`Functions/ArcLength.sql`, the same in both dialects):

```
dNormal = dRadius / SQRT (dX*dX + dY*dY + dZ*dZ)        -- put the candidate's origin on the sphere
(dX, dY, dZ) = (dX, dY, dZ) * dNormal - (dX0, dY0, dZ0)  -- chord
RETURN (2.0 * dRadius) * ASIN (SQRT (dX*dX + dY*dY + dZ*dZ) / (2.0 * dRadius))
```

"arc length = 2 * radius * arcsin (chord / (2 * radius))". The function assumes the first point is already on the sphere. A candidate whose matrix translation is the zero vector divides by zero.

As written the test is the wrong way round for a search by nearness. When the caller gives a real position (`dHeight > 0`) every candidate gets the constant `dDistance = 6371000`, so the SQL Server order is `dFactor` (rising `Type_bType`) and then name; the position changes nothing. Only when the caller sends (0, 0, 0) is `ArcLength` used, against the origin, and that gives the same value `R * pi / 3` (about 6671695.6) for every candidate. So in SQL Server the coordinates never change the result, and `dDistance` in result set 1 is `6371000` or about `6671695.6`.

The matrix translation is in the frame version-003 stores (Z-up after `Version/003-Convert_to_Z_up.sql`); `ArcLength` uses only lengths and differences, so the frame matters only in that the caller's `dX, dY, dZ` must be in the same frame as the stored matrices.

### 3.3 Result sets

RESULT SET 1 (107-122), `ORDER BY r.nOrder`; columns in order:

```
ObjectHead_wClass_Parent, ObjectHead_twParentIx, ObjectHead_wClass_Object, ObjectHead_twObjectIx,
ObjectHead_wFlags, ObjectHead_twEventIz, Name_wsRMTObjectId, Type_bType, Type_bSubtype, Type_bFiction,
nOrder, dFactor, dDistance
```

RESULT SET 2 (126-165), the same recursive `Tree` as in section 2 over `RMTObject`, `WHERE x.nAncestor > 0 ORDER BY x.nOrder, x.nAncestor`; columns:

```
ObjectHead_wClass_Parent, ObjectHead_twParentIx, ObjectHead_wClass_Object, ObjectHead_twObjectIx,
ObjectHead_wFlags, ObjectHead_twEventIz, Name_wsRMTObjectId, Type_bType, Type_bSubtype, Type_bFiction,
nOrder, nAncestor
```

`nOrder` (0-based in SQL Server) ties each ancestor row to its match. The walk stops at the top terrestrial object (its parent is a celestial object or the root).

`ObjectHead_wFlags` in both searches is the stored column (32 for rows made by the open procedures), not the 32 / 16 that the `get_*` procedures substitute.

The column names are the old ones (`ObjectHead_wClass_Parent`, `ObjectHead_twParentIx`, `ObjectHead_wClass_Object`, `ObjectHead_twObjectIx`), kept on purpose: the T source carries `-- change client to new names` on each (MySQL T `:106-109`, `:148-151`; SQL Server T `:107-110`). Search rows did not take the version-003 `ObjectHead.Parent` / `Self` shape.

### 3.4 Shape in an acknowledgement

`{ nResult: 0, aResultSet: [ [ { ObjectHead_wClass_Parent: 71, ObjectHead_twParentIx: 3, ObjectHead_wClass_Object: 72, ObjectHead_twObjectIx: 9, ObjectHead_wFlags: 32, ObjectHead_twEventIz: 4, Name_wsRMTObjectId: "Paris", Type_bType: 8, Type_bSubtype: 0, Type_bFiction: 0, nOrder: 0, dFactor: 4, dDistance: 6371000 }, ... ], [ { ..., nOrder: 0, nAncestor: 1 }, ... ] ] }` (values are numbers and strings; inferred: driver conversion). Empty text: `{ nResult: 0, aResultSet: [ [], [] ] }`. Unknown root: `{ nResult: -2, aResultSet: [ [ { dwError: 1, sError: 'twRMTObjectIx is invalid' } ] ] }`.

---

## 4. MySQL versions, as written

### 4.1 `search_RMCObject` (MySQL)

```
PROCEDURE search_RMCObject (IN sIPAddress VARCHAR(16), IN twRPersonaIx BIGINT, IN twRMCObjectIx BIGINT, IN dX DOUBLE, IN dY DOUBLE, IN dZ DOUBLE, IN sText VARCHAR(48))   -- 25-34, no OUT
  DECLARE MVO_RMCOBJECT_TYPE_SATELLITE INT DEFAULT 18;                                     -- 36
  DECLARE bError INT;                 -- no default: NULL                                  -- 38
  DECLARE bCommit INT DEFAULT 0; DECLARE nError INT DEFAULT 0;                             -- 39-40
  DECLARE bType TINYINT UNSIGNED; DECLARE dRange DOUBLE; DECLARE nCount INT DEFAULT 0;     -- 42-44
  CREATE TEMPORARY TABLE Error (...);                                                      -- 47-52
  SELECT Type_bType INTO bType FROM RMCObject WHERE ObjectHead_Self_twObjectIx = twRMCObjectIx;   -- 54-56
  IF bType IS NULL THEN SET bError = 1;                                                    -- 58-61
  IF bError = 0 THEN                                                                       -- 63   (NULL = 0 is never true)
      SET sText = TRIM (IFNULL (sText, ''));                                               -- 65
      IF sText <> '' THEN
          CREATE TEMPORARY TABLE Result ( nOrder INT AUTO_INCREMENT PRIMARY KEY, ObjectHead_Self_twObjectIx BIGINT, dFactor DOUBLE, dDistance DOUBLE );   -- 69-75
          INSERT INTO Result ( ObjectHead_Self_twObjectIx, dFactor, dDistance )            -- 77-91
          SELECT o.ObjectHead_Self_twObjectIx, POW(4.0, o.Type_bType - 7) AS dFactor, -1 AS dDistance
            FROM RMCObject AS o
           WHERE o.Name_wsRMCObjectId LIKE CONCAT(sText, '%')
             AND o.Type_bType BETWEEN bType + 1 AND MVO_RMCOBJECT_TYPE_SATELLITE
           ORDER BY POW(4.0, o.Type_bType - 7) * (-1) DESC, o.Name_wsRMCObjectId
           LIMIT 10;
          <RESULT SET 1: the same 12 columns as SQL Server C, ORDER BY r.nOrder>           -- 93-107
          <RESULT SET 2: WITH RECURSIVE Tree ..., the same 11 columns, WHERE x.nAncestor > 0 ORDER BY x.nOrder, x.nAncestor>   -- 109-147
          DROP TEMPORARY TABLE Result;                                                     -- 149
      ELSE
          SELECT NULL AS Unused LIMIT 0;  SELECT NULL AS Unused LIMIT 0;                   -- 151-152
      SET bCommit = 1;                                                                     -- 155
  ELSE
      CALL call_Error (1, 'twRMCObjectIx is invalid', nError);                             -- 157
  IF bCommit = 0 THEN SELECT dwError, sError FROM Error;                                   -- 160-163
  DROP TEMPORARY TABLE Error;                                                              -- 165
  SET nError = bCommit - bError - 1;        -- assigns a local; nothing is returned        -- 167
```

### 4.2 `search_RMTObject` (MySQL)

```
PROCEDURE search_RMTObject (IN sIPAddress VARCHAR(16), IN twRPersonaIx BIGINT, IN twRMTObjectIx BIGINT, IN dX DOUBLE, IN dY DOUBLE, IN dZ DOUBLE, IN sText VARCHAR(48))   -- 25-34, no OUT
  DECLARE MVO_RMTOBJECT_TYPE_COMMUNITY INT DEFAULT 9;                                      -- 36
  DECLARE bError INT;  DECLARE bCommit INT DEFAULT 0;  DECLARE nError INT;                 -- 38-40  (bError, nError NULL)
  DECLARE bType TINYINT UNSIGNED; DECLARE dRange DOUBLE; DECLARE nCount INT DEFAULT 0;     -- 42-44
  DECLARE dRadius DOUBLE DEFAULT 6371000;                                                  -- 46
  DECLARE dHeight DOUBLE DEFAULT SQRT ((dX * dX) + (dY * dY) + (dZ * dZ));                 -- 47
  DECLARE dNormal DOUBLE DEFAULT IF (dHeight > 0, dRadius / dHeight, 1.0);                 -- 48
  CREATE TEMPORARY TABLE Error (...);                                                      -- 51-56
  CREATE TEMPORARY TABLE Result ( nOrder INT AUTO_INCREMENT PRIMARY KEY, ObjectHead_Self_twObjectIx BIGINT, dFactor DOUBLE, dDistance DOUBLE );   -- 59-65 (always)
  SELECT Type_bType INTO bType FROM RMTObject WHERE ObjectHead_Self_twObjectIx = twRMTObjectIx;   -- 67-69
  IF bType IS NULL THEN SET bError = 1;                                                    -- 71-74
  IF bError = 0 THEN                                                                       -- 76   (never true)
      SET sText = TRIM (IFNULL (sText, ''));                                               -- 78
      IF sText <> '' THEN
          SET dX = dX * dNormal; SET dY = dY * dNormal; SET dZ = dZ * dNormal;             -- 84-86
          INSERT INTO Result ( ObjectHead_Self_twObjectIx, dFactor, dDistance )            -- 88-104
          SELECT o.ObjectHead_Self_twObjectIx,
                 POW (4.0, o.Type_bType - 7) AS dFactor,
                 IF (dHeight > 0, dRadius, ArcLength (dRadius, dX, dY, dZ, m.d03, m.d13, m.d23)) AS dDistance
            FROM RMTObject AS o
            JOIN RMTMatrix AS m ON m.bnMatrix = o.ObjectHead_Self_twObjectIx
           WHERE o.Name_wsRMTObjectId LIKE CONCAT(sText, '%')
             AND o.Type_bType BETWEEN bType + 1 AND MVO_RMTOBJECT_TYPE_COMMUNITY
           ORDER BY POW (4.0, o.Type_bType - 7) * ArcLength (dRadius, dX, dY, dZ, m.d03, m.d13, m.d23), o.Name_wsRMTObjectId
           LIMIT 10;
          <RESULT SET 1: the same 13 columns as SQL Server T (with r.nOrder), ORDER BY r.nOrder>      -- 106-121
          <RESULT SET 2: WITH RECURSIVE Tree ..., the same 12 columns (with x.nOrder), ORDER BY x.nOrder, x.nAncestor>   -- 125-164
      ELSE
          SELECT NULL AS Unused LIMIT 0;  SELECT NULL AS Unused LIMIT 0;                   -- 166-167
      SET bCommit = 1;                                                                     -- 170
  ELSE
      CALL call_Error (1, 'twRMTObjectIx is invalid', nError);                             -- 172
  IF bCommit = 0 THEN SELECT dwError, sError FROM Error;                                   -- 175-178
  DROP TEMPORARY TABLE Error;  DROP TEMPORARY TABLE Result;                                -- 180-181
```

Both MySQL tables use collation `utf8mb4_unicode_ci` (`Tables/RMCObject.sql:90`, `Tables/RMTObject.sql:85`), so `LIKE` there ignores case and accents, and `\` in the pattern is an escape character (inferred: MySQL).

---

## 5. Plainly broken

Each item: what happens as written, what was evidently intended, the evidence. The intended behaviour is that of sections 2 and 3.

**S1. MySQL: `bError` has no initial value, so the search body never runs.**
Literal: `DECLARE bError INT;` (C 38, T 38) leaves it NULL; it is set, to 1, only when the root is missing. `IF bError = 0` (C 63, T 76) is never true. For a root that exists the code still takes the ELSE branch, records `1, 'twRM?ObjectIx is invalid'` and selects that as the only result set. The match query, both result sets and the empty-text branch cannot be reached.
Intended: `bError` starts at 0. Evidence: SQL Server `@bError INT = 0` (C 44, T 46).

**S2. MySQL: no `OUT nResult` parameter; the service's call cannot match.**
Literal: the service ends every call with `@result` (`CALL proc (..., @result); SELECT @result AS result;`).
* Socket.IO (`RMCObject:search`, `RMTObject:search`): the arguments are IP, persona, index, dX, dY, dZ, sText, `@result` = 8 against 7 parameters. SQL error (inferred: wrong number of arguments), the adapter returns null, the client gets `{ nResult: -1, aResultSet: [] }`. Always.
* REST (`/rmcobject/search`, `/rmtobject/search`): no persona, so IP, index, dX, dY, dZ, sText, `@result` = 7. The count fits but every value is one place off: `twRPersonaIx := index`, `twRM?ObjectIx := dX`, `dX := dY`, `dY := dZ`, `dZ := sText` (a string into a DOUBLE: an SQL error unless it is numeric, inferred), `sText := @result`. If it runs it falls into S1. The procedure never assigns `@result`, so `nResult` is NULL on a fresh pooled connection or whatever an earlier call left on that connection.
Intended: `(sIPAddress, twRPersonaIx, index, dX, dY, dZ, sText, OUT nResult)` with `nResult = bCommit - bError - 1`. Evidence: every other MySQL procedure the service calls ends with `OUT nResult`; the SQL Server `RETURN @bCommit - @bError - 1` (C 166, T 181); MySQL C line 167 computes exactly that expression into the wrong variable.

**S3. MySQL: no result code is produced.**
Literal: C ends `SET nError = bCommit - bError - 1;` (167), a local, and NULL because `bError` is NULL. T has no such statement.
Intended: as S2.

**S4. MySQL: no subtree restriction.**
Literal: the `Descendant_C` / `Descendant_T` test is absent; the functions exist in `MySQL/Functions/` and nothing calls them. If the MySQL search ran it would match across all roots.
Intended: only descendants of the search root. Evidence: SQL Server C 88-91, T 99-104; `Docs/RMCObject-Search.md:7` "within a subtree".

**S5. MySQL T: the SECTOR and PARCEL clauses are missing.**
Literal: only `Type_bType BETWEEN bType + 1 AND 9` (102).
Intended: the three-part test of section 3.1. Evidence: SQL Server T 101-103.

**S6. T: the distance test is the wrong way round (both dialects), and MySQL sorts by another value than it stores.**
Literal, SQL Server: section 3.2 — the stored and sorted distance is a constant whenever a position is given.
Literal, MySQL: the stored `dDistance` is `IF (dHeight > 0, dRadius, ArcLength (...))` (97), the constant; but the `ORDER BY` uses `dFactor * ArcLength (...)` directly (103). So in MySQL, were it reachable, a position would order the matches by real arc distance while the reported `dDistance` stays 6371000.
Intended: order by `dFactor *` arc distance from the caller's position put on the sphere to the candidate's origin put on the sphere, and report that distance. Evidence: the vendor's documentation says so: `dDistance` is the "Arc distance from search origin" (`Docs/RMTObject-Search.md:41`), the procedure "Normalizes search position to surface radius for distance calculations" (`:91`) and ranks by "Type factor", then "Arc distance from search origin", then "Alphabetical name" (`:93-95`); also the comment `-- positions must be normalized to the surface`, the comments in `ArcLength`, and the MySQL `ORDER BY`. What to do when the caller sends (0, 0, 0) cannot be determined (the code then measures from the centre and every candidate ties; the order is then type and name).

**S7. C: distance is not computed at all (both dialects).**
Literal: `dDistance = -1`; `dX`, `dY`, `dZ` unused; order is type then name.
Intended: cannot be determined beyond the source note that a distance is to come. Implement the literal order.

**S8. MySQL: unsigned subtraction.**
Literal: `o.Type_bType` is `TINYINT UNSIGNED`; `o.Type_bType - 7` for types 0 to 6 is an SQL error unless the SQL mode allows unsigned subtraction (inferred). Hidden by S1.
Intended: `4.0 ^ (type - 7)` with a signed exponent, as SQL Server computes it.

**S9. MySQL: `nOrder` starts at 1.**
Literal: `AUTO_INCREMENT` starts at 1; SQL Server `IDENTITY (0, 1)` starts at 0. Visible in the T result sets.
Intended: cannot be determined from the sources which base a client expects; the SQL Server text is the only one that can run, so 0.
Measured (`measured.md`): the MySQL text does number from 1, and the stock service passes the rows on unread. The SQL Server text writes `IDENTITY (0, 1)` where the default would have been 1, so 0 was chosen there on purpose and the port lost it; the model keeps 0.

**S10. SQL Server REST path.**
Literal: the REST form does not send `@twRPersonaIx`, which has no default, so `POST /rmcobject/search` and `/rmtobject/search` fail on SQL Server too (inferred: parameter not supplied) with `{"nResult":-1,"aResultSet":[]}`. Only the Socket.IO actions work, and only on SQL Server.
Intended: REST search works without a login; the persona is unused by the procedure.

**S11. Smaller faults in the MySQL text.** T: NULL coordinates give `dHeight` NULL, `dNormal` 1.0 and NULL positions (computed in the DECLARE from the raw parameters, 47-48). T creates `Result` always and drops it at the end; C creates it only in the text branch. Any SQL error leaves `Error` (and `Result`) on the pooled connection and breaks the next procedure that creates `Error`. `dRange` and `nCount` are unused in both dialects.

Net effect on a stock MySQL deployment of version-003: search never returns a match. Socket.IO search always answers `{ nResult: -1, aResultSet: [] }`. REST search answers that, or `{ nResult: null or a stale number, aResultSet: [[{ dwError: 1, sError: 'twRM?ObjectIx is invalid' }]] }`.

---

## 6. Dialect differences, all of them

| # | Aspect | SQL Server | MySQL |
|---|---|---|---|
| 1 | Result code | `RETURN @bCommit - @bError - 1` (0 or -2) | none (no OUT parameter; a local `nError` in C only) |
| 2 | `bError` initial value | 0 | NULL, so always the error branch |
| 3 | Subtree filter | `Descendant_C/T (...) = 1` | absent |
| 4 | T type filter | `BETWEEN bType+1 AND 9` OR (`= 10` AND name NOT LIKE `'Sector (%'`) OR `= 11` | `BETWEEN bType+1 AND 9` only |
| 5 | C type filter | `BETWEEN bType+1 AND 18` | the same |
| 6 | T ORDER BY | `dFactor * IIF (dHeight > 0, dRadius, ArcLength)`, name | `dFactor * ArcLength`, name |
| 7 | C ORDER BY | `dFactor * dDistance DESC, name` with dDistance = -1 | `POW (4.0, bType-7) * (-1) DESC, name` (the same order) |
| 8 | Row limit | `TOP 10` | `LIMIT 10` |
| 9 | `nOrder` | IDENTITY (0, 1): from 0 | AUTO_INCREMENT: from 1 |
| 10 | Result holder | table variable `@Result` | TEMPORARY TABLE `Result` (C: in the text branch; T: always) |
| 11 | Trim | `RTRIM (LTRIM (ISNULL (@sText, '')))` | `TRIM (IFNULL (sText, ''))` |
| 12 | LIKE operand | `@sText + '%'` | `CONCAT (sText, '%')` |
| 13 | Empty-text sets | `SELECT TOP 0 NULL AS Unused` twice | `SELECT NULL AS Unused LIMIT 0` twice |
| 14 | Error call | `EXEC dbo.call_Error 1, '...'` (2 arguments; `@nError` has a default) | `CALL call_Error (1, '...', nError)` |
| 15 | T radius, height, normal declared | inside the text branch (69-71) | at procedure entry (46-48) |
| 16 | `dFactor` expression | `POWER (CAST (4.0 AS FLOAT (53)), o.Type_bType - 7)` | `POW (4.0, o.Type_bType - 7)` (unsigned subtraction) |
| 17 | Error table | `#Error` from `Table_Error ()` | TEMPORARY `Error` |
| 18 | Permissions | `GRANT EXECUTE ... TO WebService` | none |
| 19 | Columns, names and order of both result sets | the same in both dialects | the same |
| 20 | Service call form | `exec @nResult = search_... @sIPAddress='...', @twRM?ObjectIx='...', @dX='...', @dY='...', @dZ='...', @sText=N'...', @twRPersonaIx='...';` (named; the REST form leaves out `@twRPersonaIx` and fails) | `CALL search_...(?, ?, ?, ?, ?, ?, ?, @result); SELECT @result AS result;` (by position; fails as in S2) |

---

## 7. The intended behaviour, stated once

Inputs `(index, dX, dY, dZ, sText)`; the same for Socket.IO and REST; no login needed.

1. Root row missing: `nResult = -2`, one result set with one row `{ dwError: 1, sError: 'twRMCObjectIx is invalid' }` (or `'twRMTObjectIx is invalid'`).
2. `sText` NULL becomes empty; trim spaces at both ends. Empty: `nResult = 0`, two empty result sets (`aResultSet: [ [], [] ]`).
3. Candidates:
   * C: celestial objects with name starting with `sText` (prefix match with `%` and `_` as wildcards, case and accents ignored as the MySQL collation does), `rootType < Type_bType <= 18`, descendant of the root.
   * T: terrestrial objects that have a matrix row, name starting with `sText`, and (`rootType < Type_bType <= 9`, or type 10 with a name not starting `Sector (`, or type 11), descendant of the root.
4. `dFactor = 4 ^ (Type_bType - 7)`.
5. Order: C by `Type_bType` rising, then name. T by `dFactor *` arc distance rising, then name, and `dDistance` reports that arc distance: this is what the documentation states (`Docs/RMTObject-Search.md:41`, `:91-95`; S6). The SQL Server text as written instead uses the constant of section 3.2 (type rising, then name); the two differ whenever a position is given.
6. Keep the first 10; number them `nOrder` 0 to 9.
7. Result set 1: the matches in `nOrder` order with the columns of section 2 (C: 12 columns, no `nOrder`) or 3.3 (T: 13 columns).
8. Result set 2: for each match in `nOrder` order, its ancestors in the same class from parent upward to the top object of that class, with `nAncestor` 1, 2, ...; C: 11 columns; T: 12 columns with `nOrder`.
9. `nResult = 0`.

---

## 8. Changed since main

* `MVO_RMCOBJECT_TYPE_SATELLITE` is 18, was 15, in both dialects (MySQL C `:36`, SQL Server C `:39`). The celestial types were renumbered (`Version/003-Convert_to_Z_up.sql:92-133`): 5 Black Hole became 8, 13 Moon became 14, 14 Debris became 16, 15 Satellite became 18, 16 Transport became 19, 17 Surface became 20; new 5 Galaxy Sector, 13 Moon System, 15 Debris System, 17 Satellite System. The upper bound still means "up to Satellite"; types 19 and 20 are still excluded.
* Terrestrial type 1 is named `Mantle`, was `Root`. No number changed, so the T filter is the same.
* Stored matrices and transforms are Z-up (`Version/003`); the T distance code is unchanged and frame-neutral.
* Nothing else changed: the four search files differ from main only in that one constant; `ArcLength`, `Descendant_C`, `Descendant_T` are identical in both dialects; the handler entries are identical. Every fault of section 5 was already on main.
* Result rows keep the old column names, while every `Object` text elsewhere in version-003 moved to `ObjectHead.Parent` / `Self`.

---

## 9. Checklist

| File | Covered |
|---|---|
| `MySQL/Procedures/RMCObject/search_RMCObject.sql` | covered (4.1, 5) |
| `MySQL/Procedures/RMTObject/search_RMTObject.sql` | covered (4.2, 5) |
| `SQL_Server/Procedures/RMCObject/search_RMCObject.sql` | covered (2) |
| `SQL_Server/Procedures/RMTObject/search_RMTObject.sql` | covered (3) |
| `MySQL/Functions/ArcLength.sql`, `SQL_Server/Functions/ArcLength.sql` | covered (3.2) |
| `MySQL/Functions/Descendant_C.sql`, `Descendant_T.sql` | covered (2; unused in MySQL, S4) |
| `SQL_Server/Functions/Descendant_C.sql`, `Descendant_T.sql` | covered (2, 3.1) |
| `MySQL/Procedures/call_Error.sql`, `SQL_Server/Procedures/call_Error.sql` | covered (6, row 14) |
| `MySQL/Tables/RMTMatrix.sql` | covered for `bnMatrix`, `d03`, `d13`, `d23` (3.1) |
| `MySQL/Tables/RMCObject.sql`, `MySQL/Tables/RMTObject.sql` | covered for name, type and collation (4) |
| `MySQL/Version/000-Initialize_database.sql`, `Version/003-Convert_to_Z_up.sql` | covered for the type tables (top, 8) |
| `svc/Handlers/RMCObject.js`, `svc/Handlers/RMTObject.js` (search entries) | covered (top, 1) |
| RMRoot, RMPObject procedures in both dialects | covered: there is no search procedure for either class |
| `Docs/RMCObject-Search.md`, `Docs/RMTObject-Search.md` | consulted for intent only (S4) |

---

## 10. Against the vendor's documentation

Read for this section: `stock003/MSF_Map_Db/Docs/RMCObject-Search.md`, `RMTObject-Search.md`, `Core-Concepts.md`, `Database-Schema.md`. Both search pages were last changed on 2026-04-03 ("Documentation"); the search procedures were last changed on 2026-12-15 (the constant only). Citations are `file:line`.

### 10.1 What the documentation says about each broken or undetermined item

| Item | The documentation | Result |
|---|---|---|
| S1 `bError` NULL in MySQL | "Two result sets (or an error result set if validation fails)" (`RMCObject-Search.md:23`); the only error is `1`, `twRMCObjectIx is invalid` (`:104-106`) | Settled: a root that exists gets the two result sets. |
| S2 no `OUT nResult` in MySQL | The documented MySQL calls have seven arguments and no result variable: `CALL search_RMCObject('127.0.0.1', 1, 1, 0, 0, 0, 'Ear');` (`RMCObject-Search.md:79`), `CALL search_RMTObject('127.0.0.1', 1, 100, 1334500, 4653200, 4138400, 'Man');` (`RMTObject-Search.md:81`). Against that, the general rule: "Return 0 on success, negative otherwise (SQL Server's return value; MySQL's `nResult` output)" (`Core-Concepts.md:204`) | The search pages document the MySQL procedures as they are written, without a result code; the general page says every procedure has one. The service can only call a procedure that has one. For a reimplementation the result is the SQL Server one: `0`, or `-2` with the error row. |
| S3 no result code | As S2. | As S2. |
| S4 no subtree filter in MySQL | "Searches for celestial objects by name within a subtree" (`RMCObject-Search.md:7`); "Searches descendants of the specified object (not ancestors or siblings)" (`RMCObject-Search.md:86`, `RMTObject-Search.md:88`) | Settled: descendants of the root only. |
| S5 sector and parcel clauses | "Only searches objects of type greater than the root up to Community (type 9), plus Parcels (type 11)" (`RMTObject-Search.md:90`) | Parcels: settled, they are included. Sectors (type 10) not named `Sector (`: the documentation leaves them out, the SQL Server code includes them (D2 below). |
| S6 terrestrial distance | "`dDistance` ... Arc distance from search origin" (`RMTObject-Search.md:41`); "Normalizes search position to surface radius for distance calculations" (`:91`); "Returns up to 10 results ranked by: Type factor (closer types ranked higher) / Arc distance from search origin / Alphabetical name" (`:92-95`); "`@dX` ... Search origin X (world coordinates)" (`:16`); "Searches use the matrices to measure distances." (`Core-Concepts.md:117`) | Settled: rank by type factor times real arc distance and report the arc distance. Corrected in place in S6 and in section 7, step 5. What a (0, 0, 0) origin means is still not stated. |
| S7 celestial distance | "`dDistance` ... Distance from search origin" (`RMCObject-Search.md:40`); "`@dX` ... Search origin X (for proximity ranking)" (`:16`); ranked by "Type factor", "Distance from search origin", "Alphabetical name" (`:89-92`) | The documentation says the celestial search ranks by distance. Neither dialect computes one (D1 below). How a celestial distance would be computed is documented nowhere, so it stays undetermined; the literal order (type, then name) is the only one specified. |
| S8 unsigned subtraction | "`dFactor` ... Type-based ranking factor" (`RMCObject-Search.md:39`). Nothing more. | Unchanged. |
| S9 `nOrder` base | "`nOrder` ... Result ordering index" and "(matches parent result)" (`RMTObject-Search.md:39`, `:57`). No base is given. | Not settled. |
| S10 REST on SQL Server | REST is not mentioned in the database documentation. | Unchanged. |
| Limit and empty text | "Up to 10 matching objects" (`RMCObject-Search.md:25`); "If `@sText` is empty, both result sets are returned empty." (`:58`) | Agrees with sections 2 and 3. |
| Result columns | The twelve and eleven columns for C (`RMCObject-Search.md:27-56`), thirteen and twelve for T, with the old names `ObjectHead_wClass_Parent`, `ObjectHead_twParentIx`, `ObjectHead_wClass_Object`, `ObjectHead_twObjectIx` | Agrees with sections 2 and 3.3. The search rows keep the old names in the documentation too. |
| Ancestors | "`nAncestor` ... Ancestor depth (1 = parent, 2 = grandparent, etc.)" (`RMCObject-Search.md:56`) | Agrees. |

### 10.2 Where the documentation and the code disagree

**D1. The celestial search does not rank by distance.** Documentation: ranked by "Distance from search origin" (`RMCObject-Search.md:40`, `:91`). Code, both dialects: `dDistance = -1` for every row (SQL Server C `:87`, MySQL C `:86`), with the note "remove DESC from sort when distance can be properly calculated". The code's note is the more exact statement of the state of things; the documentation describes the goal.

**D2. Sectors in the terrestrial search.** Documentation: "up to Community (type 9), plus Parcels (type 11)" (`RMTObject-Search.md:90`). SQL Server code: also type 10 when the name does not start with `Sector (` (T `:102`). MySQL code: neither sectors nor parcels (T `:102`). The page dates from 2026-04-03 and the SQL Server clause was already on main, so it cannot be told which was written later; the SQL Server code is the fuller statement.

**D3. The terrestrial distance.** Documentation: arc distance from the search origin (above). SQL Server code: a constant when a position is given (section 3.2). MySQL code: sorts by the arc distance and reports the constant (S6). The documentation and the MySQL `ORDER BY` agree on the intent.

**D4. The MySQL result code.** `Core-Concepts.md:204` ("MySQL's `nResult` output") against the two search pages and the code, which have none (S2).

**D5. "closer types ranked higher".** `RMCObject-Search.md:90`: "Type factor (closer types ranked higher)". Code: the factor is `4 ^ (type - 7)` and the order is rising, so lower type numbers (larger kinds of thing) come first whatever the root's type is. "Closer" to the root's type and "lower" coincide because only types above the root's are matched.

### 10.3 Is there a normative specification

No. The two search pages are descriptive, unversioned, and older than the version-003 changes. They are the closest thing to a statement of intent for search and they settle S4 and S6. No document gives the wire form of a search request or acknowledgement; that is in `service.md`.
