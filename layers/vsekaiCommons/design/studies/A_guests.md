# A: guest repositories, Unidot, common guest contract, FNV audit, BLAKE3

Read-only study, 2026-12-23. Clones in WSL home `~/study_server_clones/` (not /mnt/c):
common-guest 9ffd906, guest-runtime e093f7d, voice-guest 3542049, scene-bake-guest 00a3bd4,
usd-guest fb960c0, fabric-zone-guest 1b2ef48, udon2godot 938e07c. Helper files beside this one:
clone.sh, search.sh, fnv_tree.txt (raw hits, fork paths, both refs), fnv_rest.txt (rest of tree).

## 1. Repositories named *guest* (49)
See repos.tsv rows. Licence column corrections:
- interactor-avbd-guest: NOASSERTION -> LICENSE is MIT text (c) 2026 K. S. Ernest (iFire) Lee.
- interactor-fabric-zone-guest: NOASSERTION -> LICENSE is MIT text (Godot contributors, Linietsky/Manzur, iFire).
- interactor-guest-cnode: None -> no root LICENSE (API 404); root has LICENSES/ and REUSE.toml (not read); default branch dev/cnode-host.
- interactor-scene-bake-guest: MIT; CITATION.cff says MIT and Apache-2.0; LICENSES/ has both.
Private: interactor-gnm-guest, interactor-hair-cards-guest, interactor-rotator-guest. Archived: interactor-mojo-guest.

## 2. Unidot guest: NOT FOUND
Code search org:V-Sekai-fire: unidot 5 hits (format.sh x2, slug_kernels.sgd x2, interactor-persona-frontier/docs/stack.md:72 history table);
unitypackage 3 (guidpack-yamlld README + script, rfds/rfd/2396); VRCAvatarDescriptor 0; vrchat 45 (no converter).
Local grep of scene-bake, usd, fabric-zone clones for unidot|unitypackage|VRCAvatarDescriptor|vrchat|vrcsdk|unity: 0 files each.
Branches: scene-bake main, dev/llvm-hosts; usd main, dev/add-prek, dev/usd-materials-subsets, dev/usd-write-mesh, feat/blend-shapes;
fabric-zone main, feat/ca-and-transport, feat/cancel-superseded-runs, feat/transport-controls, feat/transport-in-guest; udon2godot main, rect-transform-canvas.
Only default branches read.

Nearest things:
- udon2godot (BSD-2-Clause, fireflyk64): UdonSharp .cs -> SafeGDScript .sgd; Unity asset folder -> Godot project (.tscn) through unidot_importer
  run headless (`godot --headless --editor -- --unidot-import <dir> --unidot-text-scenes`, README.md:117-135). unidot not vendored:
  scripts/setup_deps.sh:58 clones fireflyk64/unidot_importer branch udon-integration into refs/. Unity -> Godot ONLY. Cannot make a VRChat upload.
- interactor-scene-bake-guest: .gdcalls (GTAP) <-> .scn (RSRC/RSCC), gdcalls -> GDScript. `nix run . < in > out`. Host scene-bake + scene-guest.elf in
  libriscv (AOT to C); own GPU syscalls 470-474, does not run in godot-sandbox. Pins: godot-4-8-stable 6b1d992, libriscv 4e3f80f, slang 2026.24.2. No Unity/glTF/VRM.
- guidpack-yamlld (Apache-2.0, Python): .unitypackage <-> YAML-LD, tar bytes exact. Container only; knows no VRC descriptor; converts nothing from Godot.
- interactor-usd-guest (MIT): usdz/loose USD -> packed arrays; writes curves, clips, meshes back. No Unity.

## 3. Contracts
### contract-guest-common-guest (all 12 files read)
Three sources only; no ECALLs, memory model or entry point (those are guest-runtime's).
- guest/common/blake3.h (216 lines): in-house, reference structure (comment 10-13), MIT (repo), portable C++ header, no SIMD, hash mode only.
  API: blake3::Ctx{reset; update(const void*, size_t); std::string hex() const} (112-174), blake3::hex(data,n) (210). Hex output only; no raw bytes,
  keyed, derive-key or XOF. No test vectors in repo. Needs <string>, <cstring>.
- guest/common/mesh_wire.h (92): +Y up, right-handed, metres. vertices Float32 3N; triangles Int32 3F CCW; loops [n, len0, i..]; curves
  [n, per curve np, closed, knot0, knot1, np*(pos3,in3,out3)] CURVE_HEADER=4 CURVE_POINT=9 (34-35); knots KNOT_STRIDE=15 (36).
  validate 47, encode_loops 66, decode_loops 76. No magic, no version. Host side project/util/mesh_wire.gd is not in this repo.
- guest/common/hf_geom.{h,cpp}: triangle BVH, closest point, two-sided ray; SPDX Apache-2.0 OR MIT.
### contract-guest-runtime
- ECALLs: GAME_API_BASE 500; ECALL_PRINT 500 .. ECALL_ARRAY_WINDOW 567, ECALL_LAST 568; a7 + ecall (vendor/sandbox-api/docker/api/syscalls.h:2-153,163-164).
- Entry: main() does ADD_API_FUNCTION(...) then halt(); vmcall returns via fast_exit (guest/main.cpp:384-397, api.cpp:25-52, api.hpp:136).
- .sandbox_variant section, Variant size check (api.cpp:20).
- rv64gc no V, lp64d, static, -O3 gnu++23, double Variant (cmake/guest_runtime.cmake:31-33; vendor/sandbox-api/cmake/CMakeLists.txt:20,63-67,165).
- malloc/mem*/str* --wrap onto host syscalls (CMakeLists.txt:136-138); 16 MiB view per memory syscall; no files.
- Pump: NONE 0 WAIT_GPU 1 READ 2 UPLOAD 3 COOP 4 DONE 5 ERROR 6 (guest/pump/pump.h).
- Vendored: godot-sandbox 638592b BSD-3-Clause; Godot core subset MIT (hashfuncs.h has djb2 51-78, murmur3 100-111).
- NOT the FlowRV ABI (rv64imac lp64 -nostdlib).
### interactor-voice-guest
- Calls: voice_open, voice_encode_frame(pcm), voice_decode_packet(packet), voice_stats (guest/main.cpp:67-74).
- 48 kHz mono, 960 int16 per 20 ms frame (src/voice_codec.h:11-16). Packet = u16 LE sequence + Opus; max 4002 (voice_codec.cpp:60-63).
- Decode: gap=seq-expected; >=0x8000 late; else concealed frames (last from FEC, others PLC), max 7, then own (voice_codec.cpp:94-130).
- Encoder: 128 kbit/s, complexity 10, SIGNAL_MUSIC, in-band FEC, 10% loss (26-34).
- Opus 1.6.1 float, from engine fork thirdparty/opus_speech, BSD-3-Clause (CITATION.cff:11-19). Repo MIT.
- Build: RISCV64_SYSROOT=... [PRECISION=single|double] ./build.sh. Tests: Lean package (tests/Main.lean), harness.gd [--control],
  tests/gate_voice_loopback.gd --control=corrupt|frame_size; workflows guest.yml, tests.yml.

## 4. FNV audit
Other repos: none in common-guest, guest-runtime, voice-guest, scene-bake, usd, udon2godot; fabric-zone only thirdparty/zstd/common/xxhash.h:70 (comment).
This tree: hit sets identical on origin/main and spatial-fabric-version-003. Zero in spatial_fabric (sample.msf:1 is base64), workloads,
islandauthority, layers, gates, contrib/fz; no client/. No flow/, fdbclient/, fdbrpc/ in the tree, so no upstream hits.
MISTYPED BASIS 1469598103934665603 at NetphysMerge.h:166, NetphysNodeId.h:30, ghost_replay_proof.cpp:74, guests/avbd/guest/page_main.c:45.

Stored / wire / identity:
- guests/avbd/guest/avbd_contacts_host.cpp:266-290 cube_mix/cube_digest; guests/avbd/lean/Cube/Engine.lean:776-781. State doubles; FNV prime,
  splitmix seed, h^h>>29. u64 in NPO1 frame (Engine.lean:961-966, EmitCheck.lean:5-9) -> NetphysCore.h:551 -> FDB WORLD_SNAPSHOT value
  (netphysd_main.cpp:2203, 1643; key_inventory.tsv:8). Ghost/owner compare (netphysd_main.cpp:669). BLAKE3: all stored digests change; frame
  shape unchanged if u64 kept; ELF rebuild; no pinned digest found. Forwarding to browsers not verified.
- fdbserver/netphys/NetphysNodeId.h:30-34 (netphysd_main.cpp:740): MACHINE_ID text -> lease owner id. Owner id changes once at upgrade.
- fdbserver/netphys/tools/physics_toss_test.py:46-52: same mix, printed.
Test fingerprints / in-memory:
- NetphysMerge.h:164-179 canonicalDigest: equality only (merge_differential.cpp:123-124, throw_across_proof.cpp:56). Nothing to regenerate.
- ghost_replay_proof.cpp:72-82: test-only.
- proximity_differential.cpp:48,65: PROXIMITY_VECTOR_HASH 11717513244170473300 (:14, :95); page mirror in another repo.
- vischeck_differential.cpp:53,68,71: VISCHECK_VECTOR_HASH 15741601225996403194 (:18, :93); VisCheck.lean:171-177, 205-211.
- scaling_differential.cpp:29-32,118,169: SCALING_FOLD 4314917571088352825 (:32, :253); VisCheck.lean:256,277,282-284.
- server_gauges_proof.cpp:224-229: pinned 0x052e2b0af364c8de.
- guests/microcKernel/host/common.h:29-36 fnv1a; MicroCKernel.lean:127-131; GuestRVEmit.lean:123-124,212; Emit.lean:35; TickLanesEmit.lean:38;
  callers cpu_main.c:80-87, tick_lanes_main.c:95-143, guestrv_cpu.c:88-89, guestrv_flowrv.cpp:88-89, vk_run.c:402. Gold emitted by Lean, not tracked.
- guests/avbd/guest/page_main.c:39-47: selftest print.
- editor/src/clothing/drape.js:9-14 (cache keys), editor/src/dynamics/cache.js:10-14 (cache file signature),
  editor/src/hair-studio/alembicExport.ts:84-117 (16-byte Ogawa content key).
Other ad-hoc hashes: world.hpp:96, world.cpp:2003 (golden-ratio multiply), udp.cpp:53-57 (splitmix finaliser), web/app.js:173 (fmix32),
common.h:25-26 generateWord, netphys_authority_core.h:105 xorshift seed; splitmix RNGs. No djb2/crc/xxhash first-party. Sha256.h exists.

## 5. BLAKE3
None in this tree (git grep -il blake3, both refs). Only implementation in the org: contract-guest-common-guest/guest/common/blake3.h
(code search filename:blake3 = 1 file). usd-guest includes it. No Lean, no Rust. Plain `blake3` search hit the rate limit and was not rerun.
Reuse: (a) host C++: the header as-is plus raw/u64 output and known-answer vectors; alternative official BLAKE3 C as a new flake pin.
(b) rv64imac guest: same header after a C port or cut (drop std::string, add digest(uint8_t[32]), supply memcpy). Lean goldens need a Lean BLAKE3.

## 6. Smallest step
gates/no-fnv.sh: git grep -nIiE over the fork paths for
`\bfnv|1099511628211|14695981039346656037|1469598103934665603|cbf29ce484222325|0x0*100000001b3\b|2166136261|16777619|811c9dc5|0x0*1000193\b`,
excluding thirdparty, doctest.h, spatial_fabric/corpus, *.lock, itself; shrinking allowlist of the current 80 lines.
Controls: prime without the name; name without a constant; mistyped basis; a thirdparty file that must NOT fail.
First replacement: canonicalDigest (NetphysMerge.h:164-179), equality only; needs host blake3.h with u64 output and a known-answer check
with a flipped-constant control. Then server_gauges_proof.cpp:224. cube_digest last.
