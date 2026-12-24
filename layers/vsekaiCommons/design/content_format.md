# Content format

This page covers content: what a piece of content is, the two classes of format it's kept in, the rule that
connects them, and its kinds. Read [PROTOCOL.md](PROTOCOL.md) first. Where each class is kept, what the code
does today, and what is open are on [storage](storage.md).

> Decided, not yet built. The decision, in its own words: "use container oras for intermediate format but use
> s3 for delivery formats." No registry client and no delivery fetch is in the tree. See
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

## Two classes of format

| Class        | What it is                                                         | Where it's kept                      | How it's reached                        |
| ------------ | ------------------------------------------------------------------ | ------------------------------------ | --------------------------------------- |
| Intermediate | What tools and pipelines hand to each other, and what is kept to rebuild or derive from | An OCI registry, through ORAS | The registry protocol, by tools and pipelines only |
| Delivery     | What a participant's client or browser downloads to run or to show | Object storage with the S3 interface | A plain HTTPS GET, by anyone's client   |

Intermediate formats:

- the inputs and outputs of a build;
- engine packages and guest packages;
- assets that are baked or converted but not yet final;
- the editable source of a build, which is its operation tree and its script graph;
- model artifacts and specification artifacts.

An intermediate artifact is an OCI artifact in a container registry, pushed and pulled with ORAS and addressed
by digest. It carries the referrers and the tags that the organisation's rule for packages already uses.

Delivery formats:

- the final bundles of an avatar, a world, a prop, and a script;
- chunk stores and their indexes;
- pictures;
- web pages and documents.

A delivery object is immutable and content-addressed. A client fetches it with a plain HTTPS GET, may ask for a
range of it, and may cache it forever. No registry protocol is on a client's path.

## The rule that connects them

- A delivery object is produced from an intermediate artifact by a named step.
- It carries the same content address as the bytes that the step recorded in the registry.
- It can always be made again from the record, bit for bit.

So delivery storage is a cache of derivations, and the registry is the record. Losing delivery storage loses
nothing that can't be rebuilt. Losing the record loses the work.

Saving is still publishing, and it's two steps. The first records the build in the registry as an intermediate
artifact. The second derives the delivery objects from it and puts them in delivery storage. A person does one
thing, and there's still no separate export.

## Kinds

The set of kinds is closed and append-only. There's no range of kinds left for a caller to define, which is the
deliberate inverse of a protocol that hands out an open range. A kind names what a piece of content holds,
whichever class it's kept in.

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
  of casync—the chunker, the index, and the hash—are in `contrib/fz/src/casync/casync_index.h`. The earlier text
  had a client fetch a manifest and blobs as from a registry. A client no longer does.
- Geometry and animation share one algebra, so a motion loop is casync in time, as chunking is casync in space.
- A quiet entity ships no per-tick state. A keyframe is committed only when it changes, and a motion blob ships
  only when its extrapolation satisfies the vis-check bit-exactly.

## Gates

| Gate                                                                                         | Planted control, which must fail                 |
| -------------------------------------------------------------------------------------------- | ------------------------------------------------ |
| The SHA-512/256 of a delivery object's bytes is the digest in its key                        | An object with one flipped byte is refused by the client |
| Every delivery object has a recorded intermediate artifact and a step that makes it again bit for bit | An orphan object with no record fails    |
| The client makes no registry request                                                         | A planted registry fetch is caught by the scan   |
| A write to delivery storage without the grant is refused                                     | With the grant check removed, the write lands    |
