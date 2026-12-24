# Content format

This page covers the content face: what an artifact is and how a client fetches one. Read
[PROTOCOL.md](PROTOCOL.md) first.

## The content artifact format

The content artifact format is the "share" half of building and sharing, and the transport for geometry and
assets. An artifact is an OCI object, pushed with ORAS, whose blobs are casync chunks hashed with SHA-512/256.
The chunks are stored in `FdbChunkStore` and fetched over HTTP/3. One content face carries assets, the engine
image, and motion loops alike. The set of kinds is closed and append-only. There's no range of kinds left for a
caller to define, which is the deliberate inverse of a protocol that hands out an open range.

| Kind     | What it holds                                                                              |
| -------- | ------------------------------------------------------------------------------------------ |
| `avatar` | A VRM avatar. Its MToon materials are the baseline.                                        |
| `scene`  | A world or a region of one: the start state, applied as build operations.                  |
| `build`  | A structure a player made, which is the committed result of SCULPT: an operation tree baked to glTF. |
| `motion` | A `loop × keyframes × basis` term: animation and, by the same algebra, sampled geometry.   |

- Behavior isn't a kind. It's a term with the `logic` basis inside a `build` or a `motion`. The guest is an
  inline blob in that artifact, and the term holds the SHA-512/256 digest of the guest. No `guest` kind is
  added, because the closed set forbids it, and casync deduplicates a guest that several builds share however
  it's packaged. Logic that a player wrote needs no release of a source repository.
- To fetch an artifact, a client gets the manifest and then the blobs it's missing. A client never fetches a
  chunk twice, and a changed build sends only its changed chunks again. The pure parts of casync—the chunker,
  the index, and the hash—are in `contrib/fz/src/casync/casync_index.h`.
- Geometry and animation share one algebra, so a motion loop is casync in time, as chunking is casync in space.
- A quiet entity ships no per-tick state. A keyframe is committed only when it changes, and a motion blob ships
  only when its extrapolation satisfies the vis-check bit-exactly.
