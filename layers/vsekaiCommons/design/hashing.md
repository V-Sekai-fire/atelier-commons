# Hashing

This page covers which digest the work uses, where it lives in the tree, which digests are fixed by another
format, and the FNV hashing that is still in the tree. Read [gate](gate.md) first.

> Decided. The scan and the BLAKE3 check are built. Replacing the FNV that is left has started; the table
> below is what remains.

## The rule

- FNV hashing isn't used. Nothing new uses it, and a change that touches an FNV hash replaces it.
- Where no format fixes a digest, the digest is BLAKE3: a key derived by hashing, an identifier, a table
  lookup, a test fingerprint. A content address isn't one of these, because the content format fixes it.
- Where another format's own specification fixes a digest, that digest stays. It's fixed by the format and
  isn't a choice made here.
- A content address is casync's SHA-512/256, as the table under
  [Digests fixed by another format](#digests-fixed-by-another-format) says. See
  [The content address](content_format.md#the-content-address).

## Where BLAKE3 lives

`contrib/blake3/blake3.h` is the BLAKE3 hash mode as one portable C++ header, with no SIMD path. It came from
the organisation's common guest contract, and `contrib/blake3/README.md` names the source commit, the licence
(MIT) and what was added:

- The digest as 32 bytes, as 64 hex digits, and as the 64-bit number of its first 8 bytes for a caller that
  keeps a 64-bit fingerprint.
- A switch, `BLAKE3_FREESTANDING`, for a freestanding `rv64imac` guest written in C++. The guest supplies
  `memcpy`.

The client has its own in GDScript, `client/cube_sandbox/blake3.gd`, for at most 1,024 bytes. It names the pieces that a
person keeps, and `client/tests/cube_sandbox/build_test.gd` holds it to the reference answers.

A guest written in C can't include the header. A C port isn't in the tree yet. A Lean model that must print the
same digest needs a BLAKE3 in Lean, which isn't in the tree either.

## Digests fixed by another format

| Digest      | Fixed by                                                                            |
| ----------- | ----------------------------------------------------------------------------------- |
| SHA-512/256 | casync: the chunk and index digests of every artifact. See [content format](content_format.md). |
| SHA-256     | Releases: the checksum of each file. See [storage](storage.md#releases).            |
| SHA-256     | WebTransport: the hash of the certificate that a browser is given. See [front door](front_door.md). |
| SHA-256     | Nix: the hashes of the flake's pinned inputs.                                       |
| SHA-1       | Git: object names, and so the commits the flake pins.                               |

The common guest contract of the prior art names its guests by digests of its own. See
[the common guest contract](prior_art_guests.md#the-common-guest-contract). This page hasn't been checked
against it.

Content is addressed in two ways in the tree: rows keyed by SHA-256 for a stored guest, and the chunker with
SHA-512/256 for the content format. The content format's way stands for artifacts.

## The gate

`gates/no_fnv.sh` has two parts.

The scan reads every tracked file that is first-party and counts the lines that name FNV or carry one of its
constants. The constants are the 32-bit and 64-bit offset bases and primes, in decimal and in hexadecimal, and
the 64-bit basis with its last digit missing. Four places in the tree use that mistyped basis, and a scan for
the standard constants alone would miss them.

`gates/no_fnv_allowlist.tsv` lists the files that still have FNV, each with its count of lines. The list only
shrinks. The scan fails in each of these cases:

- A file has FNV and isn't listed.
- A listed file has more lines than listed.
- A listed file has fewer lines than listed. The change that replaced the site lowers the line too, so the
  site can't grow back.

These aren't scanned: third-party directories (`thirdparty`, `third_party`), lock files, the recorded answers
under `fdbserver/spatial_fabric/corpus`, the BLAKE3 known answers, these design pages, and the gate's own
files. The run prints the list.

The second part builds `contrib/blake3/test/blake3_known_answers.cpp` and runs the header against the BLAKE3
reference repository's known answers: 35 inputs from 0 to 102400 bytes, on both sides of each chunk boundary.
The build also links the header as a freestanding `rv64imac` guest.

| Gate                                                              | Planted control, which must fail                    |
| ----------------------------------------------------------------- | --------------------------------------------------- |
| No first-party file has FNV beyond the allowlist                  | A constant with no name; a name with no constant; the mistyped basis; a new file; a count that rises |
| Third-party code isn't counted                                    | FNV planted in a third-party directory fails the scan |
| The header gives every known answer, as bytes, as hex and as a number | One changed bit in an expected digest is accepted |

## What has been replaced

`canonicalDigest` in `fdbserver/netphys/NetphysMerge.h`, the digest of a body set that two test tools compare
in memory, is BLAKE3. Nothing stored and nothing pinned moved with it.

The world digest in `fdbserver/netphys/tools/ghost_replay_proof.cpp`, which one test tool compares in memory, is
BLAKE3 too.

A machine's text becomes its lease owner id through BLAKE3, in `fdbserver/netphys/NetphysNodeId.h`. Every such id changes
once, at the upgrade: a lease held under the old id lapses and is taken again. An id that `NETPHYSD_NODE_ID` gives
doesn't change.

## The FNV that is left

The scan counts 78 lines in 22 files. The table is in the order they should be replaced: first what moves
nothing, last what moves stored data.

| Site | What the hash is | What replacing it changes |
| --- | --- | --- |
| `guests/avbd/guest/page_main.c` | A value a self-test prints, which two builds must agree on | The printed value. Needs BLAKE3 in C |
| `fdbserver/netphys/tools/server_gauges_proof.cpp` | The pinned fingerprint of a 448-byte record | One pinned constant in the same file |
| `fdbserver/netphys/tools/proximity_differential.cpp` | The pinned fingerprint of the proximity vectors | One pinned constant, and the same fingerprint in a page kept in another repository |
| `fdbserver/netphys/tools/vischeck_differential.cpp`, `scaling_differential.cpp`, and `guests/microcKernel/lean/VisCheck.lean` | The pinned fingerprints of the visibility vectors and the scaling fold | Three pinned constants and their Lean mirror. Needs BLAKE3 in Lean |
| `guests/microcKernel/host/common.h`, its five callers, and four Lean files | The hash of the kernel's output, which the Lean model prints as gold | The C hash, its Lean definition and every gold value the model prints. Needs BLAKE3 in C and in Lean |
| The cube digest: `guests/avbd/guest/avbd_contacts_host.cpp`, `guests/avbd/lean/Cube/Engine.lean`, and `fdbserver/netphys/tools/physics_toss_test.py` | The state digest in every frame the guest writes, kept in each world snapshot and compared between owner and ghost | Every stored digest changes, and the guest is rebuilt. The frame's shape stays if the digest stays 64 bits. Needs BLAKE3 in the guest and in Lean |

Three files under `editor/` also use FNV: a cache key, a cache file's signature, and a content key in an
exported file. The editor is a project of its own, with its own licence, gate and rules. Those three are
listed in the allowlist as outside the ban unless it's extended to the editor, and the scan still stops a
fourth.
