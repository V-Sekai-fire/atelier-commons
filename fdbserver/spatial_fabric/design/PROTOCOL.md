# ABI and wire (v1)

There are five contracts. Each lists exactly what's valid. Anything unlisted is invalid: the receiver refuses
it, closes the session, or fails the action.

- The packets run between a client and the host. They're Socket.IO, and the stock clients fix them.
- The carriers deliver a packet. There are two: WebSocket and WebTransport datagrams.
- The actions are what a client asks for. The stock service fixes their names, parameters, and answers.
- The guest ABI runs between the map guest and its host.
- The keys are what the cluster holds.

For why each is the way it is, see [CORE.md](CORE.md).

## Packets

The packets are Engine.IO protocol 4 and Socket.IO protocol 5 (what Socket.IO v4 speaks), on the namespace `/`
only. A packet is text: one Engine.IO type character, then the data.

| Packet                       | From   | Meaning                                                       |
| ---------------------------- | ------ | ------------------------------------------------------------- |
| `0{"sid":…,"pingInterval":…}` | Host   | Open. Carries the ping times and the largest packet.          |
| `40`                         | Client | Connect.                                                      |
| `40{"sid":…}`                | Host   | Connected.                                                    |
| `42<id>["<action>",<data>]`  | Client | A request. `<id>` is the acknowledgement id.                  |
| `43<id>[<result>]`           | Host   | Its answer.                                                   |
| `42["refresh",<event>]`      | Host   | A change to the map. Every session gets every one.            |
| `42["recover",<state>]`      | Host   | An object's state, after `subscribe`.                         |
| `2` and `3`                  | Both   | Ping and pong. The host pings; a client that pings is answered. |
| `44<namespace>,{"message":…}` | Host   | Another namespace was asked for. It isn't served.             |

- The event name is the action, such as `RMPObject:name`. There's no envelope.
- `<data>` is a flat JSON object, or a string holding the JSON of one. A member is a finite number, a string,
  or null, and is of the type JSON gives it: nothing is converted (see "Parameters").
- `<result>` is `{"nResult":…,"aResultSet":[…]}`. `nResult` is 0 for success. A record set is an array of rows.
- `<state>` is the result an object's `…:update` gives.
- Binary packets (types 5 and 6) are refused.

A session runs an acknowledgement id once. A repeat while the action runs is ignored. A repeat afterwards gets
the same answer again, from a table of the last 64 answers, and runs nothing. A client must not reuse an id for
a different request.

## Carriers

### WebSocket

- The client sends `GET /socket.io/?EIO=4&transport=websocket` with an RFC 6455 upgrade.
- One packet is one text message.
- The host refuses any other path, any other transport, and a request with no upgrade. HTTP long-polling isn't
  served: every stock client sets `transports: ['websocket']`.
- A client's frames are masked and the host's aren't. A frame that breaks that closes the connection.

### WebTransport datagrams

- The client opens an HTTP/3 extended CONNECT to `/map`. No stream is opened after that.
- One packet is one datagram message. There's no second message format.
- A datagram is at most 1200 bytes, so a packet is cut into fragments. Each has a six-byte big-endian header:

| Bytes | Field          | Meaning                                         |
| ----- | -------------- | ----------------------------------------------- |
| 0–1   | Message number | One for each packet, counted by the sender. It wraps. |
| 2–3   | Fragment index | 0 to count − 1                                  |
| 4–5   | Fragment count | The same in every fragment of the message       |

Nothing is sent again at this level. This is what loss costs, and who pays:

| What's lost             | What happens                                                                                       |
| ----------------------- | -------------------------------------------------------------------------------------------------- |
| A fragment              | The message is dropped whole 5 s after its last new fragment. A datagram that arrives twice delivers nothing twice. |
| A request or its answer | The client sends the request again under the same id. The answer kept in the cluster with what the request wrote is given again. A repeated answer goes out under the message number it first had, so fragments of the two sendings complete one message. |
| The connection          | QUIC gives up when it loses too much. The client connects again and sends `40`. The session is the same one, and requests not yet answered are asked again under their ids. |
| The open packet         | The client sends `40` anyway, and again until it sees `40{"sid":…}`. Every `40` brings the open packet again. |
| A `refresh`             | It isn't sent again. The client re-reads the object when it sees a gap, and when it's been idle.   |
| Order                   | Nothing in a session depends on order between messages. A client orders an object's events by `twEventIz`. |
| The peer                | The host sends its ping again every second until it hears anything from the client. If it hears nothing for the ping timeout, the session closes. |

`pControl.twEventIz` counts an object's events, so a client that follows an object sees a gap when one is
missing. A lost last event leaves no gap to see. So a follower also re-reads what it follows after it's heard
nothing for a while. Both use the stock read, `…:update`, and add nothing to an answer or an event.

## Actions

The stock service fixes the actions: 56, with `login` and `logout` beside them. The map serves all 58. They
follow the `version-003` branch of the stock database and service as `design/stock/` reads it, and the Lean
model (`lean/MapProcedures.lean`) is the reference for every answer.

| Action                      | Parameters                                                        | Success                                        |
| --------------------------- | ----------------------------------------------------------------- | ---------------------------------------------- |
| `login`                     | `acToken64U_RP1`                                                  | `{"nResult":0,"sSessionToken":…}`; answered by the host, not the guest |
| `logout`                    | None                                                              | `{"nResult":0}`                                |
| `subscribe`                 | `wClass_Object`, `twObjectIx`                                     | A `recover` event, then no record sets         |
| `unsubscribe`               | `wClass_Object`, `twObjectIx`                                     | No record sets                                 |
| `RMRoot:update`             | `twRMRootIx`                                                      | Four record sets: the root, then its celestial, terrestrial, and physical children |
| `RMRoot:rmcobject_open`     | `twRMRootIx`, then the 30 values of a new celestial object        | `[[{"twRMCObjectIx":N}]]`                      |
| `RMRoot:rmcobject_close`    | `twRMRootIx`, `twRMCObjectIx_Close`, `bDeleteAll`                 | No record sets                                 |
| `RMRoot:rmtobject_open`     | `twRMRootIx`, then the 29 values of a new terrestrial object      | `[[{"twRMTObjectIx":N}]]`                      |
| `RMRoot:rmtobject_close`    | `twRMRootIx`, `twRMTObjectIx_Close`, `bDeleteAll`                 | No record sets                                 |
| `RMRoot:name`               | `twRMRootIx`, `Name_wsRMRootId`                                   | No record sets                                 |
| `RMRoot:owner`              | `twRMRootIx`, `Owner_twRPersonaIx`                                | No record sets, and no event                   |
| `RMRoot:rmpobject_open`     | `twRMRootIx`, then the 22 values of a new object                  | `[[{"twRMPObjectIx":N}]]`                      |
| `RMRoot:rmpobject_close`    | `twRMRootIx`, `twRMPObjectIx_Close`, `bDeleteAll`                 | No record sets                                 |
| `RMPObject:update`          | `twRMPObjectIx`                                                   | Two record sets: the object, then its physical children |
| `RMPObject:info`            | Anything                                                          | Never: the answer is `{"nResult":-2}`          |
| `RMPObject:name`            | `twRMPObjectIx`, `Name_wsRMPObjectId`                             | No record sets                                 |
| `RMPObject:type`            | `twRMPObjectIx`, `Type_bType`, `_bSubtype`, `_bFiction`, `_bMovable` | No record sets                              |
| `RMPObject:owner`           | `twRMPObjectIx`, `Owner_twRPersonaIx`                             | No record sets, and no event                   |
| `RMPObject:resource`        | `twRMPObjectIx`, `Resource_qwResource`, `_sName`, `_sReference`   | No record sets                                 |
| `RMPObject:transform`       | `twRMPObjectIx`, `Transform_Position_dX` to `Transform_Scale_dZ`  | No record sets                                 |
| `RMPObject:bound`           | `twRMPObjectIx`, `Bound_dX`, `Bound_dY`, `Bound_dZ`               | No record sets                                 |
| `RMPObject:rmpobject_open`  | `twRMPObjectIx`, then the 22 values of a new object               | `[[{"twRMPObjectIx":N}]]`                      |
| `RMPObject:rmpobject_close` | `twRMPObjectIx`, `twRMPObjectIx_Close`, `bDeleteAll`              | No record sets                                 |
| `RMPObject:parent`          | `twRMPObjectIx`, `wClass`, `twObjectIx`                           | No record sets                                 |
| `RMCObject:update`          | `twRMCObjectIx`                                                   | Two record sets: the object, then its children |
| `RMCObject:search`          | `twRMCObjectIx`, `dX`, `dY`, `dZ`, `sText`                        | Two record sets: the objects found, then the objects above them |
| `RMCObject:info`            | Anything                                                          | Never: the answer is `{"nResult":-2}`          |
| `RMCObject:name`            | `twRMCObjectIx`, `Name_wsRMCObjectId`                             | No record sets                                 |
| `RMCObject:type`            | `twRMCObjectIx`, `Type_bType`, `_bSubtype`, `_bFiction`           | Never: a celestial object's type can't be changed |
| `RMCObject:owner`           | `twRMCObjectIx`, `Owner_twRPersonaIx`                             | No record sets, and no event                   |
| `RMCObject:resource`        | `twRMCObjectIx`, `Resource_qwResource`, `_sName`, `_sReference`   | No record sets                                 |
| `RMCObject:bound`           | `twRMCObjectIx`, `Bound_dX`, `Bound_dY`, `Bound_dZ`               | No record sets                                 |
| `RMCObject:properties`      | `twRMCObjectIx`, `Properties_fMass`, `_fGravity`, `_fColor`, `_fBrightness`, `_fReflectivity` | No record sets     |
| `RMCObject:rotation`        | `twRMCObjectIx`, `Transform_Rotation_dX` to `_dW`                 | No record sets                                 |
| `RMCObject:scale`           | `twRMCObjectIx`, `Transform_Scale_dX` to `_dZ`                    | No record sets                                 |
| `RMCObject:position`        | `twRMCObjectIx`, `Transform_Position_dX` to `_dZ`                 | No record sets                                 |
| `RMCObject:spin`            | `twRMCObjectIx`, `Spin_dttxPeriod`, `Spin_dttxOrigin`, `Transform_Position_dX` to `_dZ` | No record sets           |
| `RMCObject:orbit`           | `twRMCObjectIx`, `Orbit_dttxPeriod`, `Orbit_dttxOrigin`, `Orbit_dA`, `Orbit_dB`, `Orbit_Precession_dX` to `_dZ`, `Orbit_Axis_dX`, `Orbit_Axis_dY` | No record sets |
| `RMCObject:precession`      | `twRMCObjectIx`, `Precession_dX` to `_dZ`                         | No record sets                                 |
| `RMCObject:ring`            | `twRMCObjectIx`, `Ring_dInner`, `Ring_dOuter`                     | No record sets                                 |
| `RMCObject:rmcobject_open`  | `twRMCObjectIx`, then the 30 values of a new celestial object     | `[[{"twRMCObjectIx":N}]]`                      |
| `RMCObject:rmcobject_close` | `twRMCObjectIx`, `twRMCObjectIx_Close`, `bDeleteAll`              | No record sets                                 |
| `RMCObject:rmtobject_open`  | `twRMCObjectIx`, then the 29 values of a new terrestrial object   | `[[{"twRMTObjectIx":N}]]`                      |
| `RMCObject:rmtobject_close` | `twRMCObjectIx`, `twRMTObjectIx_Close`, `bDeleteAll`              | No record sets                                 |
| `RMTObject:update`          | `twRMTObjectIx`                                                   | Two record sets: the object, then its children |
| `RMTObject:search`          | `twRMTObjectIx`, `dX`, `dY`, `dZ`, `sText`                        | Two record sets: the objects found, then the objects above them |
| `RMTObject:info`            | Anything                                                          | Never: the answer is `{"nResult":-2}`          |
| `RMTObject:name`            | `twRMTObjectIx`, `Name_wsRMTObjectId`                             | No record sets                                 |
| `RMTObject:type`            | `twRMTObjectIx`, `Type_bType`, `_bSubtype`, `_bFiction`           | No record sets                                 |
| `RMTObject:owner`           | `twRMTObjectIx`, `Owner_twRPersonaIx`                             | No record sets, and no event                   |
| `RMTObject:resource`        | `twRMTObjectIx`, `Resource_qwResource`, `_sName`, `_sReference`   | No record sets                                 |
| `RMTObject:bound`           | `twRMTObjectIx`, `Bound_dX`, `Bound_dY`, `Bound_dZ`               | No record sets                                 |
| `RMTObject:properties`      | `twRMTObjectIx`, `Properties_bLockToGround`, `_bYouth`, `_bAdult`, `_bAvatar` | No record sets                     |
| `RMTObject:transform`       | `twRMTObjectIx`, `Transform_Position_dX` to `Transform_Scale_dZ`, `bCoord`, `dA`, `dB`, `dC` | No record sets      |
| `RMTObject:rmtobject_open`  | `twRMTObjectIx`, then the 29 values of a new terrestrial object   | `[[{"twRMTObjectIx":N}]]`                      |
| `RMTObject:rmtobject_close` | `twRMTObjectIx`, `twRMTObjectIx_Close`, `bDeleteAll`              | No record sets                                 |
| `RMTObject:rmpobject_open`  | `twRMTObjectIx`, then the 22 values of a new object               | `[[{"twRMPObjectIx":N}]]`                      |
| `RMTObject:rmpobject_close` | `twRMTObjectIx`, `twRMPObjectIx_Close`, `bDeleteAll`              | No record sets                                 |

The 22 values of a new physical object are its name, four of type, its owner, three of resource, ten of
transform, and three of bound, named as the setters name them. The 30 of a new celestial object are its name,
three of type, its owner, three of resource, ten of transform, `Orbit_Spin_dttxPeriod`, `_dttxOrigin`, `_dA` and
`_dB`, three of bound, and the five properties. The 29 of a new terrestrial object are `Name_wsRMTObjectId`,
three of type, its owner, three of resource, ten of transform, three of bound, `Properties_bLockToGround`,
`_bYouth`, `_bAdult` and `_bAvatar`, and `bCoord`, `dA`, `dB` and `dC`.

- `subscribe` runs the `update` of the class in `wClass_Object` (a number from 70 to 73) with
  `twObjectIx` as its index. When that read succeeds, its whole result is sent to the session as `recover`, and
  then the request is answered `{"nResult":0,"aResultSet":[]}`. When it fails, its answer is the request's. A
  class outside 70 to 73, and one that's no number (the text `"70"`, say), is answered `{"nResult":-1}`.
- `unsubscribe` is answered `{"nResult":0,"aResultSet":[]}` and changes nothing: every session is sent every event.
- A close deletes the object and everything under it: under a celestial object its celestial objects, the
  terrestrial objects of its surfaces, and the physical objects of their parcels; under a terrestrial object its
  terrestrial objects and the physical objects of any of them. With `bDeleteAll` 0, an object that has children
  is refused. Nothing holds the closed object to be a child of the object the action names, or to be another
  object than it, and the event is on the object named.
- `RMPObject:parent` moves an object under a root, a physical object, or a terrestrial object that is a parcel.
  It queues a close on the old parent and then an open on the new one. Nothing refuses a move under the object
  itself or under its own descendant. An object moved so can't be closed afterwards: the close answers -1, as
  the stock database's does.
- `RMCObject:update` lists the terrestrial children of a surface (type 20) and the celestial children of
  anything else. `nChildren` counts both kinds, whatever the type.
- A celestial object's placement is one of five forms, and its type says which it may have. A ring (type 16,
  subtype 1) has two radii, set by `ring`. Any other body (type 10, 12, 14, 16 or 18) has a precession, set by
  `precession`. Anything else has a position, a spin with a position, or an orbit, set by `position`, `spin`
  and `orbit`. An open must send the one form its type allows.
- `RMCObject:search` finds the celestial objects under the one named whose name starts with `sText` and whose
  type is above that object's and at most 18. It gives at most ten, by rising type and then by name, and then
  the celestial objects above each. In `sText`, `%` stands for any run of characters, `_` for any one, and a
  backslash takes the character after it as itself. Letters from A to Z match in either case. No login is needed.
- A terrestrial object is made under a root, under a celestial object that's a surface, or under a terrestrial
  object whose type it doesn't rank above. `RMTObject:type` holds a new type to the object's own parent the same
  way, and doesn't look at what's under the object.
- A terrestrial object keeps a matrix that takes its own frame to the frame of the top terrestrial object, and
  the inverse of it. An open and `RMTObject:transform` build both from `bCoord`:

  | `bCoord` | The object is placed by                                                                      |
  | -------- | -------------------------------------------------------------------------------------------- |
  | 0        | Its transform, in its parent's frame: the parent's matrix, then a translation, a rotation, and a scale |
  | 1        | `dA`, `dB`, `dC` as a position                                                                |
  | 2        | A cylinder about the Z axis: `dA` an angle in degrees, `dB` a height along the axis, `dC` a radius |
  | 3        | A sphere whose north pole is on the Z axis: `dA` a latitude and `dB` a longitude in degrees, `dC` a radius |

  Three coordinates of any kind are a place in the frame of the top terrestrial object, whatever the parent.
  An angle is from −180 to 180, the latitude too. A radius isn't 0, and a negative one faces inward.
- The row keeps the transform read back from the matrix, which under a terrestrial parent is first multiplied
  by that parent's inverse. It isn't in general the one sent: a negative scale comes back positive. What's
  under an object doesn't move when the object is placed anew.
- `RMTObject:update` lists the physical children of a parcel (type 11) and the terrestrial children of anything
  else. `nChildren` counts both kinds, whatever the type.
- `RMTObject:search` finds the terrestrial objects under the one named whose name starts with `sText` and
  whose type is above that object's and at most 9, or 11. Each has a distance: along a sphere of radius
  6371000, from `dX`, `dY`, `dZ` put on it to the origin of the object's matrix put on it. With three zeros,
  or one that's null, every distance is the radius itself. An object whose matrix has no origin to put on the
  sphere can't be measured to: a search from a place that would measure to one answers -1, as the stock
  database's does under its default mode. The search gives at most ten, by rising factor times distance, then
  by name; and then the terrestrial objects above each. `sText` is read as `RMCObject:search`
  reads it, and no login is needed.
- A name that's no stock action is answered `{"nResult":-1}`, with no `aResultSet`.

### Parameters

A member's type is the one JavaScript's `typeof` gives it once `JSON.parse` has read it. Nothing is converted:
a string is never read as a number, whatever it writes, and a number is never written out as a text.

| The parameter is | A number is                                        | A string is                          |
| ---------------- | -------------------------------------------------- | ------------------------------------ |
| An integer       | Rounded, a half going away from zero               | Refused                              |
| A double         | Taken                                              | Refused                              |
| A single         | Rounded to the nearest single                      | Refused                              |
| A text           | Refused                                            | Taken, when it fits the column       |

- A null is a null, and the procedure's own check names it.
- A boolean, an array and an object are refused for every parameter.
- An index is a 64-bit integer, `wClass` a 16-bit one, and a type or `bDeleteAll` a byte. A name is at most 48
  characters, a resource's name 48, its reference 128.
- The five properties of a celestial object are singles. An orbit's axis is given as two doubles and kept as
  two singles.
- A member that's missing, one that's refused in the table above (`"2.5"`, `" 2"` or `""` where a number is
  wanted, 5 where a name is), a number outside its integer or too large for a single, and a text too long for
  its column all give `{"nResult":-1,"aResultSet":[]}`: the call is never made. So do a colour above 2147483647 once the other values pass their checks, a transform
  value that's null when `bCoord` isn't 0, and arithmetic on a terrestrial object's matrix or a search's
  distance that isn't finite.

### Objects

An object row is `{"Object":"<text>"}`. The text is JSON:

```
{"ObjectHead":{"Parent":{"wClass":70,"twObjectIx":1},"Self":{"wClass":73,"twObjectIx":5},"twEventIz":0,"wFlags":32},"bType":1,"bSubtype":0,"bFiction":0,"bMovable":1,"wsName":"…","dp3Position":[…],"dq4Rotation":[…],"dd3Scale":[…],"dd3Bound":[…],"Resource":{"qwResource":0,"sName":"…","sReference":"…"},"nChildren":0}
```

- `wFlags` is 32 for the object that was asked for and 16 for a child listed under it.
- A root's text is its `ObjectHead` and `wsName`. A new map's root shows parent class 0, index 0.
- An object of subtype 255 is an attachment point. It has `"sAttachment":"<reference>"` where another has
  `Resource`.
- A resource name of the form `~<prefix>:<ten characters>` is stored as given and sent as
  `https://<prefix>-cdn.rp1.com/sector/<1>/<3>/<3>/<the ten>.json`, the ten characters cut one, three, and three.
- The owner is stored and never sent.

A celestial object's text has the same head, then `bType`, `bSubtype`, `bFiction`, `wsName`, its placement,
`dq4Rotation`, `dd3Scale`, `dd3Bound`, `Resource` or `sAttachment`, `fMass`, `fGravity`, its colour, and
`nChildren`.

| Placement              | Members                                                                                   |
| ---------------------- | ----------------------------------------------------------------------------------------- |
| An orbit               | `"Orbit":{"dttxPeriod":…,"dttxOrigin":…,"dA":…,"dB":…,"d3Precession":[…],"dv3Axis":[…]}`   |
| A spin                 | `"Spin":{"dttxPeriod":…,"dttxOrigin":…},"dp3Position":[…]`                                 |
| A ring                 | `"Ring":{"dInner":…,"dOuter":…}`                                                          |
| A body's precession    | `"dv3Precession":[…]`                                                                     |
| A position             | `"dp3Position":[…]`                                                                       |

- Every placement but an orbit is followed by `fBrightness` and `fReflectivity`, each only when it isn't
  negative.
- The third number of `dv3Axis` is the square root of one less the squares of the other two, and 0 where that's
  negative.
- A star (type 10) sends `"fTemperature":N`, its colour column as a whole number. Anything else sends
  `"rgbColor":"RRGGBB"`, six upper-case hexadecimal digits. A half rounds to the even number.
- A single is sent as the number a client reads from the stock database's text of it: its digits rounded to
  six, or to as many up to nine as it takes to read back as the same single. The single nearest 0.3 is sent as
  `0.3`. The two singles of an orbit's axis are sent as the doubles they widen to, `0.10000000149011612`.

A terrestrial object's text has the head, then `bType`, `bSubtype`, `bFiction`, `wsName`, `dp3Position`,
`dq4Rotation`, `dd3Scale`, `dd3Bound`, `Resource` or `sAttachment`, `bLockToGround`, `bYouth`, `bAdult`,
`bAvatar`, and `nChildren`.

A row of a search's answer isn't an object's text. It has ten columns: `ObjectHead_wClass_Parent`,
`ObjectHead_twParentIx`, `ObjectHead_wClass_Object`, `ObjectHead_twObjectIx`, `ObjectHead_wFlags` (the stored
32), `ObjectHead_twEventIz`, `Name_wsRMCObjectId` or `Name_wsRMTObjectId`, `Type_bType`, `Type_bSubtype`, and
`Type_bFiction`. An object found adds `dFactor`, two to the power of twice its type less seven, and
`dDistance`. An object above one adds `nAncestor`, 1 for the parent.

- A celestial search's `dDistance` is always −1.
- A terrestrial search's `dDistance` is the distance, or `null` where there's none. Its rows are numbered:
  an object found has `nOrder`, from 0, before `dFactor`, and an object above one has the `nOrder` of the
  object found, before `nAncestor`.

### Failures

| Answer                                                         | When                                                                 |
| -------------------------------------------------------------- | -------------------------------------------------------------------- |
| `{"nResult":-1,"aResultSet":[]}`                               | The request can't be made into a call, or the action couldn't be run. |
| `{"nResult":-(1+n),"aResultSet":[[{"dwError":…,"sError":…},…]]}` | `n` checks failed. Each is a row.                                    |
| `{"nResult":-1}`, `{"nResult":-2}`                             | The service answered by itself: an unknown action, a class `subscribe` doesn't have, `RMPObject:info`. |

| Code | Meaning                                                               |
| ---- | --------------------------------------------------------------------- |
| 1    | The persona is invalid: nobody is logged in, for a write.             |
| 2    | The index is zero or below.                                           |
| 3    | There's no such object.                                               |
| 4    | The persona has no right to write.                                    |
| 5    | A close names an index of zero or below.                              |
| 6    | A close with `bDeleteAll` 0 names an object that has children.        |
| 21   | A field failed its check. These accumulate.                           |
| 99   | A move names the parent the object already has, or one that can't be. `bCoord` isn't 0 to 3. |
| 100  | A stored row has a layout this map doesn't know. Reported alone, for a read or a write. The stock service has no such number. |
| −1   | A close names an object that isn't there.                             |

For a write, the first four are checked in that order and at most one is reported. Field checks then all run. A
read checks only the persona (below zero) and the index, and may report both. A search checks only that its
object is there, and reports number 1 when it isn't. An action that answers with errors has written nothing.

### Numbers

A number is a double. Everywhere it's written, in an object's text or an event, it's written as JavaScript
writes it: `150`, `0.5`, `1e+21`, `1e-7`. Minus zero is `0`.

### Events

```
{"sType":"NAME","pControl":{"Self":{"wClass":73,"twObjectIx":5},"Child":{"wClass":0,"twObjectIx":0},"wFlags":16,"twEventIz":3},"pObject":{"wsName":"…"},"pChild":{},"pChange":{}}
```

- `twEventIz` is the count of the object in `Self` before this event.
- A session is sent answers and events in one order, the order of the commits. An answer to an action that
  changed the map comes before that action's own events.

| `sType`           | On         | `wFlags` | Carries                                                            |
| ----------------- | ---------- | -------- | ------------------------------------------------------------------ |
| `NAME`            | The object | 16       | `pObject`: `wsName`                                                |
| `TYPE`            | The object | 16       | `pObject`: `bType`, `bSubtype`, `bFiction`, and of a physical object `bMovable` |
| `RESOURCE`        | The object | 16       | `pObject`: `Resource`, or `sAttachment` for an attachment point    |
| `TRANSFORM`       | The object | 16       | `pObject`: `dp3Position`, `dq4Rotation`, `dd3Scale`                |
| `BOUND`           | The object | 16       | `pObject`: `dd3Bound`                                              |
| `ROTATION`, `SCALE` | The object | 16     | `pObject`: `dq4Rotation`; `dd3Scale`. Of a celestial object.       |
| `PROPERTIES`      | The object | 16       | `pObject`: of a celestial object `fMass`, `fGravity`, the colour, then the whole placement; of a terrestrial object `bLockToGround`, `bYouth`, `bAdult`, `bAvatar` |
| `POSITION`, `SPIN`, `ORBIT`, `PRECESSION`, `RING` | The object | 16 | `pObject`: the whole placement as it now is |
| `RMPOBJECT_OPEN`, `RMCOBJECT_OPEN`, `RMTOBJECT_OPEN` | The parent | 1 | `Child` names the new object; `pChild` is its fields, with no `ObjectHead` and no `nChildren` |
| `RMPOBJECT_CLOSE`, `RMCOBJECT_CLOSE`, `RMTOBJECT_CLOSE` | The parent | 2 | `Child` names the closed object. Nothing is sent for what was under it. |

- A change of owner sends no event and leaves the count as it was.
- The open event of a terrestrial object and its `TRANSFORM` event carry the transform as it was sent. The row
  keeps the one read back from its matrix.

## The guest ABI

The guest is an `rv64imac` ELF with a plain C entry. The host places two buffers above the image and enters
with them in the argument registers:

| Register | Holds                          |
| -------- | ------------------------------ |
| `a0`     | The request's address          |
| `a1`     | The request's length           |
| `a2`     | The output buffer's address    |
| `a3`     | The output buffer's capacity   |

The request is little-endian:

| Field        | Layout                                                                  |
| ------------ | ----------------------------------------------------------------------- |
| Magic        | The four bytes `MSFQ`                                                   |
| Persona      | Signed 64-bit. 0 is nobody.                                             |
| Action       | Unsigned 16-bit length, then the bytes                                  |
| Field count  | Unsigned 16-bit                                                         |
| Each field   | Unsigned 16-bit name length, the name, then one kind byte               |
| Kind 0, null | Nothing more                                                            |
| Kind 1, number | The double's 64 bits                                                  |
| Kind 2, string | Unsigned 32-bit length, then the bytes                                |

The guest calls the host with `ecall`. `a7` names the call, the arguments are in `a0` to `a4`, and the answer
comes back in `a0`. A buffer is an address and a length.

| Call | Name   | Arguments                                   | Answer                                                    |
| ---- | ------ | ------------------------------------------- | --------------------------------------------------------- |
| 1    | get    | Key, output buffer                          | The value's full length, or −1 when there's none          |
| 2    | set    | Key, value                                  | 0                                                         |
| 3    | clear  | Key                                         | 0                                                         |
| 4    | range  | Begin key, end key, limit                   | The rows found, or −1 when the limit was filled: at least one row is then given, and the guest goes on after the last |
| 5    | query  | Pattern                                     | The answers found, or −1 when the search was incomplete   |
| 6    | next   | Output buffer                               | The next row's full length, or −1 when none is left       |
| 8    | format | A double's bits, output buffer              | The length of the number's text, as JavaScript writes it  |
| 9    | event  | Text                                        | 0. Appends to the event log if the run is kept            |
| 10   | number | Text, an eight-byte output                  | 0 with the double the text writes, or −1 when it writes none a double holds |
| 11   | add    | Two doubles' bits, an eight-byte output     | 0 with the nearest double to the sum, or −1 when it isn't finite |
| 12   | subtract | The same                                  | The same, of the first less the second                    |
| 13   | multiply | The same                                  | The same, of the product                                  |
| 14   | divide | The same                                    | The same, of the first over the second, or −1 when the second is zero |
| 15   | square root | A double's bits, nothing, an eight-byte output | 0 with the nearest double to the root, or −1 for a negative number |
| 16   | compare | Two doubles' bits                          | 0 when the first is less, 1 when they're equal, 2 when it's greater |
| 17   | single | A double's bits, an eight-byte output       | 0 with the nearest single, as the double it widens to, or −1 when the number is too large for a single |
| 18   | single sent | A double's bits, an eight-byte output  | 0 with the number a client reads from the stock database's text of that single |
| 19   | sine   | A double's bits, an eight-byte output       | 0 with the nearest double to the sine, or −1 for an angle past four either way |
| 20   | cosine | The same                                    | The same, of the cosine                                   |
| 21   | arcsine | The same                                   | 0 with the nearest double to the arcsine, or −1 for a number past one either way |
| 22   | expect | A key and an end, and a limit                | 0. The guest is about to get the key, or, with an end, to ask for that range with that limit; the host reads it at once, so many reads are under way together |
| 93   | exit   | The answer's length, and whether to keep the writes | Doesn't return                                    |

- A write is held by the host and laid over every later read of the same run. It reaches the transaction only
  when the guest exits with keep set.
- A query reads the facts in the cluster. It doesn't see the run's own writes, so the guest passes what it
  proposes as bound arguments.
- A query pattern is one byte of predicate length, the predicate, one byte of argument count, then for each
  argument one byte that's 1 when bound, and when bound a 16-bit length and the bytes.
- A row from `range` is the key then the value. A row from `query` is its columns. Each is a 32-bit length and
  the bytes.
- An unknown call, a length over its limit, an address outside the guest's memory, or a number that isn't
  finite ends the run. Numbers 7 and 22 to 92 are unassigned.
- The guest computes no floating point. It rounds a double to an integer and tells its sign from its bits. It
  asks the host for a number's text (call 8), for the number a text writes (call 10), and for every step of
  arithmetic (calls 11 to 21).
- Each of calls 11 to 15 is one IEEE-754 operation, rounded once to the nearest double, ties to even. The guest
  makes one call a step, in the order the stock text writes the arithmetic, so a sum of products is rounded
  where the stock database rounds it. The two zeros are one number: both compare equal, and both are written `0`.
- Calls 19 to 21 each give the double nearest the true value, and the same one on every machine. The host asks
  no mathematics library, whose last digit is its own: it sums the series in whole numbers, bounds the true
  value from both sides, and answers only when both bounds round to the same double
  (`map_trigonometry.h`). An arcsine is found through the sine. The Lean model holds thirteen of these values
  and gives no outcome at any other argument: the sine and the cosine of 0, 30, 60, 90 and 180 degrees in
  radians, and the arcsine of 0, 0.7071067811865475 and 1. The host gives those thirteen, and what it gives
  elsewhere is beyond the model. An angle in degrees is made radians by one multiplication, by the double
  nearest pi over 180. The guest asks for a sine or a cosine only of an angle it has held to half a turn
  either way, and for an arcsine only of a number from 0 to 1, so it never asks where the host has no answer.
  Were the two bounds to round apart, the action would be answered `{"nResult":-1,"aResultSet":[]}`.
- Three actions are the host's own and no socket can ask them: `msf:seed`, which writes the root a new stock
  database holds, and `msf:celestial_update` and `msf:terrestrial_update`, the reads `subscribe` runs for
  classes 71 and 72 on a map that stands alone.

## Keys

Every key is a FoundationDB tuple of strings. A number in a key is fixed-width decimal text: a class in two
digits, a type in three, an index or a sequence in twenty.

The relational engine's keyspace is shared with netphys, so the map's relations carry the prefix `msf_`.

| Key                         | Value             | Meaning                                                   |
| --------------------------- | ----------------- | --------------------------------------------------------- |
| `("edb", relation, a, b)`   | Empty             | A fact                                                    |
| `("edbr", relation, b, a)`  | Empty             | The same fact, reversed. The engine reads children through it. |
| `("rule", head, id)`        | A serialized rule | Rules of one head are tried in `id` order.                |

> Important: A fact is two rows, and whoever writes one must write both. A missing reverse row hides a whole
> subtree from a close.

| Relation                                     | Meaning                                       |
| -------------------------------------------- | --------------------------------------------- |
| `msf_class(Object, Class)`                   | `"070"` to `"073"`                            |
| `msf_parent(Object, Parent)`                 |                                               |
| `msf_type(Object, Type)`                     |                                               |
| `msf_subtype(Object, Subtype)`               |                                               |
| `msf_admin(Persona, "yes")`                  | The persona may write.                        |
| `msf_may_contain(ParentClass, ChildClass)`   | A fixed table                                 |

An object is named `<class>:<index>` in a fact, as `73:00000000000000000005`.

The map's own keys:

| Key                                                        | Value                          | Written today |
| ---------------------------------------------------------- | ------------------------------ | ------------- |
| `("msf", "object", class, index)`                          | The object's row, see below    | Yes           |
| `("msf", "child", parent class, parent index, class, index)` | Empty; children in index order | Yes           |
| `("msf", "next", class)`                                   | The next index of the class    | Yes           |
| `("msf", "event")`, then 12 bytes                          | One event's text. The bytes are the commit's 10-byte versionstamp and the event's 2-byte number in its commit, so key order is commit order. | Yes |
| `("msf", "event_head")`                                    | The versionstamp of the last commit that appended. Each process that serves the map watches it. | Yes |
| `("msf", "done", session, id)`                             | The answer to a request already run, or its first 80,000 bytes | Yes      |
| `("msf", "done", session, id, n)`                          | The answer's next 80,000 bytes, from `n` 1 | Yes      |
| `("msf", "name", class, name, index)`                      | Empty; for search              | No            |
| `("msf", "subsurface", index)`                             | A terrestrial object's coordinates: their kind (8 bits) and three doubles | Yes |
| `("msf", "matrix", "+" then index)`                        | A terrestrial object's matrix: sixteen doubles by rows | Yes |
| `("msf", "matrix", "-" then index)`                        | Its inverse, sixteen doubles by rows. The identity when the matrix has none. | Yes |
| `("msf", "file", path)`                                    | A file: content type, line feed, bytes. One value, so under 90 kB today. | Yes |
| `("msf", "index_base")`                                    | Where this map's indexes begin | Yes           |
| `("msf", "chunk", digest, n)`                              | Larger files, in pieces        | No            |
| `("msf", "guest", n)`                                      | The guest's ELF                | No            |

An object's row holds the columns of its stock table (`design/stock/root.md` 2.2, `celestial.md` 1.2,
`terrestrial.md` 1.2, `physical.md` 2.1) in the table's order, little-endian. A text is a 16-bit length and its
bytes. A double is its 64 bits, and a single is the 64 bits of the double it widens to. The class is in the key.

The row's first byte is the number of its layout, and the columns below follow it. This is layout 1. A row with
another number, one that ends before its last column, and one that goes on after it are refused with error 100, and
an action that meets one writes nothing. A map from before the number was kept is such a map: its rows begin with
the parent's class, so 0 and 70 to 73 are never a layout's number.

| Row      | Columns                                                                                               |
| -------- | ----------------------------------------------------------------------------------------------------- |
| Root     | Parent class (16 bits), parent index (64), count of events (64), flags (16), name, owner (64)          |
| Celestial | Parent class (16), parent index (64), count of events (64), flags (16), name, type, subtype, fiction (8 each), owner (64), resource (64), resource name, resource reference, ten doubles of transform, period (64), origin (64), two doubles of orbit and spin, three of bound, five singles of properties |
| Terrestrial | Parent class (16), parent index (64), count of events (64), flags (16), name, type, subtype, fiction (8 each), owner (64), resource (64), resource name, resource reference, ten doubles of transform, three of bound, lock to ground, youth, adult, avatar (8 each) |
| Physical | Parent class (16), parent index (64), count of events (64), flags (16), name, type, subtype, fiction, movable (8 each), owner (64), resource (64), resource name, resource reference, ten doubles of transform, three of bound |

- The stored flags are 32 and are never sent.
- A celestial, a terrestrial, and a physical object each have a `("msf", "child", …)` row under their parent
  and the four facts `msf_class`, `msf_parent`, `msf_type`, and `msf_subtype`. An open, a change of type, a
  move, and a close keep them in step with the row, in the same transaction.
- The numbers of a celestial row's position, period, origin, orbit and spin, brightness and reflectivity
  together hold one of the five placements, and what each means follows from which
  (`design/stock/celestial.md` 1.2).
- A close finds what's under an object through the `child` rows and deletes each object as it reaches it. A
  physical object that a move made its own ancestor is refused first, by a walk up its parents. It doesn't ask
  the rules for the subtree: that search is cut short on a deep tree and never ends on such a loop. A search finds what's under an object the
  same way.
- The guest asks the rules who may write and what type an object may have under its parent: whether a
  celestial or a terrestrial object ranks above a parent of its own class, whether the celestial parent of a
  terrestrial object is a surface, and whether the terrestrial parent of a physical object is a parcel.
- A terrestrial object's three rows beside its own, `subsurface` and the two of `matrix`, are written by an
  open and by `RMTObject:transform`, and deleted with the object.

`("msf", "done", …)` is written in the same transaction as the action it records. A commit whose outcome is
unknown is retried, and the retry finds the row and returns its answer instead of running the action twice.

An action's answer is a snapshot: everything in it is as of one version. FoundationDB serves reads of a version for
about five seconds, and a run that needs longer is started over at a new version. After five such runs the action
is answered `{"nResult":-1,"aResultSet":[]}`, as is one whose commit can't be made at all. So a search under an object that holds too much for one snapshot
says that it failed, and never gives a part of what it should have found.

## The overlay

A map with an upstream origin routes each request by one test. The test is the rule of the core contract's
page "Overlays" (`layers/vsekaiCommons/design/overlays.md`), for the case where the base is a service at
another origin. That page proposes how the index base goes on for a stack of more than two, and nothing in
this section changes until it's decided.

| Request            | The map holds it when                                         | Otherwise                                  |
| ------------------ | ------------------------------------------------------------- | ------------------------------------------ |
| `GET <path>`       | `("msf", "file", path)` is present                            | The same request goes to the upstream.     |
| An action          | The row of the object it names, `("msf", "object", class, index)`, is present | The action goes to the upstream, data unchanged. |
| `login`            | This map takes the key                                        | The key goes to the upstream, which takes it or doesn't. |

- The object an action names is `twRMRootIx`, `twRMCObjectIx`, `twRMTObjectIx`, or `twRMPObjectIx`, by its
  handler.
- The map reaches the upstream as a client does: Socket.IO over WebSocket for actions, HTTP for files.
- `("msf", "index_base")` holds where the map's own indexes begin, in twenty digits. An overlay sets it to
  1099511627776 (2^40).
- A file's value is its content type, a line feed, then its bytes.
- A key this map takes is never sent to the upstream, so a client that's to be logged in at both sends each its key.
- What the host tells its operator of an action is the action's name, the length of its data, and the start of its
  answer. Of a `login` it's only whether the key was taken. Of a file it's the path without the query.
- An operator who ran an earlier version must replace the admin key, which that version logged, and now gives it as
  `adminKeyFile`, the path of a file that holds it, in place of `adminKey`.

| Upstream failure                 | Answer                                |
| -------------------------------- | ------------------------------------- |
| An action can't be forwarded     | `{"nResult":-1,"aResultSet":[]}`      |
| A file can't be fetched          | 502                                   |

## Signed fabrics

A `.msf` file is an RFC 7515 JWS in compact form: three base64url segments joined by dots.

- The header is `{"alg":…,"typ":"JWS","x5c":[…]}`. `x5c` holds the certificate chain, leaf first, each in
  standard base64 DER.
- The payload is `{"data":"<the fabric JSON as one string>"}`.
- `alg` is RS256, RS384, RS512, ES256, ES384, or ES512. The algorithm fixes the key's kind and, for a curve,
  its size.
- A file whose first character past a byte order mark and white space is `{` or `[` is plain JSON, unsigned.
- A fabric's fingerprint is the lowercase hexadecimal SHA-256 of the leaf's SubjectPublicKeyInfo.
- A module's pin is `sha256-`, `sha384-`, or `sha512-` and the digest in lowercase hexadecimal.

## Differences from the stock service

The rule: where the stock service does what its source plainly did not mean, the map does what was meant. Every
such place is listed here. Where the stock service is merely unusual, the map does the same, byte for byte.

JSON, everywhere:

- Every JSON text the map takes in is read as JavaScript reads it, and every one it sends is written as
  JavaScript writes it: what `JSON.stringify(JSON.parse(text))` gives. That covers an action's data, an
  answer, the `Object` text inside an answer, an event, and anything an upstream origin hands on.
- So a number is `150`, `0.5`, `1e+21`, never `1.5e+2`; nothing stands between tokens; a name written twice
  has its last value; names that are array indexes come first. `5`, `5.0` and `5e0` are the same integer.
- The stock database writes an object's text with spaces and its own number form (`1.5e+2`), and the stock
  service passes that through. A client that parses the text sees the same values. One that compares the
  bytes doesn't.
- A number's digits are the fewest that read back as the same number, as JavaScript requires. The Godot
  engine's library (`grisu2`) prints them first. For about one number in 270 its text is longer than the
  fewest (`751427.2072300001` for 751427.20723), so a shorter text is tried until none reads back.

Strings:

- A string is stored as it was sent. In an answer or an event it's escaped the way JavaScript's
  `JSON.stringify` escapes it: `\"`, `\\`, `\b`, `\f`, `\n`, `\r`, `\t`, any other character below U+0020 as
  `\u00XX` in lowercase, and everything else as it is. The stock service doubles each apostrophe and backslash
  before it stores a string, and writes what it stored into its text unescaped. So it returns `O'Brien` as
  `O''Brien`, and its text is JSON only by accident.

What the stock code can't do and plainly meant to:

- `RMPObject:owner`, `RMRoot:owner`, `RMCObject:owner` and `RMTObject:owner` succeed. The owner is stored, no
  event is sent, and the object's count stays. As written, the stock procedure always fails.
- A search looks under an object that's there, answers 0 or −2, and finds only what's under that object
  (`design/stock/search.md`).
- A terrestrial object's transform is read from its matrix as the matrix is. The stock text reads two cells
  into each other's place where the parent is no terrestrial object.
- `unsubscribe` is answered. The stock service never answers it.
- `subscribe` to a class outside 70 to 73 is answered `{"nResult":-1}`. The stock service never answers it.
- A move that can't advance a parent's count answers one error row.

Where the vendor's documents and the stock code disagree, the documents are followed:

- A root shows parent class 0, index 0. The stock seed row holds 52 and 1.

Other changes, on purpose:

- The audit tables that nothing reads aren't kept.
- Events are a log in commit order that each serving process watches, not a queue emptied by a poll every
  second. A client is sent an answer after every event committed before it and before any committed after:
  the stock service sends events up to a second late, in no fixed order with answers.
- `recover` is sent in that same order, just before its answer.
- A certificate chain is checked against the roots the client names, not the operating system's.
- A member has the type JavaScript's `typeof` gives it, and nothing is converted. A string given for a number
  and a number given for a text are refused. The stock database converts both: `"2.5"` is the whole number 3,
  `" 2"` is 2, and 1e21 is the name `1e21` (`design/stock/measured.md`). The stock service also takes the text
  `"70"` for the class of a `subscribe`.
- A sine, a cosine and an arcsine are each the double nearest the true value. The stock database takes them
  from the mathematics library of the machine it runs on, which may give another last digit.

Kept as the stock code has it, though the vendor's documents say otherwise or say nothing:

- Type order under a physical parent, the type ranges, and "an attachment point has no children" aren't checked.
- A close through an object that isn't the parent, and a move under the object itself, aren't refused.
- A close is answered -1, and deletes nothing, when an object of its class is 1000 or more levels below the object
  closed, or when the object is above itself. A terrestrial or a physical object that goes with an object of another
  class is counted from the first of its own class.

## What the stock browser asks for

Read from the browser engine's public source (MetaversalCorp `Sneeze`, `RMAP` and `Map`) and seen on the wire
from Artemis 0.4.10 on 2026-12-22. What was only read, and not yet seen, is marked.

Seen:

- Artemis opens the address in its settings' `home`. Plain `http://` is accepted for a fabric, and the fabric
  may be unsigned JSON.
- Addresses in a fabric are relative to the fabric's own. From `/fabric/artemis.msf.json` it asked for
  `/fabric/wasm/map.wasm`, `/fabric/earth-system.msf.json`, and fifteen textures under `/res/texture/celestial/`.
- A file that isn't there costs only itself: the scene was drawn without its textures.
- The stock home fabric has no service. Opening it calls no map action.

Read, not yet seen:

- A fabric names a map service under `Services`, an object keyed by name:
  `"Map": { "sService": "Socket.IO", "sConnect": "secure=true;server=<host>;port=<port>", "wClass": 70, "twObjectIx": 1 }`.
- A service is only called when the fabric's module asks the engine for it (`Node_Map_Service_Ex`). The stock
  `map.wasm` doesn't. No published module does.
- The engine's Socket.IO client is built with TLS on. It connects with `wss://`, whatever `secure` says.
- It emits `subscribe` for an object, then the object's `…:update`, each with one argument: a string holding
  the JSON. It never emits `login`.
- It reads objects in the shape of the map database's `version-003` branch: `ObjectHead` holding `Parent` and
  `Self`, and flat fields such as `wsName` and `dp3Position`. That's the shape this map writes. The `main`
  branch writes `pObjectHead` and nested `pName` and `pTransform`, which this browser can't read.
