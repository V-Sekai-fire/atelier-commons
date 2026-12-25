# The stock map, as measured

What the stock stored procedures answer when they run. The other files here were read from the source. This one
was measured on 2026-12-23: the model's script (`corpus/procedures_gold.txt`) was replayed, step by step, through
the stock procedures on a scratch MySQL server, and what came back was compared with the script. The server was
a tool for this one measurement. Nothing in the tree runs one, and the host never does.

## What was run

| Part | Version |
| --- | --- |
| Database text | `MetaversalCorp/MSF_Map_Db` at `8fd13614cf66a068da11f2593d7a855050b74df7`, the `MySQL` tree, built into one file as its `_Create/Create.sh` builds it |
| Handler tables | `MetaversalCorp/MSF_Map_Svc` at `315d1b0c91b29477ac640bae933dddad64f42273`: the procedure and the parameter list of each action were taken from `svc/Handlers/*.js` as they stand |
| Adapter | `@metaversalcorp/mvsql_mysql` 0.1.7, its own `Compose` and `Exec`, on the `mysql2` driver 3.x |
| Server | MySQL 8.0.44, x86-64 Linux, started with no settings file |
| Mode | `ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION`, the server's default, with `IGNORE_SPACE` added by the driver for its own session |
| Collation | `utf8mb4_0900_ai_ci` for the database, the server's default. The tables name `utf8mb4_unicode_ci` themselves |

The vendor states the version in one place: the requirements page of the install guide says "MySQL 8.0 or
later". No file of the database or of the service, and no page of the guide, sets or names an SQL mode. So the
mode is an assumption: the default of the version named. Every finding below holds under that mode. Where another
mode would change one, it says so.

Each step was sent as the stock service sends it: `CALL <procedure> (<address>, <persona>, <values>, @result);
SELECT @result AS result;`, the values bound by the driver. After each step the stock `etl_Events` was called
until it returned no more rows. A call that failed in the server answers `{"nResult":-1,"aResultSet":[]}`, as the
stock service answers it.

## The stock text does not install as it stands

`set_RMTObject_Campus_Open` (`Procedures/RMTObject/set_RMTObject_Campus_Open_Earth.sql`) is a syntax error at its
line 117. The stock installer stops at the first statement that fails. Everything the one file holds after that
statement is then missing: the rest of the terrestrial procedures from `set_RMTObject_Fabric_Close` on, every
celestial procedure, and every root procedure. For the measurement the install went on past the error, so all 446
other statements were in place. No service action reaches the procedure that fails.

## The two databases

The script was replayed twice.

* **As shipped.** The text as it stands, strings escaped as the stock adapter escapes them.
* **Repaired.** The same text with the changes below, each of which the model had already decided under a rule
  of `README.md`. A difference that is left on this database is the engine's own doing.

| Repair | Rule | Where it was decided |
| --- | --- | --- |
| A root's seed row has parent class 0 and index 0 | 2 | `root.md` 11.3 item 1 |
| A string is bound as sent, with the control characters the adapter removes taken out | 6 | `physical.md` 8 B2 |
| `set_RMRoot_Owner` tests `bError = 0`, and `call_Event_Push` succeeds with nothing to push | 1 | `root.md` 9 B1, B2 |
| `RMTOBJECT_CLOSE` in upper case | 1 | `root.md` 9 B3 |
| `call_RMTMatrix_Relative` reads `d22` and `d23` into their own places | 1 | `root.md` 9 B4 |
| `set_RMTObject_RMPObject_Close` counts physical children, and says `Failed to delete RMPObject` | 1 | `terrestrial.md` 14 items 6, 10 |
| Both searches: an `OUT nResult`, `bError` starting at 0, a signed exponent, the subtree, the result code | 1 | `search.md` 5 S1 to S4, S8 |
| The terrestrial search: parcels, the distance along the sphere, rows numbered from 0 | 1 | `search.md` 5 S5, S6, S9 |
| The terrestrial search does not find the object searched from | 2 | `terrestrial.md` D.1 item 4a |
| Both searches compare a name in the column's collation | 1 | below, "Newly found to be broken" |
| `Format_Double` writes a number next to the largest double with 17 digits at once | 1, 7 | below, "Newly found to be broken" |

## The result

Of the 447 steps the script had before the measurement:

| | Steps |
| --- | --- |
| Equal to the stock database as shipped | 371 |
| Different by a decided departure | 64 |
| Reach no stored procedure | 12 |

Nineteen of the 447 had the model wrong about the stock database, and were changed (below). They are counted
above as they stand now: 12 of them equal, 7 different by a departure decided before.

The 12 that reach no procedure are the 5 of `login`, the 2 of `logout`, the 3 of `info`, the 1 of `unsubscribe`
and the 1 `subscribe` to a class outside 70 to 73. The stock service answers each itself, or does not answer.

On the repaired database 431 of the 435 are equal. The four that are left (94, 97, 113, 246) hold the number
2.2250738585072014e-308, which the stock text writes with 16 digits (below).

The script has 25 steps more now, 472 in all. All 25 were held against the server. As shipped 20 are equal. The
other five are three searches, which the text as shipped cannot run, one read of an object whose transform the
exchanged cells spoil, and the last read of the root, which shows its parent. On the repaired database all 25 are
equal.

## What was inferred and is now measured

Each was written in the other files as "inferred". Each holds.

| Claim | Steps | What the server does |
| --- | --- | --- |
| A terrestrial object with coordinates and a transform value of NULL answers -1 | 241, 296, 318, 412 | `Column 'Transform_Scale_dX' cannot be null` (and `Transform_Rotation_dW`) at the row. No index is used |
| A scale whose square is not finite answers -1 | 414 | `DOUBLE value is out of range in '(d00 * d00)'` |
| A search whose coordinate has a square that is not finite is refused before the object is looked for | 342 | `DOUBLE value is out of range in '(dX * dX)'`, in the procedure's own declarations |
| A coordinate of NULL leaves nowhere to measure from, and the search goes on | 341 | The height and every sent coordinate are NULL, the test `dHeight > 0` is not true, and each distance is the radius |
| A number too large for a single answers -1 | 140, 176 | `Out of range value for column 'Properties_fMass'` as the call is made |
| A colour past 2147483647 answers -1 | 142, 177 | `Out of range value for column 'nColor'`: the local `nColor INT` of `Format_Properties_C` |
| A colour that is exactly a half goes to the even whole number | 465, 466 | `ROUND` of a `FLOAT` gives 0, 2, 2, 4 for 0.5, 1.5, 2.5, 3.5 |
| `ABS` of the most negative period is an error | 459, 462, 463 | `BIGINT value is out of range in 'abs(...)'` |
| A name too long, a type past 255, a flag past 255 answer -1 | 73, 74, 157, 224, 349, 356, 373 | `Data too long for column`, `Out of range value for column`, as the call is made |
| An update that sets a value the row already has succeeds | none: asked apart from the script | A name set twice to one text, and an owner set to the owner it has, each answer 0: the driver asks for matched rows, so `ROW_COUNT ()` is 1 |
| `RADIANS (x)` is one multiplication by 0.017453292519943295 | the steps with an angle | Equal in every bit for each whole degree from -360 to 360 and for the script's angles |
| `SIN`, `COS` and `ASIN` give the doubles of the model's 13 rows | 304, 309, 310, 319, 397 to 403, 454, 457 | Equal in every bit, alone and through `RADIANS` |
| Search rows are numbered from 1 by the stock text | 329, 331, 332, 341 | `AUTO_INCREMENT` starts at 1. The stock service passes the rows on as they are and reads no `nOrder` |

### How a double was read out exactly

A double was not trusted to a decimal text. For a value `v` the server was asked for `FLOOR (LOG2 (ABS (v)))`,
the exponent, and for `CAST (ABS (v) * POW (2, 52 - exponent) AS UNSIGNED)`, the significand. A product by a
power of two is exact, and a whole double below 2^53 casts to an integer exactly. The pair was checked (the
significand lies from 2^52 to 2^53) and put back together into the 64 bits. Two more readings agreed with it for
every value: an equality test inside the server against a 17-digit literal, and the text the driver was sent,
read as JavaScript reads it.

## Where the model was wrong, and what it does now

1. **An object that is above itself cannot be closed** (steps 81 to 88). `RMPObject:parent` may put an object
   under its own child (`physical.md` 8 U2). The stock procedures gather what is under an object with a recursive
   query that never asks whether it has been to a row before. On such a pair it does not end: the server stops
   it after 1000 rounds (`Recursive query aborted after 1001 iterations`) and the call fails. The model had the
   pair closed. Now the close answers -1 and nothing changes, through a physical object, a terrestrial object or
   the root. The pair stays for good. With `bDeleteAll` of 0 the answer is still error 6, since each holds the
   other.
2. **A celestial open refused for its colour has used an index** (step 142, seen from step 277 on). The row is
   inserted before the event's text is made, and it is the text that fails. The insert is undone and the index
   it took is not given back: the next celestial object is 14, not 13. An open refused before the insert, by a
   validator or by the most negative period, uses none.
3. **A search from a place fails when one object it would measure to has no origin** (step 330). `ArcLength`
   divides by the length of the object's origin. In a `SELECT` a division by zero gives NULL. Here it runs inside
   an `INSERT ... SELECT`, and under a strict mode with `ERROR_FOR_DIVISION_BY_ZERO` that is the error
   `Division by 0`: the whole search answers -1, whichever objects it would have kept. The model had the distance
   NULL and the object sorted first, which is what a mode that is not strict would give. A search from nowhere
   measures nothing and is not touched.
4. **The most negative period** (steps 459 to 463, new). It is refused, with -1, by the spin, the orbit and the
   open, whenever there is an origin to hold to its size. With an origin of NULL it is a period like any other
   and the answer is the row `Spin_dttxOrigin is NULL`. It can only arrive as a string: the stock adapter writes
   the number -2^63 as JavaScript does, `-9223372036854776000`, which is out of range for any parameter, so a
   call that sends it as a number fails before the procedure starts. Under rule 8 (below) the model takes no
   string for a number, so this period now reaches none of its procedures. Steps 459, 462 and 463 are still
   answered -1, for the string and not for the period. Step 460, the one with an origin of NULL, is answered -1
   where the stock database gives the row.

5. **An object with another 1000 levels below it cannot be closed.** The query of item 1 is stopped after 1000
   rounds whether or not there is a cycle. The model had such a tree closed. Now the close answers -1 and nothing
   changes. Celestial, terrestrial and physical objects are gathered by one query each, so each class is counted from
   its own first level. No tree this deep was closed on the server: the count is that of its message in item 1, and
   the gate holds the model to the transcribed procedures with a limit of 3.

## Newly found to be broken

Each is a place where the stock text cannot do what it says it does. Under rule 1 the model does what was meant,
which it did already. They are listed so that the departure is a known one.

* **Neither search can compare a name.** A procedure's `VARCHAR` parameter takes the database's collation,
  `utf8mb4_0900_ai_ci` on this version, and the name columns are `utf8mb4_unicode_ci`. `LIKE` refuses the pair:
  `Illegal mix of collations`. This is beyond the faults of `search.md` section 5: with all of those repaired the
  search still answers -1 for every text that is not empty. Meant: the column's collation.
* **`Format_Double` cannot write the largest double.** It tries 15 digits first and reads its own text back
  (`sResult + 0 <> d`). For 1.7976931348623157e+308 the 15-digit text is past the range of a double, and inside
  an insert that is the error `Truncated incorrect DOUBLE value`. A bound, a scale or a position that large makes
  its action answer -1 (step 93). Its own comment gives what was meant: "the fewest significant digits (15 to 17)
  that read back as exactly d".
* **The least normal double is written with 16 digits.** `CAST (2.2250738585072014e-308 AS CHAR)` gives
  `2.225073858507201e-308`, and `Format_Digits` works from that text, so the number sent reads back as another
  double. This is the engine's own writer, and no repair of the stock text reaches it. Under rule 7 the model
  writes the digits that read back.
* **A refusal by the server leaves the connection as it was.** After the cycle of item 1 above, the connection
  still held the procedure's temporary table `Error`, and every later call on it failed with `Table 'Error'
  already exists`. The stock pool has ten connections, so a share of all later requests would fail until the pool
  drops that one (`service.md` 8 V10, now measured). For the replay such a connection was ended and replaced.

## Measured, and not modelled

* **A search's recursive queries stop at 1000 rounds too.** They go up from an object to what is above it. A search
  that meets an object under 1000 others of its class fails in the stock database. The model and the map answer it.
* **A whole number with a fraction rounds a half away from zero** (2.5 is 3, -0.5 is -1), as the model has it.
* **`ASIN` of more than 1 and `SQRT` of a negative** are NULL, with no error.

## Measured, and departed from by rule 8

Rule 8 of `README.md` was decided after the measurement: a value has the type JavaScript's `typeof` gives it,
and nothing is converted. The stock database converts, as measured here. Each of these was listed above as not
modelled, and is now a decided departure. The model answers every one of them `{"nResult":-1,"aResultSet":[]}`,
which is what it already answered a string that writes no number, a boolean, an array and an object: a call that
is never made.

* **A string for a whole-number parameter** is converted by the server. It may have spaces at either end
  (`" 2"`, `"2 "` are 2), a fraction (`"2.5"` is 3) or an exponent (`"1e0"` is 1); `"0x2"` and the empty string
  are refused. The model takes no string for a number, whatever it writes.
* **A string of digits past 2^53** is held exactly by the server (`"9223372036854775807"` is accepted). The
  model refuses it as it refuses any string. A whole number past 2^53 can now be sent only as a JSON number,
  which a client and the model both read as a double.
* **A number sent where a name is wanted** arrives as the server writes a double: 1e21 is the name `1e21`. The
  model takes no number for a name or for a resource's name or reference.

Four steps of the script sent a string for a number and were answered as the stock database answers them.
They now differ from it by this departure:

| Step | Sent | The stock database | The model now |
| --- | --- | --- | --- |
| 46 | `subscribe` with the class `"70"` | The root's read, as `recover` | `{"nResult":-1}` |
| 84 | `RMPObject:update` with the index `"7"` | Object 7's read | -1 |
| 323 | `subscribe` with the class `"72"` | Object 6's read, as `recover` | `{"nResult":-1}` |
| 460 | `RMCObject:spin` with the period `"-9223372036854775808"` and an origin of NULL | The row `Spin_dttxOrigin is NULL` | -1 |

The class of a `subscribe` is the stock service's to read and not the database's (`service.md` 3.2): it uses
the value as a key, which takes the text of a number for the number. The counts under "The result" are as they
stood before rule 8 and were not taken again.

The script has 70 steps more for this rule, 542 in all. None of the 70 was replayed on the server. They send a
string that writes a number, one with a space before it, the empty string, a boolean, an array and an object
where a number is wanted, and a number, a boolean and an array where a string is wanted, to an action of each
class and to `subscribe` and `login`. Then a null and a missing member, which are answered as they were before,
and a read of each object, which shows that nothing changed.
