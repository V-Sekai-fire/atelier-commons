# Storage

This page covers where things are kept: object storage for content, releases for programs, what the code does
today, what is open, and what it would take. Read [content format](content_format.md) first.

> Decided. Releases are in use. Object storage for content isn't built: no client fetches from it.

## Object storage

Content is kept in object storage that speaks the S3 interface. For the deployment, that's the storage that is
provided with the platform the front door and the documents are already deployed on.

- The interface is the contract, not the provider. Anything that speaks it can take its place, including
  storage that the organisation hosts itself.
- This is a hosted dependency, chosen on purpose, beside the standing rule that the work depends on no
  third-party service. It holds the only copy of some sources, so it isn't a cache that can be thrown away. See
  [Saving is publishing](content_format.md#saving-is-publishing).
- Only the publishing step writes to it, under a grant. A client never writes to it directly, and reads it with
  a plain HTTPS GET.

## Releases

A program is published as files on a release of its source repository. The engine that the client runs on, the
physics guest, and the scene exporter are published this way.

- The tag names the source: `v0.0.0-<commit time in UTC>-<first 12 digits of the commit>`, on that commit.
- A program is attached as it is. A folder becomes one `.tar.gz`, made so that the same input gives the same
  bytes: names sorted, one fixed time, no owner.
- Three files go with it: a build note with the source commits, the compiler, and the flags; the SHA-256 of
  every file; and the licenses of everything in the build.
- The release is made as a draft. It's published only when the host's own checksums equal those in the list.
- A published file is never replaced. A new build is a new tag.
- Whoever uses it pins it by hash, as the flake does. So a file that changed on the host is refused.
- A release of a private repository is private too. A file can be at most 2 GiB.

## What the code does today

- The flake fetches the engine files and the physics guest from releases, each checked against a hash.
- casync's pure parts are in `contrib/fz/src/casync/casync_index.h`, and a gated tool checks them.
- `FdbChunkStore` (`contrib/fz/src/casync/casync_fdb.h`) keeps chunks in FoundationDB rows under their
  SHA-512/256 digests. It doesn't have the S3 interface. It's built only when `FZ_BUILD_CASYNC` is on, which is
  off.
- `Fetch` (`contrib/fz/src/casync/casync.h`) asks a peer for chunks as messages on the transport's asset
  channel, not by a plain GET.
- A tool of the client fetches one avatar file by a plain GET from a repository's file host, pinned to a commit,
  and checks its SHA-256 (`client/tools/fetch_mire_avatar.gd`).
- The editor's web server serves its library objects at `/library/<sha256>` from its own disk, or through a
  signed GET against a bucket with the S3 interface.

## Where the code differs from the decision

- `editor/deploy/bucket.mjs`, lines 18 to 20: the bucket's endpoint is fixed in code to the storage of another
  platform. `editor/deploy/web.mjs`, lines 126 and 127, turns that path on by an environment variable named for
  that platform.
- `editor/scripts/bake-library.mjs`, lines 3 to 8 and 27 to 37: the web image is built from an OCI image that is
  attached to a release. The place is right. The file should be a plain archive, and its objects should land in
  object storage and not on the web server's disk.
- `contrib/fz/src/casync/casync.h`, lines 40 to 49, and `casync.cpp`, lines 159 to 194: chunks are delivered
  as messages on the transport, not as objects fetched by GET.

## Open

Each has a recommendation. None is decided.

- Where the second copy of sources is kept. Recommended: a second bucket with another provider, or a disk that
  the organisation owns, written by the same publishing step.
- How a [content address](content_format.md#the-content-address) maps to an object key. Recommended:
  `sha512-256/<first two hex digits>/<digest in hex>`, for a chunk and for an index alike. No content is keyed by
  BLAKE3. Pictures, web pages, and documents aren't chunked today, and how they're keyed is open.
- The layout of buckets, and public or signed access. Recommended: one bucket for public objects, read by
  anyone, and one for objects with terms, read only through a signed address.
- How the terms and the limits on giving an [inventory](inventory.md) entry are enforced when content is
  read by a plain GET. Proposed, not decided: a signed address that expires, issued to a session that holds the entry; or
  a key for each object, given with the entry. The first needs nothing in the client beyond the fetch.
- What serves content on a desk, for local sessions and for the gates. The gates must not need the
  network. Recommended: a plain directory with the same key layout, behind the same fetch code, and a local
  stand-in for the S3 interface only where a gate checks a write or a grant.
- What object storage costs, and what leaving the platform's storage costs. Unknown, and to be measured.
- Whether object storage of our own, backed by FoundationDB, is wanted later.

## What it would take

1. Create the bucket and its credentials. This is an action on the organisation's account with the platform, to be
   done by the account's owner or with them. The credentials go to a secret store and never into the tree.
   The command, which wasn't run and whose options should be checked against the tool's own help first:

   ```
   fly storage create --app <app> --name <bucket>
   ```

2. Write the publishing step: the source and the baked objects to object storage, with the record of which
   source and which step made each object, and the second copy of the source.
3. Write the fetch in the client: a GET by key, a check of the bytes against the key, and a refusal when they
   differ.
4. Build the gates of [content format](content_format.md#gates), with a local directory behind them.
5. Move the editor's library to object storage, and close the defects above.
