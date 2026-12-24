# BLAKE3

`blake3.h` is the BLAKE3 hash mode as one portable C++ header: streaming, single-threaded, no SIMD. It is the
digest this tree uses wherever a format's own specification does not fix another one
(`layers/vsekaiCommons/design/hashing.md`).

## Where it came from

`guest/common/blake3.h` of `V-Sekai-fire/contract-guest-common-guest`, at commit
`9ffd906d14a6773fedb6b00a269baf464cde7a89`. That repository's licence is MIT, and `LICENSE` here is its licence
file, byte for byte. The header there follows the structure of the BLAKE3 reference implementation
(https://github.com/BLAKE3-team/BLAKE3), as its opening comment says.

`blake3.h` here is that file with `patches/0001-raw-digest-and-freestanding.patch` applied:

- `Ctx::digest` and `blake3::digest` give the 32 bytes of the digest. The header had only the hex form.
- `Ctx::digest_u64` and `blake3::digest_u64` give the digest's first 8 bytes as a little-endian number.
- With `BLAKE3_FREESTANDING` defined the header reads only `<stddef.h>` and `<stdint.h>`, and leaves out the
  `std::string` form, so a freestanding `rv64imac` guest written in C++ can include it. The guest supplies
  `memcpy`. A guest written in C can't include it; it needs a C port, which isn't here.
- One cast, so that the header compiles with `-Wextra -Werror`.

The digest is unchanged: the header gave every known answer below before the patch's additions and gives them
after.

## The check

`test/test_vectors.json` is `test_vectors/test_vectors.json` of the BLAKE3 reference repository at commit
`3d2992d47ca48a023da9f20dd458d1dadc3ab895` (tag `1.8.9`), byte for byte. That repository releases its work
under CC0 1.0, or alternatively Apache 2.0 (or Apache 2.0 with LLVM exceptions); `test/LICENSE_CC0` and
`test/LICENSE_A2` are its files of those names. Each of its 35 cases is an input length from 0 to 102400 bytes
and the output for an input of the repeating bytes 0, 1, ..., 250.

`test/blake3_known_answers.cpp` hashes each case's input three ways (at once, in uneven pieces, a byte at a
time) and compares the raw bytes, the hex and the 64-bit number with the file's digest. In the same run it
changes one bit of an expected digest, three times over, and each must be seen as a failure.
`test/freestanding_guest.cpp` is the header compiled and linked as a freestanding `rv64imac` guest; it isn't
run. The two files under `test/` that end in `.cpp` are this repository's, under Apache 2.0.

```bash
nix build .#blake3_known_answers
result/bin/blake3_known_answers result/share/blake3/test_vectors.json
```

`gates/no_fnv.sh` runs it, and runs it again on a copy of the file with one bit changed, which must fail.
