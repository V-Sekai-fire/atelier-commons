# matrix.md — RMTMatrix / RMTSubsurface specification, version-003

Source read: `MSF_Map_Db` at 8fd13614cf66a068da11f2593d7a855050b74df7, `MySQL/Procedures/RMTMatrix/*.sql` (10 files),
`MySQL/Tables/RMTMatrix.sql`, and the callers in `MySQL/Procedures/RMTObject` (covered in `terrestrial.md`, same
directory). `SQL_Server/...` was opened only for the items in section 10. Nothing was executed. Line numbers are
those of the named file. Short paths: `M/` = `MySQL/Procedures/RMTMatrix/`, `T/` = `MySQL/Procedures/RMTObject/`,
`SS/` = `SQL_Server/Procedures/`.

A statement marked **inferred** rests on MySQL server behaviour that is not written in the sources.

Contents

1. Tables
2. Conventions (layout, coordinate systems, numeric codes, arithmetic rules)
3. Elementary procedures: Mult, Translate, Rotate, Scale, Inverse
4. Builders of the absolute matrix: Nul, Car, Cyl, Geo
5. call_RMTMatrix_Relative: relative matrix, position, quaternion, scale, columns overwritten
6. Who calls what, row lifecycle, net effect per mode
7. NULL and error propagation
8. Mathematical primitives
9. Quirks that are the same in SQL Server (not "plainly broken")
10. Plainly broken (literal versus intended)
11. Changed since main
12. Not determinable from the sources
D. Against the vendor's documentation (added in a second pass)
13. File checklist

---------------------------------------------------------------------------------------------------------------

## 1. Tables (`MySQL/Tables/RMTMatrix.sql`)

### RMTSubsurface (lines 21-38)

| column | type | meaning (comment lines 24-28) |
|---|---|---|
| `twRMTObjectIx` | BIGINT NOT NULL, PRIMARY KEY | the terrestrial object |
| `tnGeometry` | TINYINT UNSIGNED NOT NULL | 0 Nul, 1 Car, 2 Cyl, 3 Geo |
| `dA` | DOUBLE NOT NULL | Nul 0; Car x; Cyl angle (degrees); Geo latitude (degrees) |
| `dB` | DOUBLE NOT NULL | Nul 0; Car y; Cyl height; Geo longitude (degrees) |
| `dC` | DOUBLE NOT NULL | Nul 0; Car z; Cyl radius (signed); Geo radius (signed) |

The values stored are the caller's originals (degrees, signed radius), never the derived radians or |radius|.

### RMTMatrix (lines 40-69)

`bnMatrix BIGINT NOT NULL PRIMARY KEY`, then sixteen `DOUBLE NOT NULL` columns `d00 … d33`. Column defaults are the
identity (`d00 = d11 = d22 = d33 = 1`, every other cell 0; lines 44-62), so `INSERT INTO RMTMatrix (bnMatrix)
VALUES (k)` creates an identity row.

Comment, lines 30-31: `bnMatrix = twRMTObjectIx` is the transform for the subsurface, `bnMatrix = -twRMTObjectIx`
is the inverse transform. Every object therefore owns three rows: one RMTSubsurface row and two RMTMatrix rows
(`+ix`, `-ix`). The scratch index `999999999` (and `-999999999`) is used by `call_RMTObject_Compute` /
`get_RMTObject_Compute` (`terrestrial.md` section 13).

---------------------------------------------------------------------------------------------------------------

## 2. Conventions

### 2.1 Layout

* `dRC` is row R, column C. The translation is column 3 (`d03, d13, d23`); the bottom row is `0 0 0 1`.
* Column vectors: a point is transformed as `x' = (d00*x) + (d01*y) + (d02*z) + (d03*1)` and likewise for rows 1
  and 2 (`T/call_RMTObject_Compute.sql:159-161`, `T/call_RMTObject_Parent_Geo.sql:124-126`).
* The stored `+ix` matrix is **absolute**: it maps the object's local frame to the frame of the terrestrial root
  (the planet frame). The `-ix` row is its inverse. A relative (parent-local) matrix is never stored; it is
  computed into local variables by `call_RMTMatrix_Relative` (section 5) and decomposed into the object's
  `Transform_*` columns.
* Quaternions are `(dX, dY, dZ, dW)` = (x, y, z, w), w last.

### 2.2 Coordinate systems (Z up)

Source comments, verbatim:

    -- right handed (counter-clockwise rotation), Z up
    -- cylinder: the axis is +Z, theta == 0 degrees lies on +X, theta == 90 degrees lies on +Y
    -- local:    +X along theta, +Y along the axis, +Z away from the axis
    -- this is a special case of the geographic coordiate system with latitude = 0          (M/call_RMTMatrix_Cyl.sql:36-40)

    -- right handed (counter-clockwise rotation), Z up
    -- planet: +Z is the north pole, latitude 0 / longitude 0 lies on +X, latitude 0 / longitude 90 E lies on +Y
    -- local:  +X east, +Y north, +Z up (away from the planet's center)                     (M/call_RMTMatrix_Geo.sql:36-38)

### 2.3 Numeric codes, as the code tests them

| name | value | declared | tested |
|---|---|---|---|
| `RMTMATRIX_COORD_NUL` | 0 | `T/set_RMTObject_Transform.sql:48`, `T/set_RMTObject_RMTObject_Open.sql:64`, `M/call_RMTMatrix_Nul.sql:44` | `bCoord = RMTMATRIX_COORD_NUL` (Transform 92, 127; Open 118, 140) |
| `RMTMATRIX_COORD_CAR` | 1 | Transform 49, Open 65, `M/call_RMTMatrix_Car.sql:34` | Transform 95, 130; Open 121, 143 |
| `RMTMATRIX_COORD_CYL` | 2 | Transform 50, Open 66, `M/call_RMTMatrix_Cyl.sql:34` | Transform 98, 133; Open 124, 146 |
| `RMTMATRIX_COORD_GEO` | 3 | Transform 51, Open 67, `M/call_RMTMatrix_Geo.sql:34` | Transform 101, 136; Open 127, 149 |

The wire value `bCoord`, the constant and the stored `tnGeometry` are the same number. Any other value, and NULL,
is `call_Error (99, 'bCoord is invalid', nError)` in the callers (Transform 105, Open 131).

`SBO_CLASS_RMTOBJECT = 72` (`M/call_RMTMatrix_Nul.sql:43`, `M/call_RMTMatrix_Relative.sql:32`). "Has a terrestrial
parent" is always written `ObjectHead_Parent_wClass = 72 AND ObjectHead_Parent_twObjectIx <> 0`
(`Nul` 54, `Relative` 47).

### 2.4 Arithmetic rules (apply to every formula in this file)

1. Every value is an IEEE-754 binary64. Every `*`, `/`, `+`, `-` and `SQRT` is one correctly rounded operation.
   There is no fused multiply-add and no extended precision: each SQL operator is evaluated on its own
   (**inferred**: MySQL evaluates one `Item` at a time on doubles). A port must not let the compiler contract
   `a*b + c*d`.
2. Parentheses are those of the source. Where the source has none, `*` and `/` bind tighter than `+` and `-`,
   unary minus binds tighter than `*`, and operators of equal precedence associate left to right. So
   `(a) + (b) + (c) + (d)` is `(((a) + (b)) + (c)) + (d)` and `1 - 2 * y * y - 2 * z * z` is
   `(1 - ((2 * y) * y)) - ((2 * z) * z)`.
3. Integer literals (`1`, `2`, `4`, `0`) and decimal literals (`2.0`) meeting a DOUBLE operand are converted
   exactly to double first.
4. `RADIANS (x)` is the single product `x * k` with `k = π/180` rounded once to double,
   `k = 0.017453292519943295` (bits `0x3F91DF46A2529D39`). It is **not** `(x * π) / 180`. (**inferred**: MySQL
   implements `RADIANS` as multiplication by the precomputed constant `M_PI/180`; not visible in the sources.)
5. `SIN`, `COS` are the server's C library functions on the radian argument (section 12).
6. Name resolution: an unqualified name that is both a local variable or parameter and a column (`d00`,
   `bnMatrix`, `twRMTObjectIx`, `dX`) is the variable; a column is always written with its table alias (`m.d00`,
   `ml.d00`, `mr.d00`). The code is written consistently with this MySQL rule.
7. Signed zero: several formulas multiply by the literal constants 0 and 1 and add the results. Written out or
   simplified, the values are identical except possibly for the sign of a zero. The sign of a zero is never
   observable here: `Format_Double` writes `0` for both, no comparison distinguishes them, and no `ATAN2` is taken
   of these cells. Sections 3 and 4 give the literal form and, where useful, the value-identical short form.

---------------------------------------------------------------------------------------------------------------

## 3. Elementary procedures

Notation: `prod(A, B)` is the 4x4 product with each cell computed exactly as

    out[i][j] = (((A[i][0] * B[0][j]) + (A[i][1] * B[1][j])) + (A[i][2] * B[2][j])) + (A[i][3] * B[3][j])

for i = 0..3, j = 0..3, cells assigned in the order `d00, d01, d02, d03, d10, …, d33`.

### 3.1 call_RMTMatrix_Mult (`M/call_RMTMatrix_Mult.sql`)

    call_RMTMatrix_Mult (IN bnMatrix_R BIGINT, IN bnMatrix_L BIGINT)                 (lines 25-29)

1. Read the sixteen cells of row `bnMatrix_R` into locals `r00 … r33` (lines 38-47).
2. Multi-table UPDATE of row `bnMatrix_R` joined to row `bnMatrix_L` (lines 49-71):
   `row R := prod (row L, r)`, e.g. line 51
   `mr.d00 = (ml.d00 * r00) + (ml.d01 * r10) + (ml.d02 * r20) + (ml.d03 * r30)`.

So `R := L · R`, with the old R taken from the locals. If row L does not exist the join is empty and R is left
unchanged. If row R does not exist nothing happens. No result, no status.

### 3.2 call_RMTMatrix_Translate (`M/call_RMTMatrix_Translate.sql`)

    call_RMTMatrix_Translate (IN bnMatrix_L BIGINT, IN dX DOUBLE, IN dY DOUBLE, IN dZ DOUBLE)     (lines 25-31)

Locals (lines 33-51): the matrix `X = [1 0 0 dX; 0 1 0 dY; 0 0 1 dZ; 0 0 0 1]` in `d00 … d33`.
Single-table UPDATE of row L (lines 53-74), written as `L := prod (L, X)` but reading the row's own columns
(`ml.d00 = (ml.d00 * d00) + (ml.d01 * d10) + (ml.d02 * d20) + (ml.d03 * d30)`, …). See section 10 item 2 for the
evaluation-order remark. Result, for i = 0..3 (value-identical short form):

    L[i][0], L[i][1], L[i][2] unchanged
    L[i][3] = (((L[i][0] * dX) + (L[i][1] * dY)) + (L[i][2] * dZ)) + (L[i][3] * 1)

### 3.3 call_RMTMatrix_Rotate (`M/call_RMTMatrix_Rotate.sql`)

    call_RMTMatrix_Rotate (IN bnMatrix_L BIGINT, IN dX DOUBLE, IN dY DOUBLE, IN dZ DOUBLE, IN dW DOUBLE)   (lines 25-32)

Rotation matrix from the quaternion, exactly as declared (lines 34-52); the quaternion is used as given, not
normalised:

    d00 = 1 - 2 * dY * dY - 2 * dZ * dZ      d01 =     2 * dX * dY - 2 * dZ * dW      d02 =     2 * dX * dZ + 2 * dY * dW      d03 = 0
    d10 =     2 * dX * dY + 2 * dZ * dW      d11 = 1 - 2 * dX * dX - 2 * dZ * dZ      d12 =     2 * dY * dZ - 2 * dX * dW      d13 = 0
    d20 =     2 * dX * dZ - 2 * dY * dW      d21 =     2 * dY * dZ + 2 * dX * dW      d22 = 1 - 2 * dX * dX - 2 * dY * dY      d23 = 0
    d30 = 0                                  d31 = 0                                  d32 = 0                                  d33 = 1

With rule 2.4(2): `d00 = (1 - ((2*dY)*dY)) - ((2*dZ)*dZ)`, `d01 = ((2*dX)*dY) - ((2*dZ)*dW)`,
`d02 = ((2*dX)*dZ) + ((2*dY)*dW)`, and so on.

Then (lines 61-70) the sixteen cells of row L are read into locals `l00 … l33`, and (lines 72-93)
`row L := prod (l, d)`, e.g. line 73 `ml.d00 = (l00 * d00) + (l01 * d10) + (l02 * d20) + (l03 * d30)`.
Because the old cells are in locals this is the true product `L · R`. Value-identical short form:

    L'[i][j] = ((l[i][0] * d0j) + (l[i][1] * d1j)) + (l[i][2] * d2j)      for j = 0, 1, 2
    L'[i][3] = l[i][3]

### 3.4 call_RMTMatrix_Scale (`M/call_RMTMatrix_Scale.sql`)

    call_RMTMatrix_Scale (IN bnMatrix_L BIGINT, IN dX DOUBLE, IN dY DOUBLE, IN dZ DOUBLE)         (lines 25-31)

Locals (lines 33-51): `X = diag (dX, dY, dZ, 1)`. Single-table UPDATE of row L, same shape as Translate
(lines 53-74). Result (value-identical short form; section 10 item 2):

    L[i][0] = L[i][0] * dX        L[i][1] = L[i][1] * dY        L[i][2] = L[i][2] * dZ        L[i][3] unchanged

### 3.5 call_RMTMatrix_Inverse (`M/call_RMTMatrix_Inverse.sql`)

    call_RMTMatrix_Inverse (IN bnMatrix BIGINT, OUT nResult INT)                                  (lines 25-29)

`nResult = 0` (line 42). Read row `bnMatrix` into locals `d00 … d33` (lines 44-53). Then, in this order
(lines 55-69):

    s0 = d00 * d11 - d10 * d01        c5 = d22 * d33 - d32 * d23
    s1 = d00 * d12 - d10 * d02        c4 = d21 * d33 - d31 * d23
    s2 = d00 * d13 - d10 * d03        c3 = d21 * d32 - d31 * d22
    s3 = d01 * d12 - d11 * d02        c2 = d20 * d33 - d30 * d23
    s4 = d01 * d13 - d11 * d03        c1 = d20 * d32 - d30 * d22
    s5 = d02 * d13 - d12 * d03        c0 = d20 * d31 - d30 * d21

    dDeterminant = s0 * c5 - s1 * c4 + s2 * c3 + s3 * c2 - s4 * c1 + s5 * c0

(each `x * y - z * w` is `(x*y) - (z*w)`; the determinant is
`(((((s0*c5) - (s1*c4)) + (s2*c3)) + (s3*c2)) - (s4*c1)) + (s5*c0)`).

`IF dDeterminant <> 0` (line 71): `dDeterminant_ = 1 / dDeterminant` (line 73), then UPDATE the row
`0 - bnMatrix` (lines 75-95) with

    d00 = ( d11 * c5 - d12 * c4 + d13 * c3) * dDeterminant_
    d01 = (-d01 * c5 + d02 * c4 - d03 * c3) * dDeterminant_
    d02 = ( d31 * s5 - d32 * s4 + d33 * s3) * dDeterminant_
    d03 = (-d21 * s5 + d22 * s4 - d23 * s3) * dDeterminant_

    d10 = (-d10 * c5 + d12 * c2 - d13 * c1) * dDeterminant_
    d11 = ( d00 * c5 - d02 * c2 + d03 * c1) * dDeterminant_
    d12 = (-d30 * s5 + d32 * s2 - d33 * s1) * dDeterminant_
    d13 = ( d20 * s5 - d22 * s2 + d23 * s1) * dDeterminant_

    d20 = ( d10 * c4 - d11 * c2 + d13 * c0) * dDeterminant_
    d21 = (-d00 * c4 + d01 * c2 - d03 * c0) * dDeterminant_
    d22 = ( d30 * s4 - d31 * s2 + d33 * s0) * dDeterminant_
    d23 = (-d20 * s4 + d21 * s2 - d23 * s0) * dDeterminant_

    d30 = (-d10 * c3 + d11 * c1 - d12 * c0) * dDeterminant_
    d31 = ( d00 * c3 - d01 * c1 + d02 * c0) * dDeterminant_
    d32 = (-d30 * s3 + d31 * s1 - d32 * s0) * dDeterminant_
    d33 = ( d20 * s3 - d21 * s1 + d22 * s0) * dDeterminant_

Each bracket is `(((±a) * c) ± (b * c')) ± (e * c'')` left to right, then one multiplication by
`dDeterminant_` (multiplication by the reciprocal, not division by the determinant). The right-hand names are the
locals, so every cell uses the original forward matrix. `nResult = 1` (line 97).

If the determinant is exactly 0 (or the forward row is missing, which leaves every local NULL), the inverse row is
not touched and `nResult` stays 0. Every caller creates the inverse row as an identity just before, so a singular
forward matrix leaves an identity inverse in place. No caller looks at `nResult`.

This is the full general 4x4 cofactor inverse; I checked every cell against the standard `s`/`c` 2x2-minor
formulation and found no deviation.

---------------------------------------------------------------------------------------------------------------

## 4. Builders of the absolute matrix

Each builder inserts the RMTSubsurface row, inserts the forward row `+ix`, inserts an identity row `-ix`, then
calls `call_RMTMatrix_Inverse (ix, nResult)`. None deletes existing rows: the three rows must not exist
(primary keys), which the callers guarantee (section 6.2).

### 4.1 call_RMTMatrix_Nul (`M/call_RMTMatrix_Nul.sql`)

    call_RMTMatrix_Nul (IN ObjectHead_Parent_wClass SMALLINT, IN ObjectHead_Parent_twObjectIx BIGINT, IN twRMTObjectIx BIGINT,
                        IN Transform_Position_dX, _dY, _dZ DOUBLE, IN Transform_Rotation_dX, _dY, _dZ, _dW DOUBLE,
                        IN Transform_Scale_dX, _dY, _dZ DOUBLE, OUT nResult INT)                  (lines 25-41)

Steps, in order:

1. `INSERT RMTSubsurface (ix, 0, 0, 0, 0)` (lines 46-48).
2. `INSERT RMTMatrix (bnMatrix) VALUES (ix)` — identity (lines 50-52).
3. If parent class = 72 and parent index <> 0: `call_RMTMatrix_Mult (ix, parent)` — row ix := P · I, i.e. a
   copy of the parent's absolute matrix P (lines 54-57). If the parent has no `+parent` row, the row stays identity.
4. `call_RMTMatrix_Translate (ix, Position)` (line 59).
5. `call_RMTMatrix_Rotate (ix, Rotation)` (line 61).
6. `call_RMTMatrix_Scale (ix, Scale)` (line 63).
7. `INSERT RMTMatrix (bnMatrix) VALUES (0 - ix)` — identity (lines 65-67).
8. `call_RMTMatrix_Inverse (ix, nResult)` (line 69).

So `M = P · T · R · S` (P = identity when there is no terrestrial parent). Composing sections 3.1-3.4, the stored
forward matrix is, value for value (with `Rjk` the cells of 3.3 computed from the input quaternion,
`t = Position`, `s = Scale`):

    for i = 0..3:
        M[i][3] = (((P[i][0] * t.x) + (P[i][1] * t.y)) + (P[i][2] * t.z)) + P[i][3]
        for j = 0..2:
            M[i][j] = (((P[i][0] * R0j) + (P[i][1] * R1j)) + (P[i][2] * R2j)) * s[j]

Without a terrestrial parent this is exactly `M[i][j] = Rij * s[j]`, `M[i][3] = t[i]`, bottom row `0 0 0 1`.
The translation is computed before the rotation and the scale are applied, and the rotation product is formed
before the multiplication by the scale; a port that multiplies in another order (for instance `R·S` first, as
`Version/003-Convert_to_Z_up.sql:370-398` does for migrated rows) gets different last bits.

### 4.2 call_RMTMatrix_Car (`M/call_RMTMatrix_Car.sql`)

    call_RMTMatrix_Car (IN twRMTObjectIx BIGINT, IN dX DOUBLE, IN dY DOUBLE, IN dZ DOUBLE, OUT nResult INT)   (lines 25-32)

1. `INSERT RMTSubsurface (ix, 1, dX, dY, dZ)` (lines 36-38).
2. Forward row (lines 40-54):

       1  0  0  dX
       0  1  0  dY
       0  0  1  dZ
       0  0  0  1

3. Identity row `-ix` (lines 56-58); `call_RMTMatrix_Inverse (ix, nResult)` (line 60).

No rotation, no scale, not multiplied by the parent's matrix: `(dX, dY, dZ)` is a position in the root frame.

### 4.3 call_RMTMatrix_Cyl (`M/call_RMTMatrix_Cyl.sql`)

    call_RMTMatrix_Cyl (IN twRMTObjectIx BIGINT, IN dTheta DOUBLE, IN dHeight DOUBLE, IN dRadius DOUBLE, OUT nResult INT)   (lines 25-32)

Evaluation, in order (lines 42-53):

    dThe  = RADIANS (dTheta)            -- dTheta in degrees
    dRad  = dRadius
    dOI   = 1
    dCThe = COS (dThe)
    dSThe = SIN (dThe)
    IF dRad < 0 THEN  dRad = dRad * -1;  dOI = dOI * -1;  END IF

`nResult = 0` (line 68). `INSERT RMTSubsurface (ix, 2, dTheta, dHeight, dRadius)` (lines 70-72; original degrees,
signed radius). Forward row, verbatim (lines 84-87):

    d00 = dOI * -dSThe      d01 = 0      d02 = dOI * dCThe      d03 = dRad * dCThe
    d10 = dOI *  dCThe      d11 = 0      d12 = dOI * dSThe      d13 = dRad * dSThe
    d20 = 0                 d21 = 1      d22 = 0                d23 = dHeight
    d30 = 0                 d31 = 0      d32 = 0                d33 = 1

(`dOI * -dSThe` is `dOI * (-dSThe)`.) Then the identity row `-ix` (lines 90-92) and
`call_RMTMatrix_Inverse (ix, nResult)` (line 94).

Source derivation (lines 55-66; comment text, column spacing condensed here):

    -- MXform_Identity     (MXform);
    -- MXform_Translate    (MXform, dRad * dCThe, dRad * dSThe, dHeight);
    -- MXform_Rotate_Z     (MXform, dThe);                 -- +x axis aligns with theta
    -- MXform_Axes         (MXform);                       -- local x, y, z (along theta, along the axis, outward) align with +y, +z, +x
    -- MXform_Rotate_Y     (MXform, 90 -/+ 90);            -- inside or outside (direction depends on dOI)
    -- Matrix multiplication progresses left to right
    -- [ 1 0 0 X ]   [ dCThe -dSThe 0 0 ]   [ 0 0 1 0 ]   [ dOI 0 0   0 ]
    -- [ 0 1 0 Y ] X [ dSThe  dCThe 0 0 ] X [ 1 0 0 0 ] X [ 0   1 0   0 ]
    -- [ 0 0 1 Z ]   [ 0      0     1 0 ]   [ 0 1 0 0 ]   [ 0   0 dOI 0 ]
    -- [ 0 0 0 1 ]   [ 0      0     0 1 ]   [ 0 0 0 1 ]   [ 0   0 0   1 ]

I multiplied these four matrices out by hand and the result equals the stored row cell for cell.

Meaning: origin at `(|r|·cos θ, |r|·sin θ, height)`. Local axes (columns 0, 1, 2) for positive radius:
+X = (−sin θ, cos θ, 0) along increasing θ; +Y = (0, 0, 1) the axis; +Z = (cos θ, sin θ, 0) outward.
Negative radius: the origin uses |radius| and local X and Z are negated (a half turn about local Y; the
determinant stays +1), so +Z points at the axis. Radius 0 is rejected by the caller's validation, not here.
Not multiplied by the parent's matrix.

### 4.4 call_RMTMatrix_Geo (`M/call_RMTMatrix_Geo.sql`)

    call_RMTMatrix_Geo (IN twRMTObjectIx BIGINT, IN dLatitude DOUBLE, IN dLongitude DOUBLE, IN dRadius DOUBLE, OUT nResult INT)   (lines 25-32)

Evaluation, in order (lines 40-54):

    dLat  = RADIANS (dLatitude)         -- degrees in
    dLon  = RADIANS (dLongitude)
    dRad  = dRadius
    dOI   = 1
    dCLat = COS (dLat)
    dSLat = SIN (dLat)
    dCLon = COS (dLon)
    dSLon = SIN (dLon)
    IF dRad < 0 THEN  dRad = dRad * -1;  dOI = dOI * -1;  END IF

`nResult = 0` (line 70). `INSERT RMTSubsurface (ix, 3, dLatitude, dLongitude, dRadius)` (lines 72-74).
Forward row, verbatim (lines 86-89):

    d00 = dOI * -dSLon      d01 = -dSLat * dCLon      d02 = dOI * dCLat * dCLon      d03 = dRad * dCLat * dCLon
    d10 = dOI *  dCLon      d11 = -dSLat * dSLon      d12 = dOI * dCLat * dSLon      d13 = dRad * dCLat * dSLon
    d20 = 0                 d21 =  dCLat              d22 = dOI * dSLat              d23 = dRad * dSLat
    d30 = 0                 d31 =  0                  d32 = 0                        d33 = 1

Products associate left: `dOI * dCLat * dCLon` = `(dOI * dCLat) * dCLon`; `dRad * dCLat * dCLon` =
`(dRad * dCLat) * dCLon`; `-dSLat * dCLon` = `(-dSLat) * dCLon`. Then the identity row `-ix` (lines 92-94) and
`call_RMTMatrix_Inverse (ix, nResult)` (line 96).

Source derivation (lines 56-68; comment text, column spacing condensed here):

    -- MXform_Identity     (MXform);
    -- MXform_Translate    (MXform, dRad * dCLat * dCLon, dRad * dCLat * dSLon, dRad * dSLat);
    -- MXform_Rotate_Z     (MXform, dLon);                 -- +x axis aligns with longitude
    -- MXform_Rotate_Y     (MXform, -dLat);                -- +x axis aligns with latitude
    -- MXform_Axes         (MXform);                       -- local x, y, z (east, north, up) align with +y, +z, +x
    -- MXform_Rotate_Y     (MXform, 90 -/+ 90);            -- inside or outside (direction depends on dOI)
    -- Matrix multiplication progresses left to right
    -- [ 1 0 0 X ]   [ dCLon -dSLon 0 0 ]   [ dCLat 0 -dSLat 0 ]   [ 0 0 1 0 ]   [ dOI 0 0   0 ]
    -- [ 0 1 0 Y ] X [ dSLon  dCLon 0 0 ] X [ 0     1  0     0 ] X [ 1 0 0 0 ] X [ 0   1 0   0 ]
    -- [ 0 0 1 Z ]   [ 0      0     1 0 ]   [ dSLat 0  dCLat 0 ]   [ 0 1 0 0 ]   [ 0   0 dOI 0 ]
    -- [ 0 0 0 1 ]   [ 0      0     0 1 ]   [ 0     0  0     1 ]   [ 0 0 0 1 ]   [ 0   0 0   1 ]

Multiplied out by hand, the product equals the stored row cell for cell.

Meaning: origin at `|r|·(cos lat·cos lon, cos lat·sin lon, sin lat)`. Local axes for positive radius:
+X = (−sin lon, cos lon, 0) east; +Y = (−sin lat·cos lon, −sin lat·sin lon, cos lat) north;
+Z = (cos lat·cos lon, cos lat·sin lon, sin lat) up. Negative radius: origin at |radius|, local X and Z negated
(X west, Z toward the centre, Y still north). Not multiplied by the parent's matrix.

Cyl is Geo at latitude 0 with the Z translation replaced by `dHeight`; Cyl writes the exact constants 0 and 1
where Geo at latitude 0 computes `-SIN(0) * dCLon` (a zero) and `COS(0)` (1).

---------------------------------------------------------------------------------------------------------------

## 5. call_RMTMatrix_Relative (`M/call_RMTMatrix_Relative.sql`)

    call_RMTMatrix_Relative (IN ObjectHead_Parent_wClass SMALLINT, IN ObjectHead_Parent_twObjectIx BIGINT, IN twRMTObjectIx BIGINT)   (lines 25-30)

No OUT parameter, no result set.

### 5.1 The relative matrix D (locals `d00 … d33`)

**Parent class = 72 and parent index <> 0** (lines 47-78): with `ml` = the row `0 - parent` (the parent's inverse)
and `mr` = the row `ix`, `D = prod (ml, mr)` in the notation of section 3, e.g. line 51
`(ml.d00 * mr.d00) + (ml.d01 * mr.d10) + (ml.d02 * mr.d20) + (ml.d03 * mr.d30)`. The product is selected straight
into the locals; nothing is stored. If either row is missing the SELECT returns no row and all sixteen locals
stay NULL (section 7).

**Otherwise** (lines 79-109): D is a copy of row `ix` — as written, with `d22` and `d23` exchanged
(section 10 item 1).

### 5.2 Position (lines 113-115)

    dTX = d03        dTY = d13        dTZ = d23

### 5.3 Rotation quaternion (lines 121-161)

    dTrace = d00 + d11 + d22                                           -- (d00 + d11) + d22

    IF dTrace > 0 THEN
        dS  = 1 / (SQRT (dTrace + 1) * 2)
        dRX = (d21 - d12) * dS
        dRY = (d02 - d20) * dS
        dRZ = (d10 - d01) * dS
        dRW = 1 / (dS * 4)
    ELSEIF d00 > d11 AND d00 > d22 THEN
        dS  = 2 * SQRT (1 + d00 - d11 - d22)                           -- ((1 + d00) - d11) - d22
        dRX = dS / 4
        dRY = (d01 + d10) / dS
        dRZ = (d02 + d20) / dS
        dRW = (d21 - d12) / dS
    ELSEIF d11 > d22 THEN
        dS  = 2 * SQRT (1 + d11 - d00 - d22)
        dRX = (d01 + d10) / dS
        dRY = dS / 4
        dRZ = (d12 + d21) / dS
        dRW = (d02 - d20) / dS
    ELSE
        dS  = 2 * SQRT (1 + d22 - d00 - d11)
        dRX = (d02 + d20) / dS
        dRY = (d12 + d21) / dS
        dRZ = dS / 4
        dRW = (d10 - d01) / dS
    END IF

    dN  = SQRT ((dRX * dRX) + (dRY * dRY) + (dRZ * dRZ) + (dRW * dRW))  -- sums left to right
    dRX = dRX / dN      dRY = dRY / dN      dRZ = dRZ / dN      dRW = dRW / dN

The first branch multiplies by `dS`; the other three divide by `dS`. `dRW` of the first branch is
`1 / (dS * 4)`, two operations. The final step is four divisions by `dN`, not multiplications by `1/dN`.
The sign of the quaternion is whatever the branch gives (w >= 0 in the first branch); there is no
canonicalisation.

### 5.4 Scale (lines 167-169) — column norms of D

    dSX = SQRT ((d00 * d00) + (d10 * d10) + (d20 * d20))
    dSY = SQRT ((d01 * d01) + (d11 * d11) + (d21 * d21))
    dSZ = SQRT ((d02 * d02) + (d12 * d12) + (d22 * d22))

### 5.5 Columns overwritten (lines 173-184)

One UPDATE of the RMTObject row `ObjectHead_Self_twObjectIx = twRMTObjectIx` sets these ten columns and nothing
else:

    Transform_Position_dX = dTX     Transform_Position_dY = dTY     Transform_Position_dZ = dTZ
    Transform_Rotation_dX = dRX     Transform_Rotation_dY = dRY     Transform_Rotation_dZ = dRZ     Transform_Rotation_dW = dRW
    Transform_Scale_dX    = dSX     Transform_Scale_dY    = dSY     Transform_Scale_dZ    = dSZ

`ObjectHead_twEventIz` is not touched and no event is written here. The values replace whatever the event
procedure stored a moment earlier (the caller's as-sent transform). The event text was already produced from the
as-sent values (`terrestrial.md` sections 7.8, 7.9), so the event and the stored row differ.

---------------------------------------------------------------------------------------------------------------

## 6. Callers, lifecycle, net effect

### 6.1 Callers of the builders and of Relative

| caller | builder arguments | Relative arguments |
|---|---|---|
| `T/set_RMTObject_Transform.sql:127-141` | Nul `(ParentClass, ParentIx, ix, transform)` or Car/Cyl/Geo `(ix, dA, dB, dC)`, by `bCoord` | `(ParentClass, ParentIx, ix)` — the object's real parent, read by `call_RMTObject_Validate` |
| `T/set_RMTObject_RMTObject_Open.sql:140-154` | Nul `(72, parentIx, newIx, transform)` or Car/Cyl/Geo `(newIx, dA, dB, dC)` | `(72, parentIx, newIx)` |
| `T/set_RMTObject_Campus_Open_Earth.sql:288-290` | Geo `(newIx, dLatitude, dLongitude, dRadius)` from `call_RMTObject_Compute` | `(72, twRMTParentIx, newIx)` |
| `T/set_RMTObject_Fabric_Open_Earth.sql:205-219`, `..._Misc.sql:227-241` | by `bCoord` (only Geo is reachable) | `(72, parentIx, newIx)` |
| `T/call_RMTObject_Compute.sql:153`, `T/get_RMTObject_Compute.sql:147` | Geo `(999999999, dLat_Mid, dLon_Mid, dRad)` | none |
| `RMCObject/set_RMCObject_RMTObject_Open.sql:142-154`, `RMRoot/set_RMRoot_RMTObject_Open.sql:142-154` (outside this scope) | same pattern | `(71 or 70, parentIx, newIx)` — always the "otherwise" branch of 5.1 |

The `nResult` passed to the builders by Transform and Open is the public procedure's own OUT parameter; it is
overwritten by `SET nResult = bCommit - 1 - nError` at the end, so the inverse status never reaches a caller.

### 6.2 Row lifecycle

* Create: the builder (section 4) inserts all three rows.
* Replace: `set_RMTObject_Transform` deletes the two RMTMatrix rows and the RMTSubsurface row of the object
  (`T/set_RMTObject_Transform.sql:114-121`; row counts not checked — "assume these succeeded for now", line 125)
  and then calls the builder.
* Delete: `call_RMTObject_Delete_Descendants` deletes both matrix rows and the subsurface row of every object
  in the subtree and requires at least one row deleted by each statement when called with an index
  (`T/call_RMTObject_Delete_Descendants.sql:87-108`).

### 6.3 Net effect per mode (intended arithmetic)

| bCoord | forward `+ix` | what `dA, dB, dC` mean | what ends up in `Transform_*` |
|---|---|---|---|
| 0 Nul | `P · T · R · S` (P = parent's absolute matrix, or identity when the parent is not terrestrial) | ignored; stored 0, 0, 0 | decomposition of `P⁻¹ · M` — the as-sent transform again, up to rounding in the inverse and the two products |
| 1 Car | translation `(dA, dB, dC)` in the root frame | x, y, z | decomposition of `P⁻¹ · M`: the position in the parent's frame, the parent's inverse rotation and scale |
| 2 Cyl | section 4.3 | theta (degrees), height, radius | decomposition of `P⁻¹ · M` |
| 3 Geo | section 4.4 | latitude (degrees), longitude (degrees), radius | decomposition of `P⁻¹ · M` |

For modes 1-3 the as-sent `Transform_*` arguments take no part in the matrix. They are still written to the row
and published in the event before Relative overwrites the row.

Moving an object does not rebuild its descendants: their `+ix` / `-ix` rows keep the old absolute matrices and
their `Transform_*` columns keep the old relative values.

---------------------------------------------------------------------------------------------------------------

## 7. NULL and error propagation

MySQL DOUBLE has no NaN and no infinity. (**inferred**, MySQL behaviour)

* `SQRT` of a negative number, division by zero and `ASIN` outside [−1, 1] give NULL; NULL propagates through
  arithmetic; a comparison with NULL is not true.
* A finite operation that overflows raises SQL error 1690 and aborts the whole call.
* In `Relative`: if D is NULL (missing rows) the first three quaternion tests are not true, the last branch runs
  and everything is NULL; a degenerate D (all-zero rotation part) gives `dN = 0` and NULL quotients. The UPDATE
  then assigns NULL to NOT NULL columns, which is an SQL error in strict mode. None of the procedures has a
  handler, so the public procedure aborts with its transaction open and its temporary tables in place
  (`terrestrial.md` section 0.4).
* Trace exactly 0 or negative takes the second to fourth branch; `1 + d00 - d11 - d22` can be negative for a
  matrix that is not a rotation (scaled, sheared), giving a NULL `dS`.

A port has to pick a behaviour for these cases; the sources define none beyond "the call fails".

---------------------------------------------------------------------------------------------------------------

## 8. Mathematical primitives

Used in `Procedures/RMTMatrix`:

| primitive | where | note |
|---|---|---|
| `+`, `-`, `*`, `/`, unary `-` on binary64 | everywhere | one rounding per operation, no FMA |
| `SQRT (x)` | Relative 125, 133, 141, 148, 156, 167-169 | correctly rounded |
| `SIN (x)`, `COS (x)` | Cyl 46-47, Geo 45-48 | radians; the server's libm |
| `RADIANS (x)` | Cyl 42, Geo 40-41 | `x * 0.017453292519943295` (2.4 rule 4) |
| comparisons `<`, `>`, `<>` with 0 and between cells | Cyl 49, Geo 50, Inverse 71, Relative 123-139 | |

Not used in `Procedures/RMTMatrix`: `ASIN`, `ATAN2`, `POW`, `ABS`, `FLOOR`, `DEGREES`, `PI`, `SIGN`, `ACOS`. The
negative-radius flip is `IF dRad < 0` with `* -1`.

Used by the terrestrial procedures that feed or read these matrices (detail in `terrestrial.md` section 15):
`ASIN`, `ATAN2 (y, x)`, `DEGREES`, `ABS`, `POW`, `RAND`, `MIN` / `MAX` aggregates.

---------------------------------------------------------------------------------------------------------------

## 9. Quirks that are the same in SQL Server (reproduce as written)

1. The quaternion is extracted from D without first dividing its columns by the scale, so it is the rotation only
   when the scale is 1. With any other scale the trace test and the `1 + …` terms are off and the normalisation
   does not repair it. The scale extraction is the column norm, so a negative scale comes back positive.
   Same code in `SS/RMTMatrix/call_RMTMatrix_Relative.sql:115-167`. The documentation says only "Extracts rotation
   as a quaternion from the rotation portion of the matrix" and "Extracts scale from the column magnitudes"
   (`Docs/RMTObject-Call.md:1615-1616`): the scale rule is confirmed, the rotation rule for scaled matrices stays
   open (section D.1).
2. Car, Cyl and Geo matrices are absolute (root frame) and ignore the parent's matrix; only Nul composes with the
   parent. `Docs/Core-Concepts.md:106, 114` say the same; `Docs/RMTObject.md:48-49` says "the parent's frame" /
   "the parent's +Z axis" (section D.3).
3. Nul composes with the parent only when the parent is terrestrial (class 72). Under a celestial or root parent
   the matrix is just `T · R · S`.
4. The inverse status is ignored by every caller (6.1); a singular matrix (a zero scale component) leaves an
   identity inverse, and children then get `D = I · M`.
5. The quaternion given to Rotate is not normalised and not validated beyond the NULL tests of the callers.
6. Descendants are not refreshed when an ancestor moves (6.3).
7. `Cyl` and `Geo` set `nResult = 0` before working; `Car` and `Nul` leave it to `Inverse`.

---------------------------------------------------------------------------------------------------------------

## 10. Plainly broken

### 1. `call_RMTMatrix_Relative`: `d22` and `d23` are exchanged when there is no terrestrial parent

* Text: `M/call_RMTMatrix_Relative.sql:92-95` selects `mr.d20, mr.d21, mr.d23, mr.d22` and line 104 receives them
  `INTO … d20, d21, d22, d23`. `SELECT … INTO` assigns by position.
* Literally: local `d22` = stored `d23` (the Z translation) and local `d23` = stored `d22`. Consequences in
  section 5: `dTZ` = the matrix's `d22` cell; `dTrace = d00 + d11 + (Z translation)`; the branch tests
  `d00 > d22`, `d11 > d22` and the `1 + d22 - …` terms use the Z translation; `dSZ = SQRT (d02² + d12² +
  (Z translation)²)`. Example: a Nul object under a celestial parent, position (x, y, z), identity rotation,
  scale 1: stored `Transform_Position = (x, y, 1)`, `dTrace = 2 + z`, and for z > −2 the first branch gives
  rotation (0, 0, 0, 1) and `Transform_Scale = (1, 1, |z|)`.
* Reached by: `set_RMTObject_Transform` on an object whose parent is not terrestrial (class 70 or 71), and by
  the root and celestial "open terrestrial" procedures (outside this scope).
* Intended: a plain copy, `d22 = mr.d22`, `d23 = mr.d23`. Evidence: the SQL Server original lists the same two
  lines in the same odd order but assigns **by name**, `@d23 = mr.d23, @d22 = mr.d22`
  (`SS/RMTMatrix/call_RMTMatrix_Relative.sql:89-90`), which is correct there; the port to positional `INTO` kept
  the source order. The source comment says "copy matrix to local variables" (line 80). The vendor's
  documentation settles it: "Otherwise, uses the object's matrix directly" and "Extracts translation from the
  matrix (column 3)" (`Docs/RMTObject-Call.md:1613-1614`); "The translation is in `d03`, `d13`, `d23`"
  (`Docs/Database-Schema.md:177`). The parent branch fills
  the same locals in natural order (lines 61-64, 71-74).
* Specification of the intended behaviour: D = the stored row `ix`, cell for cell; then sections 5.2-5.5
  unchanged.

### 2. `Translate` and `Scale` update a row from its own already-updated columns

* Text: `M/call_RMTMatrix_Translate.sql:53-74`, `M/call_RMTMatrix_Scale.sql:53-74`: single-table
  `UPDATE RMTMatrix AS ml SET ml.d00 = (ml.d00 * d00) + …, ml.d01 = (ml.d00 * d01) + …`. A MySQL single-table
  UPDATE evaluates assignments left to right and a later one sees the new value of an earlier column
  (**inferred** from MySQL's documented behaviour; the sources say so themselves: "MySQL applies SET assignments
  left to right, so the old cells are read first", `M/call_RMTMatrix_Mult.sql:36`, `M/call_RMTMatrix_Rotate.sql:59`;
  and `Version/003-Convert_to_Z_up.sql:37-38`).
* Literally: `ml.d01 = (new d00 * 0) + (d01 * d11) + …`, `ml.d03 = (new d00 * dX) + …`. For Translate the first
  three cells of each row are rewritten with their own value (`x*1 + y*0 + z*0 + w*0`), so the fourth sees the
  same numbers. For Scale every already-changed cell is multiplied by a literal 0. The result therefore equals
  the true product `L · X` for all finite inputs (the short forms in 3.2 and 3.4); only the sign of a zero can
  differ.
* Intended: the true product, as `Mult` and `Rotate` now compute it from locals. Literal and intended coincide in
  value, so there is nothing to choose; implement the short forms of 3.2 and 3.4.

### 3. Nothing else

`Mult`, `Rotate`, `Inverse`, `Nul`, `Car`, `Cyl`, `Geo` do what their text and comments say. In particular the
`Rotate` evaluation-order defect of the old branch is gone (section 11), no OUT parameter is shadowed, and the
`bCoord` codes agree with the constants.

---------------------------------------------------------------------------------------------------------------

## 11. Changed since main (against the old `spec/matrix.md`)

| topic | old spec (main) | version-003 |
|---|---|---|
| Up axis | Y up, −Z forward; Cyl axis Y, θ = 0 on +Z; Geo pole +Y, lon 0 on +Z | Z up; Cyl axis +Z, θ = 0 on +X; Geo pole +Z, lat 0 / lon 0 on +X, lon 90 E on +Y (2.2) |
| Geo local frame | +X east, +Y up, +Z south | +X east, +Y north, +Z up (4.4) |
| Geo forward row | built from colatitude `RADIANS (90.0 - dLatitude)`, `dCLatX`, `dSLatX` | built from `dCLat`, `dSLat`, `dCLon`, `dSLon` only; every cell different (4.4) |
| Cyl forward row | `[dOI·c, dOI·s, 0, r·s; 0, 0, −1, y; −dOI·s, dOI·c, 0, r·c]` | `[−dOI·s, 0, dOI·c, r·c; dOI·c, 0, dOI·s, r·s; 0, 1, 0, height]` (4.3) |
| Cyl parameter name | `dY` | `dHeight` (the subsurface `dB`) |
| Negative radius | `diag (dOI, dOI, 1)`: local X and Y negated | `diag (dOI, 1, dOI)`: local X and Z negated |
| `Rotate` | single-table self-referential UPDATE, not a matrix product under MySQL | reads the row into locals `l00 … l33` first; true product (3.3) |
| `Mult` | relied on unspecified multi-table assignment order | reads R into locals `r00 … r33` first (3.1) |
| `Geo` OUT parameter | shadowed by a local `nResult` | no local; `SET nResult = 0`, then Inverse sets it |
| `bCoord` wire codes | reversed: 3 Nul, 2 Car, 1 Cyl, 0 Geo (literals) | 0 Nul, 1 Car, 2 Cyl, 3 Geo, tested through the constants (2.3) |
| `Relative` d22/d23 swap | present | still present (10 item 1) |
| `Translate`, `Scale` | self-referential, harmless | unchanged (10 item 2) |
| Quaternion and scale extraction | as section 5 | unchanged |
| Existing data | — | `Version/003-Convert_to_Z_up.sql` converts stored matrices, subsurfaces and transforms once (`terrestrial.md` section 1.6) |

---------------------------------------------------------------------------------------------------------------

## 12. Not determinable from the sources

1. **The exact bits of `SIN` and `COS`.** MySQL calls the C library of the host it runs on. The SQL fixes the
   argument (`RADIANS (deg)` as in 2.4 rule 4) but not the library, and libm implementations are not all correctly
   rounded. To match a particular deployment to the last bit one must use that deployment's libm, or establish
   that it is correctly rounded for the arguments in play. A port that uses correctly rounded `sin` / `cos` matches
   any correctly rounded server; nothing more can be promised from the text.
2. **`RADIANS` as a single multiplication** (2.4 rule 4) and the **absence of FMA** (rule 1) are properties of the
   MySQL server, not of these files. Both are marked inferred.
3. **What `Relative` should produce for scaled or non-rotation matrices** (section 9 item 1; the documentation
   does not settle it, section D.1).
4. **Behaviour on NULL / singular input** (section 7): the text only yields an aborted call.

---------------------------------------------------------------------------------------------------------------

## D. Against the vendor's documentation

Read for this section: `MSF_Map_Db/Docs` at the same commit. Short names: `Obj` = `RMTObject.md`, `Call` =
`RMTObject-Call.md`, `Set` = `RMTObject-Set.md`, `Get` = `RMTObject-Get.md`, `Core` = `Core-Concepts.md`,
`Schema` = `Database-Schema.md`, `Gloss` = `Glossary.md`, each followed by the line number. Quotations are
verbatim. The Docs describe version-003 and are the vendor's statement of intent. They give conventions and
behaviour in words; they contain **no formula** for any matrix cell, for the quaternion extraction or for the
inverse, so cell-level arithmetic can only be checked against the stated conventions, not against stated
equations.

### D.1 The "Plainly broken" and open items of this file

| item | what the Docs say | effect |
|---|---|---|
| 10.1 `Relative` exchanges `d22` and `d23` | Call:1612-1614 "1. If the parent is a terrestrial object, multiplies the object's matrix by the parent's inverse matrix 2. Otherwise, uses the object's matrix directly 3. Extracts translation from the matrix (column 3)"; Schema:177 "The translation is in `d03`, `d13`, `d23`."; Call:1778-1781 the layout with `d22` = `Zz` and `d23` = `Tz` | **Settled.** "Uses the object's matrix directly" is a plain copy; the Z translation is `d23`, and `d22` is the Z basis vector's z component. Intended: `D[r][c] = M[r][c]` for all sixteen cells, then 5.2-5.5; in particular `dTZ = M.d23`, `dTrace = M.d00 + M.d11 + M.d22`, `dSZ = SQRT ((M.d02 * M.d02) + (M.d12 * M.d12) + (M.d22 * M.d22))` |
| 10.2 `Translate` / `Scale` self-reference | Call:1395 "Applies a translation to an existing matrix."; Call:1504 "Creates a diagonal scale matrix and multiplies it with the existing matrix." | **Settled** as a true product; literal and intended already agree in value |
| 9.1 quaternion taken from an unnormalised matrix | Call:1615-1616 "4. Extracts rotation as a quaternion from the rotation portion of the matrix 5. Extracts scale from the column magnitudes"; Call:1785 "**X, Y, Z columns**: Rotation/scale (basis vectors)" | Scale = column norms: **settled**, equal to the code. Rotation: "the rotation portion" is not defined further. Read strictly (the rotation with the scale removed) the code deviates whenever the scale is not 1; read loosely (the upper-left 3x3 block) the code matches. **Open**; the strict formula is given in D.2 row `Relative` |
| 9.2 Car / Cyl / Geo ignore the parent | Core:113-115 "`bnMatrix = N`: object N's frame to the frame of its terrestrial tree's root"; Core:105-106 "### Cartesian (Car) A plain offset (x, y, z) in the frame of the terrestrial tree's root."; against Obj:48 "Cartesian \| 1 \| X, Y, Z \| In the parent's frame" and Obj:49 / Gloss:31 "Around the parent's +Z axis" | The Docs contradict themselves. The code matches Core:106 and Core:114 (root frame). **Settled for Car** by the explicit sentence Core:106; for Cyl the only frame statements are "the parent's +Z axis" (Obj:49, Gloss:31) and "the cylinder's Z axis" (Core:101), so the frame of a cylindrical placement under a non-root parent stays **open** — see D.3 |
| 9.4 inverse status ignored; singular matrix | Call:1572-1575 "1. Reads the forward matrix (positive index) 2. Calculates its inverse 3. Stores the inverse matrix (negative index)" | Nothing about a singular matrix. **Open** |
| 9.6 descendants not refreshed on a move | Set:126 "Updates position, rotation, and scale. This also updates the transformation matrices." | Says the object's matrices are updated; silent on descendants. **Open** |
| 12.1 bits of `SIN` / `COS`; 12.2 `RADIANS`, FMA | Call:1255 "Converts lat/lon to radians" | Nothing on how. **Open** |
| 12.4 NULL / singular input | Nothing | **Open** |

### D.2 The stated mathematics, and each procedure against it

What the Docs state:

| topic | statement |
|---|---|
| handedness, up axis, units | Core:80 "All positions, rotations, scales and bounds are right-handed and Z-up"; Gloss:199 "The map's frame convention: right-handed, metres, +Z up. On a surface, +X is east and +Y north." |
| local frame | Core:82 "In an object's local frame, +X is east, +Y is north and +Z is up."; Obj:7 the same |
| root (planet) frame | Core:83 "At the root of a terrestrial tree (a planet), +Z is the spin axis through the north pole, +X points to latitude 0, longitude 0, and +Y to latitude 0, longitude 90 E." |
| quaternion order | Core:84 "Rotations are quaternions `(x, y, z, w)`."; Gloss:165 "(X, Y, Z, W)" |
| angles | degrees: Call:1228-1229 "Latitude in degrees", "Longitude in degrees"; Call:1273 "Angle around the axis in degrees"; Core:94 "east positive" |
| matrix cells | Schema:168-177 "Matrix elements, row-major … The translation is in `d03`, `d13`, `d23`."; Call:1775-1787 "The matrix layout follows standard 3D graphics conventions: \| d00 d01 d02 d03 \| = \| Xx Yx Zx Tx \| …; **X, Y, Z columns**: Rotation/scale (basis vectors); **T column**: Translation; **Bottom row**: Always [0, 0, 0, 1] for affine transforms" |
| forward and inverse | Obj:58-59 "**Forward matrix** (positive index): Converts local -> world coordinates"; "**Inverse matrix** (negative index): Converts world -> local coordinates"; Core:113-115 "`bnMatrix = N`: object N's frame to the frame of its terrestrial tree's root - `bnMatrix = -N`: the inverse"; Schema:167 |
| relative transform | Core:117 "An object's stored transform (relative to its parent) is derived from these: `call_RMTMatrix_Relative` multiplies the parent's inverse by the object's matrix."; Call:1612-1617 (quoted in D.1) |
| bound box | Core:85 "the box reaches from -X/2 to +X/2, -Y/2 to +Y/2, and 0 to Z" |

Each procedure:

| procedure | Docs | code against it |
|---|---|---|
| `call_RMTMatrix_Geo` | Call:1255-1260 "1. Converts lat/lon to radians 2. Calculates the position on the sphere 3. Builds a rotation whose local axes are +X east, +Y north and +Z up, away from the centre (the planet's +Z is the north pole; latitude 0, longitude 0 lies on +X) 4. Stores the forward matrix … 5. Calculates and stores the inverse … 6. Records the coordinate parameters in `RMTSubsurface`"; Core:91-97 | **Matches.** Columns of 4.4: X = (−sin lon, cos lon, 0) is east; Y = (−sin lat·cos lon, −sin lat·sin lon, cos lat) is north; Z = (cos lat·cos lon, cos lat·sin lon, sin lat) is up; origin `r·Z`; lat 0 / lon 0 gives +X, lon 90 E gives +Y; X × Y = Z (right-handed). The subsurface row is written first rather than last (unobservable). A negative radius (inside placement) is not in the Docs for Geo |
| `call_RMTMatrix_Cyl` | Call:1273-1275 "Angle around the axis in degrees; 0 lies on +X, 90 on +Y", "Height along the axis (+Z)", "Distance from the axis; negative faces the axis"; Core:99-103; `M/call_RMTMatrix_Cyl.sql:38` "local: +X along theta, +Y along the axis, +Z away from the axis" | **Matches**: origin `(r·cos θ, r·sin θ, height)`; negative radius turns local +Z toward the axis. The Docs give no local-axis convention for Cyl beyond the general Core:82 (east / north / up), with which the code's (along θ, along the axis, outward) is consistent when θ is read as longitude |
| `call_RMTMatrix_Car` | Core:105-106 "A plain offset (x, y, z) in the frame of the terrestrial tree's root." | **Matches** (identity rotation, translation `(x, y, z)`, no parent product). Contradicts Obj:48 "In the parent's frame" (D.3) |
| `call_RMTMatrix_Nul` | Call:1385-1389 "1. Creates a `RMTSubsurface` record with coordinate type `NUL` (0) 2. Creates an identity matrix in `RMTMatrix` 3. If parent is a terrestrial object, multiplies by parent's matrix 4. Applies translation, rotation, and scale transformations 5. Creates the inverse matrix (negative index)"; Core:108-109 "The object's own transform (position, rotation, scale) relative to its parent." | **Matches**, step for step and in the order translate, rotate, scale: `M = P · T · R · S` |
| `call_RMTMatrix_Mult` | Call:1510 "storing the result in the right matrix"; Call:1539 "Performs standard 4x4 matrix multiplication: `R = L x R`" | **Matches** |
| `call_RMTMatrix_Translate` | Call:1395 "Applies a translation to an existing matrix." | **Matches** (post-multiplication `L · T`; the side is not stated in the Docs but is fixed by the Nul order above and the column-vector layout) |
| `call_RMTMatrix_Rotate` | Call:1465 "Converts the quaternion to a 3x3 rotation matrix and multiplies it with the existing matrix using standard matrix multiplication." | **Matches**: the cells of 3.3 are the standard right-handed rotation matrix of a unit quaternion `(x, y, z, w)` for column vectors, and the product is a true product. The Docs do not say the quaternion is normalised first; the code does not normalise |
| `call_RMTMatrix_Scale` | Call:1504 "Creates a diagonal scale matrix and multiplies it with the existing matrix." | **Matches** |
| `call_RMTMatrix_Inverse` | Call:1572-1575 | **Matches** (general 4x4 inverse; 3.5) |
| `call_RMTMatrix_Relative` | Core:117; Call:1612-1617 | Parent branch: **matches** (`D = P⁻¹ · M`, parent's inverse on the left, translation from column 3, scale from column magnitudes). No-parent branch: **deviates** — `d22` / `d23` exchanged; intended formula in D.1. Rotation: the code feeds the raw 3x3 block of D to the standard trace method; under the strict reading of "the rotation portion" the intended computation is: `dSX, dSY, dSZ` as in 5.4, then `r[i][0] = D[i][0] / dSX`, `r[i][1] = D[i][1] / dSY`, `r[i][2] = D[i][2] / dSZ` for i = 0..2, then 5.3 applied to `r` instead of `D`. That formula is mine, derived from the Docs' wording; the Docs do not write it and the SQL Server text does not do it, so the literal code stands unless the coordinator decides otherwise |

Conventions the Docs leave unstated and the code fixes: the multiplication side of Translate / Rotate / Scale
(post), the quaternion-to-matrix cells (3.3), the trace method and its branch order (5.3), the quaternion sign
(not canonicalised), `RADIANS` as one multiplication, and the association of every sum and product. Section 2.4
and sections 3-5 remain the only source for those.

### D.3 Where the Docs and the code disagree

| # | Docs | code |
|---|---|---|
| 1 | Call:1613 "Otherwise, uses the object's matrix directly"; Schema:177 | `M/call_RMTMatrix_Relative.sql:92-95` copies with `d22` and `d23` exchanged |
| 2 | Obj:48 "Cartesian … In the parent's frame" | `M/call_RMTMatrix_Car.sql:50-53`: root frame, no parent product. Core:106 agrees with the code |
| 3 | Obj:49, Gloss:31 "Cylindrical … Around the parent's +Z axis; angle 0 lies on +X" | `M/call_RMTMatrix_Cyl.sql:84-87`: around the root frame's +Z axis, no parent product. Core:114 (the matrix maps to the root frame) agrees with the code; no sentence as explicit as Core:106 exists for Cyl. Under a parent other than the root the two readings give different matrices. Intended formula under the Obj:49 reading: `M = P · C`, with `C` the matrix of 4.3 and `P` the parent's forward matrix. That reading would also have to apply to Car, where Core:106 excludes it, so I take the root frame as intended for both and flag it |
| 4 | Call:1615 "from the rotation portion of the matrix" | 5.3 uses the unnormalised 3x3 block (D.1) |
| 5 | MySQL examples: `call_RMTMatrix_Geo(101, 40.7128, -74.0060, 6371000)` (Call:1247), `call_RMTMatrix_Cyl(101, 45, 100, 500)` (Call:1292), `call_RMTMatrix_Car(101, 1000, -500, 0)` (Call:1327), `call_RMTMatrix_Nul(72, 100, 101, …)` with 13 values (Call:1373-1378) | each has a trailing `OUT nResult INT` (4.1-4.4) |
| 6 | Parameter names `@twRMTObjectIx` for Translate (Call:1401) and Inverse (Call:1553) | `bnMatrix_L` (`M/call_RMTMatrix_Translate.sql:27`), `bnMatrix` (`M/call_RMTMatrix_Inverse.sql:27`); positions agree |
| 7 | Call:1257-1260 order: matrix, inverse, then "Records the coordinate parameters in `RMTSubsurface`" | subsurface row first (`M/call_RMTMatrix_Geo.sql:72-74`); unobservable |
| 8 | Call:1619 "This procedure is used when reparenting objects to recalculate their local transform relative to a new parent." | in the terrestrial scope it is called on every open and every transform (6.1); no terrestrial reparent procedure exists |
| 9 | Core:93 "Latitude: -90 to +90 degrees" | the builder accepts any latitude; the validator ±180 (`terrestrial.md` 6.10, D.2) |

### D.4 Specified but not implemented; implemented but not mentioned

* Not implemented: nothing in the matrix procedures. (The parent-frame reading of D.3 items 2-3 is the only
  candidate.)
* Not mentioned: negative radius for Geo; the identity inverse left behind by a singular matrix; that Nul under a
  non-terrestrial parent takes no parent product (Call:1387 says only "If parent is a terrestrial object,
  multiplies by parent's matrix", which is what the code does); that the as-sent `Transform_*` values are
  overwritten by `Relative` after the event text was made; the scratch index 999999999 outside
  `get_RMTObject_Compute` (Get:94).

### D.5 What remains open after the Docs

1. Whether the quaternion should be taken from the scale-free rotation (D.1, D.2).
2. The frame of a cylindrical (and, against Core:106, Cartesian) placement under a non-root parent (D.3 items 2-3).
3. Singular matrices, NULL propagation, descendants after a move.
4. Last-bit behaviour of `SIN` / `COS` and the inferred MySQL arithmetic rules of 2.4.

---------------------------------------------------------------------------------------------------------------

## 13. File checklist — `MySQL/Procedures/RMTMatrix` (10 of 10) and tables

| file | section | covered |
|---|---|---|
| `call_RMTMatrix_Car.sql` | 4.2 | covered |
| `call_RMTMatrix_Cyl.sql` | 4.3 | covered |
| `call_RMTMatrix_Geo.sql` | 4.4 | covered |
| `call_RMTMatrix_Inverse.sql` | 3.5 | covered |
| `call_RMTMatrix_Mult.sql` | 3.1 | covered |
| `call_RMTMatrix_Nul.sql` | 4.1 | covered |
| `call_RMTMatrix_Relative.sql` | 5, 10 item 1 | covered |
| `call_RMTMatrix_Rotate.sql` | 3.3 | covered |
| `call_RMTMatrix_Scale.sql` | 3.4, 10 item 2 | covered |
| `call_RMTMatrix_Translate.sql` | 3.2, 10 item 2 | covered |
| `Tables/RMTMatrix.sql` (RMTSubsurface, RMTMatrix) | 1 | covered |

Functions touched by the matrix procedures: none of `MySQL/Functions/*.sql` is called from
`Procedures/RMTMatrix`. Built-ins only: `RADIANS`, `SIN`, `COS`, `SQRT`.
