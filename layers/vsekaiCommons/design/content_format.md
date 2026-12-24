# Content format

This page covers content: what a piece of content is, where it's kept, what saving means, and its kinds. Read
[PROTOCOL.md](PROTOCOL.md) first. How the two places are laid out, what the code does today, and what is open
are on [storage](storage.md).

> Decided, not yet built. Content goes to object storage, and programs go to releases. Releases are in use. No
> client fetches content from object storage yet. See
> [What the code does today](storage.md#what-the-code-does-today).

## What content is

Content is the "share" half of building and sharing, and the way geometry and assets travel. Every piece of
content is named by its content address. One address names the same bytes wherever they're kept.

## The content address

A content address is the one that the content format fixes, which is casync's: a chunk is named by the
SHA-512/256 of its uncompressed bytes, and a piece of content is named by the SHA-512/256 of its casync index,
which is the index file exactly as it's stored.

- The index's bytes include its header, its flags, the chunk sizes, and the table of chunk ends and chunk
  names. So the flags and the chunk sizes are part of the address, and they must match byte for byte.
- This is what the tree's code does. The gated tool `casync_programs_differential` takes the address of a blob
  as the SHA-512/256 of the index that `write_caibx` in `contrib/fz/src/casync/casync_index.h` writes for it.
- BLAKE3 isn't a content address. It's for what this work names itself where no format fixes a digest. See
  [hashing](hashing.md).

Of this, the chunker and the index are built and gated, against a corpus that the Lean specification
generates. The chunk store is parked: its build option is off, and nothing builds it. See
[the chunker and index](innovations_transport_and_hashing.md#the-chunker-and-index) and [the chunk store](innovations_transport_and_hashing.md#the-chunk-store).

## Two places

| What | Where it's kept | How it's reached |
| --- | --- | --- |
| Content: what people make, wear, and load | Object storage with the S3 interface | A plain HTTPS GET |
| Archives: the programs this work builds | A release of the program's source repository | A download, pinned by its hash |

Content is the final bundle of an avatar, a world, a prop, or a script; its chunks and their index; its pictures;
and its editable source, which is the operation tree and the script graph. Web pages and documents are served
the same way. A content object never changes, and its key is its digest, so a client may cache it forever.

An archive is an engine, a guest, a tool, or the output of a specification. People don't load it as content.
[Storage](storage.md#releases) says how a release is laid out.

There's no third place. An OCI registry was planned for what tools hand to each other. It did the same job as
object storage, so it's left out.

## Saving is publishing

A person saves once, and there's no separate export. The editable source and the baked result that other people
load both go to object storage, and the result's record names the source and the step that baked it.

- The baked result can be made again from its source, bit for bit. Losing it loses nothing.
- The source can't be made again from anything else in object storage. While the build stands in the world, its
  rows in FoundationDB hold the same tree. After it's taken down, object storage has the only copy, so sources
  need a second copy somewhere else. Where that is kept is [open](storage.md#open).

## Kinds

The set of kinds is closed and append-only. There's no range of kinds left for a caller to define, which is the
deliberate inverse of a protocol that hands out an open range. A kind names what a piece of content holds.

| Kind     | What it holds                                                                              |
| -------- | ------------------------------------------------------------------------------------------ |
| `avatar` | A VRM avatar. Its MToon materials are the baseline.                                        |
| `scene`  | A world or a region of one: the start state, applied as build operations.                  |
| `build`  | A structure a player made, which is the committed result of SCULPT: an operation tree baked to glTF. |
| `motion` | A `loop × keyframes × basis` term: animation and, by the same algebra, sampled geometry.   |

- Behavior isn't a kind. It's a term with the `logic` basis inside a `build` or a `motion`. The guest is an
  inline blob in that artifact, and the term holds the SHA-512/256 digest of the guest. casync fixes that digest
  for its chunks and indexes. See [hashing](hashing.md). No `guest` kind is
  added, because the closed set forbids it, and casync deduplicates a guest that several builds share however
  it's packaged. Logic that a player wrote needs no release of a source repository.
- To fetch a piece of content, a client gets its index and then the chunks it's missing, each by a plain GET. A
  client never fetches a chunk twice, and a changed build sends only its changed chunks again. The pure parts
  of casync—the chunker, the index, and the hash—are in `contrib/fz/src/casync/casync_index.h`.
- Geometry and animation share one algebra, so a motion loop is casync in time, as chunking is casync in space.
- A quiet entity ships no per-tick state. A keyframe is committed only when it changes, and a motion blob ships
  only when its extrapolation satisfies the vis-check bit-exactly.

## Gates

| Gate                                                                                         | Planted control, which must fail                 |
| -------------------------------------------------------------------------------------------- | ------------------------------------------------ |
| The SHA-512/256 of a content object's bytes is the digest in its key                        | An object with one flipped byte is refused by the client |
| Every baked object names its source and a step that makes it again bit for bit               | A baked object with no source fails              |
| Every archive the flake fetches is pinned by its hash                                        | An archive with one changed byte is refused      |
| A write to object storage without the grant is refused                                     | With the grant check removed, the write lands    |
