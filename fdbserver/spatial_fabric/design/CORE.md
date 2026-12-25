# The spatial fabric core (v1)

Host an open metaverse map from your own FoundationDB cluster, and browse one, with nothing borrowed from
anyone else's servers.

The map a stock browser expects is fixed by other people's software: its object classes, its actions, its
answers, its events. This layer serves exactly that map. What's ours is where it lives and how it's decided:
the cluster holds it, a guest program decides it, and rules held as rows say what's allowed. For byte layouts,
see [PROTOCOL.md](PROTOCOL.md).

This document gives the plan on one sheet, and then the contract.

## The plan

The plan fits on one sheet. Rewrite it when a step lands; don't add to it. It's current as of December 24, 2026.

### Background

The Open Metaverse Browser project (https://omb.wiki, stewarded by the Metaverse Standards Forum) describes a
browser, Artemis, and a "metaverse server" you install to publish to it. The server is `MSF_Map_Svc`: a Node.js
service that speaks Socket.IO and keeps the map in MySQL or SQL Server stored procedures. Its install guides
lean on a cloud host, a vendor's company id, a vendor's content network for the scene module, and a public
certificate authority.

This layer is the same server and the start of the same browser on this fork, with those dependencies removed.
It has three parts, all in this repository:

- The host is two FoundationDB roles, `WebOrigin` and `Edge`. Both are name-only stubs today.
- The map's logic is a RISC-V guest (`guest/map_guest.c`) and a rule set (`map_rules.h`), both data in the
  cluster.
- The browser starts as a headless client, `fabric_probe`, that loads a fabric, verifies it, and walks the map.
  It doesn't exist yet. A rendering client comes later and isn't in this plan.

### Current condition

- The codecs exist and pass their gate: HTTP/1.1, WebSocket frames, Engine.IO, Socket.IO, datagram fragments,
  the session, the stock number format, signed fabrics, and the fabric reader.
- The guest covers the 56 stock actions, in the shape of the stock map's `version-003`, and the session answers
  `login` and `logout` beside them. A Lean model of all 58 prints a script of steps, and the guest gives the
  model's answer at every step.
- The stock procedures are in the tree a second time, transcribed from their SQL into Lean, and the two models
  are compared step by step (see [The stock procedures, written twice](#the-stock-procedures-written-twice)).
- The relational engine reports a search that was cut short, and compares numbers. The map's rights, type,
  listing, and subtree rules are rows.
- No role is wired. A listening socket has never been opened: under the simulator the carriers run over
  an in-process pipe and the simulator's UDP.
- The expected answers were written by reading the stock source. The model's script was then replayed once
  through the stock procedures on a scratch MySQL server, outside the tree, and corrected where it was wrong
  (`design/stock/measured.md`). No stock client has met this layer yet.

### Goal

A stock Artemis and a stock Scene Assembler open and edit a map served by this cluster, and `fabric_probe`
does the same over both carriers, with no request leaving for a third party.

### Analysis

Three causes hold the gap open:

- The stock map's logic is SQL in somebody else's database. Until it's a guest and rules here, there's nothing
  for a role to serve.
- A carrier that hasn't carried a request from a client to the guest and back proves nothing about the pieces
  it's made of.
- Nothing ties our reading of the stock source to a stock client. Only a stock client can.

### Countermeasures and plan

Take the steps in order. Each step stands on the one before it.

| Step | What to do                                                       | Gate                                                                    | Planted control, which must fail                         | State       |
| ---- | ---------------------------------------------------------------- | ----------------------------------------------------------------------- | -------------------------------------------------------- | ----------- |
| 1    | Write the codecs                                                 | Each matches its standard's vectors and the stock engine's signed file  | A changed payload byte; a wrong mask; a dropped fragment | Done        |
| 2    | Put the map's rules in rows and its first actions in a guest     | The engine and the guest give the answers written from the stock source | A dropped rule; a starved search that must say so        | Done        |
| 3    | Carry a session over WebSocket to the guest, under the simulator | A client's script gets the written answers; one seed gives one `Unseed` | An unmasked frame; a hub that drops an event             | In progress |
| 4    | Carry the same session over unreliable WebTransport datagrams    | The same script under loss; each open makes exactly one object          | No replay table; no recovery; no fragmenting             | In progress |
| 5    | Lay the cluster over an upstream origin                          | The upper map answers what it holds and forwards the rest               | No upstream; upstream asked first; no relay              | In progress |
| 6    | Write the model: the logic language, the rules, every procedure  | The engine and the guest give the model's answers; all 51 stock actions | A dropped rule; a procedure left out of the model        | In progress |
| 7    | Make every stateful part a state machine; put the shared queues in the cluster | Two processes serve one map; a client of either sees one order | No watch; an answer sent ahead of earlier events         | Done        |
| 8    | Make `WebOrigin` and `Edge` recruited roles                      | Both serve the script under faults and restarts                         | Either role's knob off                                   | Not started |
| 9    | Write `fabric_probe` and serve static files from the cluster     | It loads a signed fabric from the cluster and walks its map             | A fabric signed under a root it wasn't told to trust     | Not started |
| 10   | Point a stock browser at the cluster                             | A person opens and edits a scene; done by hand, once                    | None: this is a look, not a gate                         | Not started |

### Follow-up

A step is done when its gate passes and its control fails in the same run, not when it compiles. To run the
gates and print the table, run `nix run .#gates -- spatial_fabric web_socket web_transport_unreliable reverse_proxy_overlay one_order
procedures spatial_fabric_model`. Step 10
is the first contact with a stock client. Until it happens every "matches the stock service" here means
"matches our reading of its source", and for the stored procedures also "matches what a stock database answered
when the model's script was replayed through it once".

## Overview

The design moves as little as it can. The map's shape is the stock one, unchanged. Three things are decided
here, and each has one answer:

- One store. Everything is rows in FoundationDB, read and written in ordinary transactions. There's no second
  store, and no in-memory stand-in for a test: a gate runs on the simulator's cluster, a role on a real one, and
  the code between them is the same.
- One place for logic. An action is run by the guest, on the GuestRV interpreter (`fdbserver/netphys/FlowRV.h`),
  one fresh machine for each action. The host carries bytes and commits. It doesn't know what an action means.
- One place for policy. Who may write, and which type may sit under which, are rules the guest asks through the
  relational engine (`fdbserver/netphys/RelEngine.h`). They're rows, so they can be read, checked, and replaced
  without a new binary.

Everything runs as Flow coroutines on the one event loop. There are no threads.

## The map

The map is a tree of objects in four classes. The numbers are the stock ones.

| Class | Name        | Examples                         | Sits under                                      |
| ----- | ----------- | -------------------------------- | ----------------------------------------------- |
| 70    | Root        | A world                          | Nothing                                         |
| 71    | Celestial   | A star system, a planet, a moon  | A root, or a celestial                          |
| 72    | Terrestrial | A continent, a city, a parcel    | A root, a celestial surface, or a terrestrial   |
| 73    | Physical    | A building, a chair              | A root, a terrestrial parcel, or a physical     |

An object has an index within its class, counting up from 1 and never reused. It has a name, a type, an owner,
a resource, a transform, and a bound. A celestial also has an orbit and properties; a terrestrial has
properties. Every object counts its own events in `twEventIz`.

## The rules

The stock database decides these in stored procedures. Here they're rows.

- Rights: a persona may write when the rules say so. Today that's one fact a persona, the stock `Admin` table.
- Type order: a celestial under a celestial, or a terrestrial under a terrestrial, can't have a type below its
  parent's. If the types are equal, its subtype must be greater.
- Bridges: a terrestrial sits on a celestial only if that celestial is a Surface (type 20). A physical sits on
  a terrestrial only if that terrestrial is a Parcel (type 11).
- Listing: reading an object returns its children of one class. A surface lists terrestrials, a parcel lists
  physicals, and any other object lists its own class. A root lists all three.
- Subtree: everything under an object. A close doesn't ask this rule: it walks the child rows. A physical
  object that a move made its own ancestor is not closed at all, as in the stock database.

Each type rule carries the stock error message as a constant, so several broken rules come back as several
answers.

> Important: No answer from a search that was cut short isn't a "no". The engine reports whether a search
> ran to its end. When it didn't—out of fuel, past the depth bound, a scan at its limit, a rule that doesn't
> decode, a comparison with nothing to compare—the guest fails the action.

A fabric file isn't held to these rules. Only the map is. A stock deployment's own scene puts comets of type
14 under comet systems of type 135, which the type order refuses.

## The guest

The guest is a freestanding `rv64imac` program. It runs once for each action and is then thrown away.

- It gets the action as a flat request, so it needs no JSON parser, and writes the answer as text.
- It reads and writes rows through host calls, and sees its own writes.
- It asks the rules through a host call. An incomplete search fails the action.
- It computes no floating point. A number is carried as its 64 bits. The host writes its text and reads a
  number out of text.
- It ends by saying whether its writes may be kept. Only a clean success keeps them. An action that answers
  with errors has written nothing.

The host runs the guest under limits: instructions, calls, memory, and the size of a key, a value, and the
answer. On a fault, an exhausted limit, or a bad call, the action fails and nothing is written. On a commit
conflict the whole action runs again on a new machine. A guest is never resumed across a retry.

For the calls, see [The guest ABI](PROTOCOL.md#the-guest-abi).

## Events

Every action that changes the map appends its events in the same transaction that makes the change. An event
is the text a client receives as `refresh`. Events have one order: a counter that every writer reads and
raises, so writers go one after another, as the stock table's auto-increment makes them.

Every connected session gets every event, in order. There are no per-object channels: the stock service has
the rooms and sends nothing to them. So `subscribe` only reads: it sends the object's state as `recover`.

## The wire, in one document

`design/asyncapi.yaml` is the map's wire as an AsyncAPI 3.1 document: the files over HTTP, the Socket.IO session
over a WebSocket, the same session over WebTransport datagrams, every action a client may send, and what comes
back. Write a client from it. `PROTOCOL.md` holds what a document of that kind can't: the guest's calls, the
keys, and the reasons.

The gate `spatial_fabric` holds the document to the code: the actions it names are the actions the code
serves, both ways. Nothing yet checks its schemas against the answers the code gives.

To validate it against the AsyncAPI specification: `npx /cli validate design/asyncapi.yaml`.

## The rules, written once

The map's rules are written once, in the Lean model (`lean/MapRules.lean`). The model's evaluator gives them
their meaning, and everything else is printed from it:

| Printed                    | Read by                                           | Checked by                              |
| -------------------------- | ------------------------------------------------- | --------------------------------------- |
| `map_rules_gen.h`          | The host, which seeds a map's rule rows from it   | The rules suite: the engine in the cluster gives the model's answers |
| `corpus/rules_gold.txt`    | The rules suite                                   | The same                                |
| `gdscript/map_rules.gd`    | A person, and the logic language's own tools      | `spatial_fabric_model`: the logic language's kernel gives the model's answers |

To debug a rule, work in the GDScript. `gdscript/world.gd` is the rules with a small map's facts. Add a `solve`
from `gdscript/questions.txt`, or your own, and run it with the logic language's tools
(`nix build .#logic_language_tools`):

```
gdrel_to_json --gd program.gd program.json && vkrc program.json program.vkr && vkr_native program.vkr
```

When the answer is right there, make the same change in `lean/MapRules.lean` and print again
(`lake exe spatial_fabric_emit out`). The gate fails while the tree's GDScript and the model differ.

> Note: The cluster doesn't run the GDScript. It runs the rule rows on the relational engine. The logic
> language's kernel is a third reading of the same rules, and the gate holds all three to the same answers.

## The stock procedures, written twice

The model's procedures (`lean/MapProcedures.lean`) are the map as it's served. They were written from notes
about the stock source, with the decisions of `design/stock/README.md` made. A second model says what the stock
text itself does, with nothing decided:

| File                              | Holds                                                                          |
| --------------------------------- | ------------------------------------------------------------------------------ |
| `lean/StockSql.lean`              | As much of MySQL as the stock procedures use, given a meaning                  |
| `lean/StockTables.lean`, `StockFunctions`, `StockRoot`, `StockCelestial`, `StockMatrix`, `StockTerrestrial`, `StockPhysical` | The stock tables, functions and procedures, statement by statement |
| `lean/StockRepairs.lean`          | The same routines with each decided change made, and with each one left out    |
| `lean/StockService.lean`          | As much of the stock service as turns a request into a call and a result into an answer |
| `lean/StockCompare.lean`          | The comparison, `spatial_fabric_stock_compare`                                 |
| `lean/StockProofs.lean`           | What holds for every input                                                     |

The transcribed files aren't written by hand. `tools/stock_transcription.py` reads the stock SQL and writes them,
and the gate reads the pinned SQL again (`.#stock_map_database_source`) and fails when the committed files
differ. To change one, change the reader or the pin, and write them again.

The comparison runs one script through both models. For every step it says `equal`, or `departure` with the
decision that accounts for it, or `unexplained`. A decision is one entry of the table `departures`: it names
the rules of `design/stock/README.md` it rests on and what it changes on the stock side. A step is laid to an
entry by running the stock side with every decision made but that one.

What this proves, and what it only tests:

- Proved, for every request, every map and every database: both sides read a request's member the same way, and
  `login`, `logout`, the three `info` actions and `unsubscribe` send the same and leave the session the same.
  These are the actions the service answers itself.
- Tested on scripts, not proved: every action that calls a stored procedure. The SQL evaluator is written to be
  run, not to be reasoned about. The scripts are the gold script and scripts generated from a seed.
- Assumed: where the SQL text doesn't settle what MySQL does, the behaviour is a named assumption in
  `StockSql.lean`. `design/stock/measured.md` holds what a real server answered for the gold script.

The gate requires that no gold step is unexplained and that every entry of `departures` is needed. An entry only
a generated script can need is marked so, and the generated run must need it. On generated scripts some steps
differ in ways no decision accounts for yet. Each such way is a recorded finding with the shortest script that
shows it. They're open, and the gate's output names them and says where they're followed. A step is laid to a
finding only when taking the finding's cause out of the request removes the difference; a step no finding
accounts for fails the gate. For the counts, read the gate's output.

## State machines and queues

Every stateful part is a state machine in the manner of Erlang's `gen_statem`: named states, events, and one
transition function that takes a state and an event and gives the next state and a list of actions. A timeout
is an event like any other. A machine reads no clock and touches no socket: an actor owns it, feeds it events
from its mailbox in arrival order, and carries out its actions.

Machines talk through queues, never by reading each other's fields.

The map must be strictly linearizable: every action has one place in one order, that order agrees with real
time, and what a client is told agrees with it. FoundationDB gives that for one transaction. So:

> Important: An action is one transaction. It reads the map, writes the map, appends its events to the event
> log, and records its answer for replay, or does none of these.

What must be rows for that, and is:

| Row                   | Holds                                                         | Why it can't be memory                                  |
| --------------------- | ------------------------------------------------------------- | ------------------------------------------------------- |
| The map               | Objects, counters, facts, rules                               | It's the state every action reads and writes            |
| The event log         | Every change, keyed by versionstamp, so in commit order       | Every process serving the map must deliver the same order |
| The event log's head  | A value set with each append, which the processes watch       | A process must hear of an event another process committed |
| The replay of answers | The answer to each request already run, by session and id     | A repeated request must never run twice, whoever retries |

A session's answers and the map's events reach its client in one order: an answer carries the commit version of
its action, and it's sent after every event up to that version and before any event past it.

The machines, each a class with one `handle_event` and an actor that runs it (`state_machine.h`):

| Machine              | States                                             | Where               |
| -------------------- | -------------------------------------------------- | ------------------- |
| `EngineIoServer`     | waiting, open, awaiting_pong, closed                | `session.h`         |
| `SocketIoServer`     | awaiting_connect, idle, running, releasing, closed  | `session.h`         |
| `EventFollower`      | waiting, reading                                    | `map_dispatch.h`    |
| `WebSocketServerEnd` | awaiting_request, open, closed                      | `web_socket_carrier.h` |
| `WebSocketClientEnd` | idle, awaiting_response, open, failed, closed       | `web_socket_carrier.h` |
| `SocketIoClient`     | idle, connecting, connected                         | `socket_io_client.h` |

A session runs one request at a time. While an answer is held for the log (`releasing`), the session asks its
hub's follower to read the log through the answer's version. That's one read for each request, and it's the
price of the order.

> Warning: Sending to a mailbox runs the receiving actor at once if it's waiting. Code that sends must be
> ready for its own state to have changed when the send returns.

What stays in an actor's memory belongs to one connection and dies with it: a mailbox of packets not yet run,
Engine.IO's ping, WebSocket framing, datagram fragments, QUIC, and how far the log has been delivered. A
request lost from a mailbox was never answered, so the client asks again. None of it can change what the map
did or in what order.

## The carriers

The map speaks Socket.IO and nothing else. A carrier's whole job is to deliver one Engine.IO packet at a time.

| Carrier                | Role        | Delivery             | Who uses it                                    |
| ---------------------- | ----------- | -------------------- | ---------------------------------------------- |
| WebSocket              | `WebOrigin` | Reliable, ordered    | Stock Artemis, Scene Assembler, `fabric_probe` |
| WebTransport datagrams | `Edge`      | Unreliable, no order | `fabric_probe`, our own clients                |

The second carrier is treated exactly like the first. It carries the same packets, and it's allowed to lose
them. What that costs, and who pays, is in [PROTOCOL.md](PROTOCOL.md#webtransport-datagrams).

## The overlay

A map can be laid over another map service, its upstream origin. It then answers what it holds and forwards
everything else, writes included, and passes the answer back unchanged.

- A file the map holds is served from the cluster. Any other is fetched from the upstream.
- Every action names the object it acts on. If that object's row is in the cluster, the guest runs the action.
  If it isn't, the action goes to the upstream. So an open under an upstream parent is the upstream's write.
- The map's own indexes start at 2^40, above anything the upstream has given out, so the two never clash.
- Each client has its own session at the upstream. What the upstream pushes for a client is relayed to it,
  beside the map's own events.
- If the upstream can't be reached, a forwarded action fails and a forwarded file is a bad gateway. What the
  map holds keeps working.

This is off unless an upstream is set. With one set, requests leave the cluster for that server and for no
other.

This overlay is one case of a wider definition, which the core contract holds on its page "Overlays"
(`layers/vsekaiCommons/design/overlays.md`). There, an overlay is a set of committed rows laid over one base,
and an upstream origin is a base that is a service at another origin. The same rule covers the overlays of the
world, which earlier text called strata. That page has the rules, the gates and the open choices, and this
section doesn't repeat them.

## Trust

- A published fabric is signed: an RFC 7515 signature over its JSON, with the publisher's certificate chain.
  A client checks the chain against the roots it was told to trust, and no others. The stock engine also trusts
  the operating system's list; this layer doesn't, because that's somebody else's list.
- A module a fabric names is pinned by its SHA-256. A client refuses a module that doesn't match.
- The WebTransport server's certificate is pinned by its hash, not issued by a public authority.
- Logging in is the stock placeholder: a shared key makes a session persona 1. It isn't authentication, and
  the stock documentation says so too.

## The gate

A gate that passes is a claim. A control that fails in the same run is what makes the claim worth something.

| Gate                       | What it judges                                                                     |
| -------------------------- | ---------------------------------------------------------------------------------- |
| `spatial_fabric`           | The codecs, the rules, and the guest, against fixed bytes and a stock scene         |
| `web_socket`               | A client's session over WebSocket to the guest, on the simulator's cluster          |
| `web_transport_unreliable` | The same session over real QUIC datagrams with loss, duplication, and reordering    |
| `reverse_proxy_overlay`    | One map laid over another: two real hubs in one simulated cluster                   |
| `one_order`                | Two hubs on one map: each client sees answers and events in one order               |
| `procedures`               | The model's script of the stock procedures, replayed on the guest step by step      |
| `spatial_fabric_model`     | The Lean models: what they print is what's committed, and the stock transcription agrees with the model |

A simulator gate runs each seed twice and requires a bit-identical `Unseed`.

## Rules

- Serve the stock map as it is. Don't add a field to an answer or an event.
- Keep a stock quirk when a stock client could depend on it. Say which ones in
  [PROTOCOL.md](PROTOCOL.md#differences-from-the-stock-service).
- Fetch nothing from a third party at run time. There's one exception, and the operator makes it: the upstream
  origin of an overlay. A pinned download for a test is also allowed; it's named in `flake.nix` by its hash.
- Write a number in a key as fixed-width decimal text, so that key order is numeric order.
- Write an object's facts in the same transaction as its row.

## Design notes

- The expected answers come from reading the stock stored procedures (`MetaversalCorp/MSF_Map_Db`, Apache-2.0).
  They were checked once against a scratch MySQL server kept outside the tree (`design/stock/measured.md`).
  Nothing in the tree, the flake or a gate runs a database server.
- The stock SQL isn't copied into this repository. The Lean transcription of it carries the stock copyright
  notice beside the fork's, and the gate fetches the SQL at a pinned commit to check the transcription.
- A real stock fabric and the module it pins are fetched at fixed hashes as test input
  (`https://cdn.rp1.com/fabric/artemis.msf.json`). They carry no license notice, so they aren't copied into
  this repository. They settled that a module pin is lowercase hexadecimal.
- Events use a counter, not a versionstamp. A counter orders every writer after the last, which is what the
  stock table does, and it needs nothing a plain transaction doesn't have.
