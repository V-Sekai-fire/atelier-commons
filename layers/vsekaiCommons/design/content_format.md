# Content format

This page covers the content face: what an artifact is and how a client fetches one. Read
[PROTOCOL.md](PROTOCOL.md) first.

## The content artifact format

An artifact is an OCI object, pushed with ORAS, whose blobs are casync chunks hashed with SHA-512/256. The
chunks are stored in `FdbChunkStore` and fetched over HTTP/3. The set of kinds is closed.

| Kind     | What it holds                                                                              |
| -------- | ------------------------------------------------------------------------------------------ |
| `avatar` | A VRM avatar. Its MToon materials are the baseline.                                        |
| `scene`  | A world or a region of one: the start state, applied as build operations.                  |
| `build`  | A structure a player made, which is the committed result of SCULPT: an operation tree baked to glTF. |
| `motion` | A `loop × keyframes × basis` term: animation and, by the same algebra, sampled geometry.   |

- Behavior isn't a kind. It's a term with the `logic` basis inside a `build` or a `motion`. The guest is an
  inline blob in that artifact, and the term holds the SHA-512/256 digest of the guest.
- To fetch an artifact, a client gets the manifest and then the blobs it's missing. A client never fetches a
  chunk twice, and a changed build sends only its changed chunks again. The pure parts of casync—the chunker,
  the index, and the hash—are in `contrib/fz/src/casync/casync_index.h`.
- A quiet entity ships no per-tick state. A keyframe is committed only when it changes, and a motion blob ships
  only when its extrapolation satisfies the vis-check bit-exactly.
