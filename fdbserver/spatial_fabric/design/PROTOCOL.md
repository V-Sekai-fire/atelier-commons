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
  or null.
- `<result>` is `{"nResult":…,"aResultSet":[…]}`. `nResult` is 0 for success. A record set is an array of rows.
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

The stock service fixes the actions. The guest serves these today:

| Action                  | Parameters                                                                                   | Success                                   |
| ----------------------- | -------------------------------------------------------------------------------------------- | ----------------------------------------- |
| `login`                 | `acToken64U_RP1`                                                                             | `{"nResult":0,"sSessionToken":…}`; answered by the host, not the guest |
| `logout`                | None                                                                                         | `{"nResult":0}`                           |
| `RMRoot:update`         | `twRMRootIx`                                                                                 | Four record sets: the root, then its celestial, terrestrial, and physical children |
| `RMRoot:rmpobject_open` | `twRMRootIx`, a name, a type, an owner, a resource, a transform, a bound                     | `[[{"twRMPObjectIx":N}]]`                 |
| `RMPObject:update`      | `twRMPObjectIx`                                                                              | Two record sets: the object, then its physical children |
| `RMPObject:name`        | `twRMPObjectIx`, `Name_wsRMPObjectId`                                                        | No record sets                            |

An object row is `{"Object":"<text>"}`. The text is the stock one, spaces and all:

```
{ "pObjectHead": { "wClass_Parent": 70, "twParentIx": 1, "wClass_Object": 73, "twObjectIx": 5, "wFlags": 32, "twEventIz": 0 }, "twRMPObjectIx": 5, "pName": { "wsRMPObjectId": "…" }, "pType": { … }, "pOwner": { … }, "pResource": { … }, "pTransform": { "Position": […], "Rotation": […], "Scale": […] }, "pBound": { "Max": […] }, "nChildren": 0 }
```

`wFlags` is 32 for the object that was asked for and 16 for a child listed under it.

### Failures

| Answer                                                         | When                                                                 |
| -------------------------------------------------------------- | -------------------------------------------------------------------- |
| `{"nResult":-1,"aResultSet":[]}`                               | The request can't be made into a call, or the action couldn't be run. |
| `{"nResult":-(1+n),"aResultSet":[[{"dwError":…,"sError":…},…]]}` | `n` checks failed. Each is a row.                                    |

| Code | Meaning                                                    |
| ---- | ---------------------------------------------------------- |
| 1    | The persona is invalid: nobody is logged in, for a write.  |
| 2    | The index is zero or below.                                |
| 3    | There's no such object.                                    |
| 4    | The persona has no right to write.                         |
| 21   | A field failed its check. These accumulate.                |

The first four are checked in that order and at most one is reported. Field checks then all run.

### Numbers

A number in an object's text is written as the stock database writes it, not as the shortest text that reads
back: the value is scaled into [1, 10) by a power of ten and the power is written as `e+N` or `e-N`; 0 and 1
are never scaled; a scaled value with no fraction is written as an integer, and any other with 16 digits after
the point. So 0.5 is `5e-1`, 10 is `1e+1`, and 0.25 is `2.5000000000000000e-1`.

### Events

```
{ "sType": "NAME", "pControl": { "wClass_Object": 73, "twObjectIx": 5, "wClass_Child": 0, "twChildIx": 0, "wFlags": 16, "twEventIz": 3 }, "pObject": { "pName": { "wsRMPObjectId": "…" } }, "pChild": { }, "pChange": { } }
```

- `twEventIz` is the object's count before this event.
- A session is sent answers and events in one order, the order of the commits. An answer to an action that
  changed the map comes before that action's own events.- A change to a field has `wFlags` 16 and carries the field in `pObject`.
- An open has `wFlags` 1. It's on the parent, and `pChild` carries the child whole.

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
| Kind 1, number | The double's 64 bits, one byte that's 1 for an integer, the signed 64-bit integer |
| Kind 2, string | Unsigned 32-bit length, then the bytes                                |

The guest calls the host with `ecall`. `a7` names the call, the arguments are in `a0` to `a4`, and the answer
comes back in `a0`. A buffer is an address and a length.

| Call | Name   | Arguments                                   | Answer                                                    |
| ---- | ------ | ------------------------------------------- | --------------------------------------------------------- |
| 1    | get    | Key, output buffer                          | The value's full length, or −1 when there's none          |
| 2    | set    | Key, value                                  | 0                                                         |
| 3    | clear  | Key                                         | 0                                                         |
| 4    | range  | Begin key, end key, limit                   | The rows found, or −1 when the limit was filled           |
| 5    | query  | Pattern                                     | The answers found, or −1 when the search was incomplete   |
| 6    | next   | Output buffer                               | The next row's full length, or −1 when none is left       |
| 8    | format | A double's bits, output buffer              | The length of the number's stock text                     |
| 9    | event  | Text                                        | 0. Appends to the event log if the run is kept            |
  | exit   | The answer's length, and whether to keep the writes | Doesn't return                                    |

- A write is held by the host and laid over every later read of the same run. It reaches the transaction only
  when the guest exits with keep set.
- A query reads the facts in the cluster. It doesn't see the run's own writes, so the guest passes what it
  proposes as bound arguments.
- A query pattern is one byte of predicate length, the predicate, one byte of argument count, then for each
  argument one byte that's 1 when bound, and when bound a 16-bit length and the bytes.
- A row from `range` is the key then the value. A row from `query` is its columns. Each is a 32-bit length and
  the bytes.
- An unknown call, a length over its limit, or an address outside the guest's memory ends the run. Numbers
  7 and 9 to 92 are unassigned.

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
| `("msf", "object", class, index)`                          | The object's row               | Roots and physical objects |
| `("msf", "child", parent class, parent index, class, index)` | Empty; children in index order | Yes           |
| `("msf", "next", class)`                                   | The next index of the class    | Yes           |
| `("msf", "event")`, then 12 bytes                          | One event's text. The bytes are the commit's 10-byte versionstamp and the event's 2-byte number in its commit, so key order is commit order. | Yes |
| `("msf", "event_head")`                                    | The versionstamp of the last commit that appended. Each process that serves the map watches it. | Yes |
| `("msf", "done", session, id)`                             | The answer to a request already run | Yes      |
| `("msf", "name", class, name, index)`                      | Empty; for search              | No            |
| `("msf", "subsurface", index)`, `("msf", "matrix", ±index)` | Terrestrial geometry          | No            |
| `("msf", "file", path)`                                    | A file: content type, line feed, bytes. One value, so under 90 kB today. | Yes |
| `("msf", "index_base")`                                    | Where this map's indexes begin | Yes           |
| `("msf", "chunk", digest, n)`                              | Larger files, in pieces        | No            |
| `("msf", "guest", n)`                                      | The guest's ELF                | No            |

`("msf", "done", …)` is written in the same transaction as the action it records. A commit whose outcome is
unknown is retried, and the retry finds the row and returns its answer instead of running the action twice.

## The overlay

A map with an upstream origin routes each request by one test.

| Request            | The map holds it when                                         | Otherwise                                  |
| ------------------ | ------------------------------------------------------------- | ------------------------------------------ |
| `GET <path>`       | `("msf", "file", path)` is present                            | The same request goes to the upstream.     |
| An action          | The row of the object it names, `("msf", "object", class, index)`, is present | The action goes to the upstream, data unchanged. |
| `login`            | Always tried here                                             | Also sent to the upstream. Success if either takes it. |

- The object an action names is `twRMRootIx`, `twRMCObjectIx`, `twRMTObjectIx`, or `twRMPObjectIx`, by its
  handler.
- The map reaches the upstream as a client does: Socket.IO over WebSocket for actions, HTTP for files.
- `("msf", "index_base")` holds where the map's own indexes begin, in twenty digits. An overlay sets it to
  1099511627776 (2^40).
- A file's value is its content type, a line feed, then its bytes.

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

Other changes, on purpose:

- A parameter that must be a number is refused as a string, and the reverse. MySQL would convert it.
- A resource name of the form `~x:digits` is stored and returned as given. The stock service rewrites it to
  an address on a vendor's network.
- The audit tables that nothing reads aren't kept.
- Events are a log in commit order that each serving process watches, not a queue emptied by a poll every
  second. A client is sent an answer after every event committed before it and before any committed after:
  the stock service sends events up to a second late, in no fixed order with answers.
- A certificate chain is checked against the roots the client names, not the operating system's.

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
  `Self`, and flat fields such as `wsName` and `dp3Position`. The `main` branch, which this map follows today,
  writes `pObjectHead` and nested `pName` and `pTransform`. This browser can't read that.
