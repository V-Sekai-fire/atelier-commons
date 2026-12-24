# Guest calls

This page covers the guest call interface: the closed set of calls between a guest and its host. Read
[PROTOCOL.md](PROTOCOL.md) first. The numbers are `abi` in [`core.json`](core.json).

## The ECALL ABI

The guest talks to the host through a small, fixed ECALL application binary interface (ABI) over the
FoundationDB Tuple layer. For the operation table, see
[The GuestRV ECALL ABI](#the-guestrv-ecall-abi). For the numbers, see `abi` in
[`core.json`](core.json).

- The operations are fixed, and the guest logic isn't. A guest is an ordinary `rv64imac` ELF that reads tuple
  keys, decides, and commits. The host runs no game logic.
- From guest to host, the guest sets tuple bytes (op 30), commits them under an owner-key lease (op 32),
  reports a result (op 1), and exits (op 93). The commit is the only way state becomes durable.
- From host to guest, the host returns tuple bytes (op 31) and key-ordered range queries, so the guest sees the
  same bytes in the same order on every node.

## The GuestRV ECALL ABI

The guest is an ordinary `rv64imac` ELF. It reads and writes tuple bytes and commits through a closed set of
operations.

| Op   | Direction     | Name        | What it does                                                                  |
| ---- | ------------- | ----------- | ----------------------------------------------------------------------------- |
| `30` | Guest to host | `BYTE_SET`  | Stages tuple bytes at a key in the guest's working set.                       |
| `32` | Guest to host | `COMMIT`    | Commits the staged bytes under the owner-key lease. A node without it can't. This is how a build and a tick become durable. |
| `1`  | Guest to host | `REPORT`    | Reports a result to the host. The migration test reports its count here.      |
| `93` | Guest to host | `EXIT`      | Exits the guest.                                                              |
| `31` | Host to guest | `BYTE_GET`  | Returns the tuple bytes at a key.                                             |
| —    | Host to guest | range query | Returns a key-ordered range of tuple entries, which is the same on every node. |

Keys are tuples, for example `("godot", "mainloop", <entity>, <field>)`. The `encodeTuple` function fixes the
byte layout, so a fresh interpreter on another node decodes identical bytes.

Behavior is the `logic` basis of the one factored primitive. Its keyframes carry a guest that this ABI runs. It
isn't a type of content of its own: it rides the same primitive, the same commit (op 32), and the same content
face as geometry. See [the geometric IR](geometric_ir.md).

The host calls a `logic` guest each tick with the pair `[dt, t]`, where `t` is the time in seconds since the
start and `dt` is one tick, 1/32. The physics guest isn't called this way: it's stepped twice a tick, at 1/64
second a step. See [The rate](tick.md#the-rate). Two items are open. The first is how the phase clock advances
so that a looped entity keeps playing while it's quiet and a re-stepped guest agrees (spike 5048). The second
is the resident tick hypercall, which isn't in the table yet.

There are two RISC-V interpreters. FlowRV stands, because it's what runs. The one written in Lean is meant to
replace it and lacks five extensions.

## Two kinds of guest

There are two kinds of guest in the organisation's work, and they aren't interchangeable: the guests of this
page, on the ECALL ABI, and the guests of a common guest contract that the engine's sandbox runs. A compiler
from the engine's script language targets the second kind. See
[two kinds of guest](prior_art_guests.md#two-kinds-of-guest-and-they-are-not-interchangeable) and
[the common guest contract](prior_art_guests.md#the-common-guest-contract).
