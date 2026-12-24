# Storage

This page covers where content is kept: the registry that is the record, the object storage that delivers,
what the code does today, what is open, and what it would take. Read [content format](content_format.md)
first, for the two classes and the rule that connects them.

> Decided, not yet built. Nothing in the tree speaks to a registry, and no client fetches a delivery object.

## The registry

Intermediate artifacts are kept in an OCI registry that the organisation controls. Tools and pipelines reach it
with ORAS. A participant's client and a browser never do.

## Delivery storage

Delivery objects are kept in object storage that speaks the S3 interface. For the deployment, that's the
deployment's object storage: the storage that is provided with the platform the front door and the documents
are already deployed on.

- The interface is the contract, not the provider. Anything that speaks it can take its place, including
  storage that the organisation hosts itself.
- This is a hosted dependency, chosen on purpose, beside the standing rule that the work depends on no
  third-party service. What keeps the rule's intent is the rule that connects the two classes: every delivery
  object can be made again from the registry's record. So delivery storage holds nothing that can't be rebuilt,
  and it can be replaced.
- Only the publishing step writes to delivery storage, under a grant. A client never writes to it directly.
- A client reads it with a plain HTTPS GET. The client and the editor fetch delivery objects this way and never
  speak the registry protocol. Engine packages and guest packages stay intermediate, in the registry.

## What the code does today

- Nothing in the tree calls ORAS or speaks the registry protocol: not the authority, not the client, and not
  the editor.
- casync's pure parts are in `contrib/fz/src/casync/casync_index.h`, and a gated tool checks them.
- `FdbChunkStore` (`contrib/fz/src/casync/casync_fdb.h`) keeps chunks in FoundationDB rows under their
  SHA-512/256 digests. It's a chunk store, not an object store with the S3 interface. It's built only when
  `FZ_BUILD_CASYNC` is on, which is off.
- `Fetch` (`contrib/fz/src/casync/casync.h`) asks a peer for chunks as messages on the transport's asset
  channel. That's neither a registry nor a plain GET.
- The client fetches the certificate hash over HTTP. A tool of the client fetches one avatar file by a plain
  GET from a repository's file host, pinned to a commit, and checks its SHA-256 (`client/tools/fetch_mire_avatar.gd`).
  That's the shape of a delivery fetch, from a place that isn't delivery storage.
- The editor's web server serves its library objects at `/library/<sha256>` from its own disk, or through a
  signed GET against a bucket with the S3 interface.
- The flake fetches the engine files and the physics guest from release pages by URL, checked against a hash.
- `layers/` holds the documentation tooling and the Commons layer. No layer there is object storage, so
  nothing in the tree fits as storage with the S3 interface backed by FoundationDB. `FdbChunkStore` is the
  nearest piece.

## Where the code differs from the decision

No code was changed for this page. These are defects against the decision:

- `editor/deploy/bucket.mjs`, lines 18 to 20: the bucket's endpoint is fixed in code to the storage of another
  platform, so the editor's server can't read the deployment's object storage. `editor/deploy/web.mjs`, lines
  126 and 127, turns that path on by an environment variable named for that platform.
- `editor/scripts/bake-library.mjs`, lines 3 to 8 and 27 to 37: the web image is built by downloading an OCI
  image from a release page and unpacking its blobs to disk. An OCI image as the source is right for an
  intermediate artifact. It isn't pulled from a registry with ORAS, and the delivery objects land on the web
  server's disk, not in delivery storage.
- `flake.nix`, lines 601 and 846: engine files and the guest ELF come from release pages, not from a registry
  through ORAS. They're pinned by hash, so this is a difference of store, not of safety.
- `contrib/fz/src/casync/casync.h`, lines 40 to 49, and `casync.cpp`, lines 159 to 194: chunks are delivered
  as messages on the transport, not as objects fetched by GET.
- `client/tools/fetch_mire_avatar.gd`, lines 23 to 28: the avatar comes from a repository's file host, with no
  record in a registry that it could be made again from.
- The content format page's earlier text said that chunks are fetched over HTTP/3 from `FdbChunkStore`. No code does that.

## Open

Each has a recommendation. None is decided.

- Where the line falls for a build that a person shares. Recommended: the editable source, which is the
  operation tree and the script graph, is intermediate, and the baked result that other people load is
  delivery.
- Whether casync chunks and indexes are delivery objects. Recommended: yes, because a chunk store is a natural
  fit for a plain GET. Also push the index to the registry as an artifact, so that the record names every chunk
  that a delivery needs.
- How a [content address](content_format.md#the-content-address) maps to an object key. Recommended:
  `sha512-256/<first two hex digits>/<digest in hex>`, for a chunk and for an index alike. A blob that an OCI
  artifact already names keeps its SHA-256 as the registry's own name for it, and that name isn't a content
  address. No delivery object of content is keyed by BLAKE3. Pictures, web pages, and documents aren't chunked
  today, and how they're keyed is open.
- The layout of buckets, and public or signed access. Recommended: one bucket for public objects, read by
  anyone, and one for objects with terms, read only through a signed address.
- How the terms and the limits on giving an [inventory](inventory.md) entry are enforced when delivery is a
  plain GET. Proposed, not decided: a signed address that expires, issued to a session that holds the entry; or
  a key for each object, given with the entry. The first needs nothing in the client beyond the fetch.
- What serves delivery objects on a desk, for local sessions and for the gates. The gates must not need the
  network. Recommended: a plain directory with the same key layout, behind the same fetch code, and a local
  stand-in for the S3 interface only where a gate checks a write or a grant.
- What delivery costs, and what leaving the platform's storage costs. Unknown, and to be measured.
- Whether object storage of our own, backed by FoundationDB, is wanted later.
- Which registry holds the record, and where it runs.

## What it would take

1. Create the bucket and its credentials. This is an action on the organisation's account with the platform, to be
   done by the account's owner or with them. The credentials go to a secret store and never into the tree.
   The command, which wasn't run and whose options should be checked against the tool's own help first:

   ```
   fly storage create --app <app> --name <bucket>
   ```

2. Write the publishing step: from an artifact in the registry to objects in delivery storage, with the record
   of which artifact and which step made each object.
3. Write the fetch in the client: a GET by key, a check of the bytes against the key, and a refusal when they
   differ.
4. Build the four gates of [content format](content_format.md#gates), with a local directory behind them.
5. Move the editor's library and the engine and guest packages to the two stores, and close the defects above.
