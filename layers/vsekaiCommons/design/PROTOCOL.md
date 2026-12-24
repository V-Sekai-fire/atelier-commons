# ABI and wire (v1)

This document is the wire: the bytes that pass between a guest and its host, between the authority and a
client, and between a client and the content store. Read [CORE.md](CORE.md) first, for what the bytes are for.

Everything is little-endian. There are four closed contracts. Each one lists exactly what's valid. An unlisted
operation, class, kind, or code is invalid: the receiver drops it, rejects it, or decodes it to nothing. Every
number is append-only and is never reused or renumbered.

- The GuestRV ECALL application binary interface (ABI) runs between guest and host, over the FoundationDB
  Tuple layer. The gate checks it. See [The ECALL ABI](guest_calls.md#the-ecall-abi).
- The entity packet runs between authority and client, and between nodes, over QUIC. It's 100 bytes, fixed in
  size, and all-integral. Its source of truth is the Lean specification in
  `V-Sekai-fire/contract-entity-packet` (`EntityPacket/Codec.lean`, MIT license), which is golden-tested there.
  The C, Python, and JavaScript codecs are emitted from it.
- The content face has two classes of format. Intermediate artifacts are kept in an OCI registry, through ORAS.
  Delivery objects, casync chunks among them, are fetched by a plain HTTPS GET from object storage.
- The geometry codes name the operation tree a build is made of. A content artifact carries the tree.

The working state of the ABI is encoded with the FoundationDB Tuple layer (`FlowRVStore::encodeTuple`), under
keys like `("godot","mainloop",...)`. Every read is key-ordered. For the numbers, see [`core.json`](core.json).

## Pages of the wire

The conventions above hold on every page. Units are stated once: positions are in [world](world.md), and the
scales of the packet's fields are in [entity packet](entity_packet.md).

- [wire transport](transport.md): how a client reaches the authority.
- [entity packet](entity_packet.md): the fixed 100-byte message, its classes, and its rotation.
- [commands](commands.md): the layout of a command, and the heartbeat.
- [guest calls](guest_calls.md): the calls between a guest and its host.
- [content format](content_format.md): content, its two classes of format, and its kinds.
- [storage](storage.md): the registry, delivery storage, and what the code does today.
- [geometry codes](geometry_codes.md): the operations, the bases, and the loop.
- [tick](tick.md): the tick's stamps on the wire, with the rest of the tick.

A machine-read form of these pages, `asyncapi.yaml`, is coming. It isn't in the tree yet.
