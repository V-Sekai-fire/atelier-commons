# study_engine notes (read-only study, 2026-12-23/24)

Nothing was changed in any repository. All six repositories read are public, so no token was used after the
first metadata call. Sources: raw.githubusercontent.com at the named refs, the GitHub API, and a bare
partial clone of the engine at `engine.git/` in this directory (trial merges with `git merge-tree
--write-tree`, no checkout, nothing pushed). "Not checked" marks what was inferred, not observed.

Refs read
- engine `V-Sekai-fire/godot-4-8-stable`: pin `780382cd0c1f` (`pins/assembled-25471dd2`), `dev/speech`
  `2adfe2448825`, `dev/spatial-audio` `8bd7c05733bf`, `dev/http3` `7c4f4ab40c8e`, `dev/xr-grid` `52479da6debc`,
  `dev/4-8-main` `7d1b2084bae9`, 4.8-stable `6b1d9928daae` ("Bump version to 4.8-stable").
- client `V-Sekai-fire/hidama-cube-sandbox` main `30719286df21`.
- `V-Sekai-fire/interactor-voice-guest` main `35420490ead0` (MIT).
- `V-Sekai/godot-speech` main `66ca7433bae5` (MIT, archived).
- `V-Sekai-fire/entities-godot` `archived/lasso` `f7bf876a18` (module MIT).
- `V-Sekai/interaction_system` master `497f73285e52` (MIT); `V-Sekai/canvas_plane` branch `interaction_system` (MIT).
- `V-Sekai-fire/godot-vrm` main `dfadba0dfb11` (MIT; v2.1.1).

## 1. Engine

Pin: `flake.nix:577-581` on origin/main: `rev = 780382cd0c1f1ab873a8af5a150882c0aba754ee`. It is ONE commit on
top of base `0bac82758e` (upstream master of 2026-10-29 + 4 fork commits), touching 87 files (mono, scripts,
CI, a few thirdparty patches, flake files). `git ls-tree pin modules/` has no `http3`, no `sandbox`, no
`speech`; `thirdparty/` has no picoquic. So the pinned source has NO WebTransport peer, despite
`guests/README.md:12-16` describing an assembly that merged `dev/http3` (the README itself says, lines 26-31,
the vendored tree predates part of its recipe).

Branch geometry (all dev branches were rebased onto 4.8-stable `6b1d9928`, which is 613 upstream commits
after the pin's merge base `7be59b463a`):

| branch | head | merge base with pin | ahead / behind pin | own commits over 4.8-stable | files vs 4.8-stable |
|---|---|---|---|---|---|
| dev/speech | 2adfe244 (2026-12-15) | 7be59b463a (2026-10-29) | 659 / 5 | 46 | 2337 (+2.27 M lines) |
| dev/spatial-audio | 8bd7c057 (2026-12-15) | 7be59b463a | 637 / 5 | 24 | 678 (+215 k lines) |
| dev/http3 | 7c4f4ab4 (2026-12-15) | 7be59b463a | 618 / 5 | 5 | 207 (+110 k lines) |
| dev/xr-grid | 52479da6 | 7be59b463a | 632 / 5 | 19 | 101 |

What each adds (saved lists: `diff_speech.txt`, `diff_spatial-audio.txt`, `diff_http3.txt`, `diff_xr-grid.txt`):
- dev/speech: `modules/speech/` (54 files; subrepo of V-Sekai/godot-speech @1817c066, `.gitrepo:7-9`),
  `thirdparty/AEC3` (1689), `thirdparty/opus_speech` (400, Opus 1.6.1), `thirdparty/libsamplerate` (89, 0.2.2),
  `thirdparty/rnnoise` (85, 0.2), `thirdparty/jitter_buffer` (11, Lean sources only; not compiled by SCsub),
  plus `modules/gltf/gltf_template_convert.h`, `tests/test_tools.h`, `tests/core/object/test_gdtype.cpp`, CI.
  No core engine file is changed.
- dev/spatial-audio: NOT a module. `servers/resonance_audio/` (15 files), `servers/audio/spatial_audio_server.{h,cpp}`,
  edits to `servers/audio/audio_server.{h,cpp}`, `audio_server_enums.h`, `audio_bus_layout.{h,cpp}`,
  `scene/3d/audio_stream_player_3d.{h,cpp}`, `scene/3d/camera_3d.cpp`, `main/main.cpp`,
  `servers/register_server_types.cpp`, `servers/SCsub`, `core/math/probe_octree.h`, `drivers/metal/SCsub`,
  docs; `thirdparty/resonanceaudio` (278), `thirdparty/eigen` (351), `thirdparty/pffft` (6).
- dev/http3: `modules/http3/` (42), `thirdparty/picoquic` (132, 1.1.54), `thirdparty/picotls` (17),
  `thirdparty/webtransportd` (2), `core/crypto` (2), `modules/mbedtls` (2).

Script surface
- speech (`modules/speech/register_types.cpp:56-59`): `Speech` (Node), `SpeechProcessor` (Node),
  `SpeechDecoder` (RefCounted), `PlaybackStats` (RefCounted). `Speech` methods `speech.cpp:228-312`:
  `start_recording`, `end_recording`, `copy_and_clear_buffers`, `set_streaming_bus(bus)`,
  `set_audio_input_stream_player(player)`, `add_player_audio(player_id, audio_stream_player)`,
  `remove_player_audio`, `clear_all_player_audio`, `on_received_audio_packet(peer_id, sequence_id, packet)`,
  `get_speech_decoder`, `decompress_buffer`, `get_stats`, `get_playback_stats`, `attempt_to_feed_stream`;
  properties `BUFFER_DELAY_THRESHOLD`, `STREAM_STANDARD_PITCH`, `STREAM_SPEEDUP_PITCH`, `MAX_JITTER_BUFFER_SIZE`,
  `JITTER_BUFFER_SPEEDUP`, `JITTER_BUFFER_SLOWDOWN`, `DEBUG` (`speech.cpp:314-337`). `SpeechProcessor`
  (`speech_processor.cpp:47-64`): `start`, `stop`, `compress_buffer`, `decompress_buffer`, `encode_buffer`,
  `set_streaming_bus`, `set_audio_input_stream_player`, `test_process_mono_audio_frames`, `get_stats`,
  signal `speech_processed`.
- spatial-audio: `AudioServer.set_bus_type/get_bus_type`, `BUS_TYPE_CONVENTIONAL`, `BUS_TYPE_SPATIAL_3D`
  (`audio_server.cpp:1935-1936, 2018-2019`); project setting `audio/enable_spatial_audio` default true
  (`audio_server.cpp:1394`); classes `ResonanceAudioServer` (no bound methods, `resonance_audio_wrapper.h:215`),
  `ResonanceAudioRoom` (Node3D), `ResonanceAudioMaterialMap` (Resource), `ReverbProbeGI` (Node3D, `bake(from_node,
  probe_positions, ray_count=50000, max_bounces=100)`, `reverb_probe_gi.cpp:874-888`), `ReverbBakeData` (Resource `.rvbbake`).
- http3 (`modules/http3/config.py:10-17`): `QUICClient`, `QUICServer`, `WebTransportPeer`, `WebTransportClient`,
  `HTTP3Client`, `HTTP3Server`. `WebTransportPeer : MultiplayerPeer` (`web_transport_peer.h:53`), methods
  `web_transport_peer.cpp:587-600`.

Build-time needs and licences
| piece | where | licence (as the tree records it) |
|---|---|---|
| Opus 1.6.1 (with dnn/DRED sources) | thirdparty/opus_speech | BSD-3-Clause (`thirdparty/README.md:1015-1019`) |
| RNNoise 0.2 | thirdparty/rnnoise | BSD-3-Clause (`README.md:1069-1073`) |
| libsamplerate 0.2.2 | thirdparty/libsamplerate | BSD-2-Clause (`README.md:642-646`) |
| WebRTC AEC3 + abseil + jsoncpp subset | thirdparty/AEC3 | NOT FOUND as a `## AEC3` entry in thirdparty/README.md; check before shipping (WebRTC is BSD-3-Clause, abseil Apache-2.0 upstream; not checked in tree) |
| jitter_buffer (Lean) | thirdparty/jitter_buffer | MIT (`README.md:525-528`); not built |
| speech module | modules/speech | MIT (`modules/speech/LICENSE`) |
| Resonance Audio | thirdparty/resonanceaudio | Apache-2.0 (`LICENSE`); SADIE HRTF database has its own `third_party/SADIE_hrtf_database/LICENSE` (not read) |
| Eigen | thirdparty/eigen | MPL2 mainly; tree also carries COPYING.GPL/LGPL/BSD/MINPACK files: confirm only MPL2 parts are compiled |
| PFFFT | thirdparty/pffft | BSD-like (FFTPACK), see `README.txt` (not read in full) |
| picoquic 1.1.54, picotls, webtransportd codec | thirdparty | not read here |
No external downloads: everything is vendored. speech defines `WEBRTC_WIN` on Windows (`SCsub:28-29`).
ReverbProbeGI's CPU bake uses `StaticRaycaster` (the `raycast` module, embree) and `WorkerThreadPool`
(`reverb_probe_gi.cpp:220, 819-821`); its GPU path needs RenderingDevice (`#ifdef RD_ENABLED`).

Trial merges (bare clone, `git merge-tree --write-tree`)
| merge | conflicts |
|---|---|
| dev/speech + dev/spatial-audio | `.github/workflows/runner.yml` only |
| (that) + dev/http3 | `.github/CODEOWNERS` only |
| (that) + dev/xr-grid | `.github/CODEOWNERS`, `.github/workflows/runner.yml` |
| dev/speech + dev/http3 | `.github/CODEOWNERS` only |
| dev/4-8-main + (speech+spatial+http3) | `.github/workflows/{runner,web_builds,windows_builds}.yml` (4-8-main deleted them) |
| pin + dev/speech | `.github/workflows/runner.yml`, `.github/workflows/windows_builds.yml`, `thirdparty/misc/bcdec.h` |
| pin + dev/spatial-audio | `.github/workflows/runner.yml`, `thirdparty/misc/bcdec.h` |
No source file conflicts between the three feature branches; only CI metadata. Merging onto the pin pulls 613
upstream commits and has one real conflict (`thirdparty/misc/bcdec.h`) and still gives no WebTransport. The
merges were tree-level only: NOTHING WAS COMPILED, so "merges cleanly" is not "builds".
Trial commits (local objects only): speech+spatial `364655ed`, +http3 `6562e223` (files `trial_*.sha`).

The client's engine
- `hidama-cube-sandbox/flake.nix:14-30`: exported with the `V-Sekai-fire/entities-godot` release
  `v0.0.0-20261208040009-1437b1cd6e5a` (Windows editor + template, double precision, Vulkan, mingw gcc 16.2).
- That release's `windows-template-double.build-info.txt`: `modules_enabled_by_default=no
  module_sandbox_enabled=yes module_glslang_enabled=yes module_gdscript_enabled=yes module_http3_enabled=yes
  module_mbedtls_enabled=yes` -> the exported client has WebTransportPeer but NO OpenXR, NO glTF, no speech.
- `windows-editor-double.build-info.txt`: `platform=windows arch=x86_64 use_mingw=yes precision=double
  production=yes lto=none d3d12=no target=editor` (all default modules) -> the editor binary of the same
  release has http3 AND OpenXR AND glTF (inferred from flags and `modules/openxr` in the base tree; not run).
- Assembly of that release (`entities-godot@1437b1c:assembly.txt:4-10`): base 0bac8275 + double-release, glslang,
  sandbox, platform-web, webgpu-rebase, http3 `e69364d8` (an older http3 than today's `7c4f4ab4`).
- Client calls only through ClassDB (`godot/cube_sandbox/cube_sandbox_transport.gd:9,20-21,28,44,68-73,80`):
  `create_client(host, port, path)`, `get_connection_status`, `poll`, `get_available_packet_count`,
  `get_packet`, `send_datagram`, `close`; today's dev/http3 still binds `create_client` and `send_datagram`
  (`web_transport_peer.cpp:587,591`), the rest are MultiplayerPeer/PacketPeer.
- Project features: `"4.8", "Double Precision", "Forward Plus"` (`godot/project.godot:11`). No `[xr]` section.

Smallest engine with transport AND OpenXR AND speech
= 4.8-stable `6b1d9928` + dev/http3 (5 commits) + dev/speech (46 commits), i.e. `git merge dev/speech dev/http3`
with `.github/CODEOWNERS` resolved by hand (tree `38584f33`), built `precision=double`. OpenXR and glTF are
stock modules in that tree (`modules/openxr`, `modules/gltf` present on dev/speech). Spatial audio and the
lasso are NOT needed for it.
Build flags, following the release that works: `platform=windows arch=x86_64 use_mingw=yes precision=double
production=yes lto=none d3d12=no target=editor` (editor = every module, simplest), or a template with
`modules_enabled_by_default=no` plus gdscript, glslang, http3, mbedtls, openxr, speech, gltf, text_server_adv,
freetype, msdfgen (+ raycast if ReverbProbeGI CPU bake is wanted).
Build route: no scons, no llvm-mingw, no MSVC shell on the Windows PATH here (checked `which`); the route that
has produced the working binaries is the nix cross build (`pkgsCross.ucrt64`, mingw gcc 16.2) in
`entities-godot/flake.nix:107-134`, and `dev/4-8-main` now carries `flake.nix` in the engine repository.
The engine CI's own note: "MinGW takes MUCH longer to compile" and a 120 minute job timeout
(`dev/speech:.github/workflows/windows_builds.yml:20,62`).
Time: NOT MEASURED. Estimate at 4 jobs on this loaded desk: cold editor build 2 to 4 hours (stock engine
about 2,500 translation units plus about 600 for speech's Opus/AEC3/RNNoise/libsamplerate and about 150 for
picoquic); trimmed template about 1 to 1.5 hours. With spatial-audio add roughly 10 minutes (Resonance, about
100 units; Eigen is headers).

## 2. Speech (dev/speech)

Constants (`speech_processor.h:71-84`): mono, 48,000 Hz, 20 ms packets = 960 samples, 16-bit PCM (1,920 bytes
per frame), `OPUS_APPLICATION_AUDIO`. Encoder (`speech_processor.cpp:554-565`): bitrate 128,000 bit/s,
complexity 10, `OPUS_SIGNAL_MUSIC`, in-band FEC on, expected loss 10 %. -> about 320 bytes of Opus per frame,
50 frames/s.

Path
1. Capture: a mic `AudioStreamPlayer` on a bus that has an `AudioEffectCapture`
   (`set_audio_input_stream_player`, `set_streaming_bus`: `speech_processor.cpp:364-390`); read each process
   frame (`:401-441`).
2. Mix to mono, resample to 48 kHz with libsamplerate `SRC_SINC_MEDIUM_QUALITY` (`:82-107, 582`).
3. Echo cancel with WebRTC AEC3 against the reference buffer, high-pass (`:142-166, 262-276`).
4. RNNoise denoise in two 480-sample halves; its speech probability is the VAD, threshold 0.5, hangover 15
   frames (`:171-197`, `speech_processor.h:194-197`). Only VAD-active frames go on (`:197-212`).
5. Encode: `Speech::speech_processed` -> `compress_buffer_internal` -> `opus_encode` (`speech.cpp:84-116`,
   `speech_processor.h:127-151`); result stored in a ring of at most 10 packets (`speech.h:51`).
6. To script: poll `Speech.copy_and_clear_buffers()` -> Array of `{byte_array, buffer_size}`
   (`speech.cpp:363-380`). The module does NOT number packets; the script does.
7. From script: `Speech.on_received_audio_packet(peer_id, sequence_id, packet)` (`speech.cpp:584-670`); the
   speaker must first be registered with `add_player_audio(id, AudioStreamPlayer|2D|3D)` (`:533-566`), which
   gives it an `AudioStreamGenerator` at 48 kHz, bus `"VoiceOutput"`, its own `SpeechDecoder`.
8. Jitter buffer: per speaker an Array of `{packet, valid}`; gaps filled with invalid entries, late packets
   repair their slot (`:626-667`); cap 16 packets (`speech.h:92`); when longer than 12 packets the excess is
   skipped (`speech.cpp:469-476`, `speech.h:93`); EMA with k=4/16.
9. Playback: `attempt_to_feed_stream` decodes as many packets as the generator has room for and
   `push_buffer`s them; missing -> blank packet (`:730-800`).
Traps: `on_received_audio_packet` ignores a packet whose `peer_id` equals the local multiplayer id when a
scene MultiplayerPeer is set (`:586-598`); sequence arithmetic is int64 with no wrap handling (`:628-629`).

Voice guest (`interactor-voice-guest`, MIT)
- `src/voice_codec.h:11-16`: 48,000 Hz, 960 samples, 2-byte header, max packet 4,002 bytes.
- Packet = `u16` little-endian sequence + one Opus frame (`voice_codec.cpp:60-62, 98`).
- Encoder settings are byte-for-byte the engine's: 128,000 bit/s, complexity 10, MUSIC, FEC 1, loss 10
  (`voice_codec.cpp:26-34`). So Opus payloads are interchangeable in both directions.
- Decoder conceals each missing packet (uses the next packet's FEC, else PLC) and drops late/repeated ones
  (`voice_codec.h:30-36`, `voice_codec.cpp:98-128`).
- Guest calls (`guest/main.cpp:68-73`): `voice_open() -> String`, `voice_encode_frame(PackedByteArray pcm[1920])
  -> PackedByteArray packet`, `voice_decode_packet(PackedByteArray packet) -> PackedByteArray pcm (1..8 frames)`,
  `voice_stats() -> String`. ONE encoder and ONE decoder per guest instance (`main.cpp:12-13`).
- Host it expects: the godot-sandbox guest API (`#include <api.hpp>`, `ADD_API_FUNCTION`, `Variant`,
  `PackedArray`; `main.cpp:3,15-21,67-75`), built with the riscv64 sysroot toolchain and
  `contract-guest-runtime` (`README.md:11-16`, `build.sh:35-39`). It is NOT a FlowRV ECALL guest: the speech
  actor cannot host `voice.elf` as it is; `src/voice_codec.{h,cpp}` is plain C ABI and can be relinked.
V-Sekai/godot-speech (MIT, archived, head `66ca7433`): the module on dev/speech is its subrepo at `1817c066`
(`modules/speech/.gitrepo`); the two heads were not diffed. Its demo frames a packet as 24-bit sequence +
16-bit size + Opus and sends it with `send_bytes(..., TRANSFER_MODE_UNRELIABLE, 1)`
(`demo/vsk_speech/core/network_layer.gd:166-173, 189-192`).

Proposed wire (one QUIC datagram per 20 ms frame; a kind byte to be reconciled with `NetphysWire.h`, which
this study did not read)
- client -> relay: `kind:u8 | sequence:u16le | opus[<=1100]`  (the voice guest's packet behind a kind byte).
- relay -> listener: `kind:u8 | speaker:u32le | sequence:u16le | opus`.
- The relay stamps `speaker` from the session; a client never names itself (same rule as "no client-sent
  position"). No position in the voice datagram: the listener places the voice at the speaker's head from the
  tick feed it already has; the relay reads committed positions to decide halo 0.
- The relay must know: session -> speaker id, the speaker's and each listener's zone/position on the tick,
  mutes (committed rows). It does not decode, does not need the sequence (forwards it), keeps no audio.
- Client duties: unwrap u16 to a monotonic int before `on_received_audio_packet` (wraps every 21.8 minutes);
  `add_player_audio(speaker, AudioStreamPlayer3D)` when a speaker first appears; do not set the transport as
  the scene multiplayer peer (or the echo check at `speech.cpp:593` can drop packets).
- Size: 3 + ~320 bytes up, 7 + ~320 down, 50/s = about 131 kbit/s per heard speaker. Lowering the bitrate
  needs an engine edit (`speech_processor.cpp:561` is a literal) and the same edit in the guest.

## 3. Spatial audio (dev/spatial-audio)

What it is: Google Resonance Audio wired into AudioServer, plus a baked reverb-probe volume.
- "6 degrees of freedom": `Camera3D` pushes its global transform as the head (`camera_3d.cpp:212-213, 235-238`),
  each `AudioStreamPlayer3D` creates a source and pushes its global transform
  (`audio_stream_player_3d.cpp:269-290`); position and rotation of both (`resonance_audio_wrapper.h:71-90`).
- Routing: a bus marked `BUS_TYPE_SPATIAL_3D` hands each playback's buffer to
  `SpatialAudioServer::push_source_buffer` instead of mixing it, and pulls the binaural stereo result back
  (`audio_server.cpp:336-340, 475-477`). Sources are downmixed to mono (`wrapper.h:92-102`).
- Ambisonics: sources are created `kBinauralHighQuality` (`wrapper.h:52-54`), which in Resonance is the
  third-order path: 16 channels (`thirdparty/resonanceaudio/resonance_audio/base/constants_and_types.h:44,68`),
  sound-field rotation by the head, decode through SADIE HRTFs. Output is 2 channels
  (`resonance_audio_wrapper.cpp:50`: `CreateResonanceAudioApi(2, frames, sample_rate)`).
- Per source: transform, distance attenuation (engine-computed, `kNone` rolloff in Resonance), volume,
  directivity, spread, occlusion, near-field gain, room-effects gain (`wrapper.h:116-173`).
- Per listener (one, global): head transform; reflections gain; reverb = RT60 in 9 octave bands + gain
  (`wrapper.h:179-192`).
- Node types: `ResonanceAudioRoom` (room effects on/off, gains, brightness, time scale, wall material,
  `update_room_from_colliders`; `resonance_audio_room.h:35-72`), `ReverbProbeGI`, resources
  `ReverbBakeData`, `ResonanceAudioMaterialMap` (mesh material path -> one of 24 acoustic materials,
  `reverb_probe_gi.h:43-69`, `resonance_audio_material_map.h:36-68`).
- Reverb tracing is a BAKE, not per frame. `ReverbProbeGI.bake(from_node, probe_positions, ray_count=50000,
  max_bounces=100)` (`reverb_probe_gi.cpp:738-856`): collects every mesh triangle under `from_node` with a
  per-triangle acoustic material (`:54-118`); per probe shoots `ray_count` uniformly distributed rays, follows
  each up to `max_bounces`, sums the hit materials' 9-band absorption coefficients (`:196-232`); RT60 per
  band by Eyring from the mesh volume, surface area and mean absorption plus air absorption (`:260`); gain
  from the fraction of rays that stayed enclosed (`:263`). Probes are tetrahedralised (Delaunay) with a BSP
  for lookup (`:836-852`). GPU compute path first (`_bake_gpu`, `:316-735`, shader
  `servers/resonance_audio/shaders/reverb_bake.glsl`), CPU fallback on `StaticRaycaster` across the worker
  thread pool (`:795-821`). Random numbers are a PCG seeded by probe index (`:204-210`), so the CPU bake is
  repeatable for the same inputs.
- At run time, each frame the node looks up the bake at ITS OWN position (meant to be a child of the
  camera) and calls `set_reverb_properties(rt60[9], gain)` (`:120-180`): one tetrahedron lookup per frame.
- Cost: bake is O(probes x rays x bounces) = up to 5 M intersections per probe at defaults; the code prints
  its own probes/s and Mrays/s (`:773, 826`); not measured here. Per-voice run cost is Resonance's
  third-order encode + one shared binaural decode; not measured.

Split
| owner | what | why |
|---|---|---|
| server actor (beside the island authority) | per zone: `reverb description` = geometry version, AABB, probe positions, per probe RT60[9] + gain; recomputed when a build commits | same for everyone, function of committed geometry; the bake is already seeded per probe |
| server (already) | each source's head position on the tick | it is the world state |
| client | ambisonic encode of each voice at its source position, head rotation, HRTF decode, reverb lookup at own head, `set_reverb_properties` | must follow the head within a frame |
Wire: source positions = the existing tick feed, nothing new. Reverb description = one reliable message per
zone per geometry version: `zone, geometry_version, aabb (6 f32), probe_count, probe_count x (position 3 f32,
rt60 9 f32, gain f32)` = 52 bytes a probe; the client rebuilds the tetrahedra (or receives them) and fills a
`ReverbBakeData` with `set_data(...)` (`reverb_bake_data.h:57-59`).
Server-side tracer notes: the engine's tracer uses embree and a thread pool; the actor needs its own plain
ray/triangle loop cut into yielding steps, with fixed iteration order; float results must be produced by one
implementation only (the server) to stay one-seed-one-Unseed. Materials need a committed acoustic-material
id per geometric term (default: plaster smooth, the engine's default, `reverb_probe_gi.h:80`).
The "direct path, positioned and head-tracked" slice needs NO engine change: stock `AudioStreamPlayer3D` on
the generator stream already pans and attenuates by listener pose. dev/spatial-audio buys HRTF/ambisonics and
reverb.

## 4. Lasso and interaction system

C++ lasso (`entities-godot@archived/lasso`, `modules/lasso/`): `lasso.h` (89 lines), `lasso.cpp` (296),
`register_types.{h,cpp}`, `config.py`, `SCsub`, 2 doc XMLs; subrepo of `V-Sekai/lasso@bfa290d2`
(`.gitrepo`). Engine MODULE (not an extension), registered at scene level (`register_types.cpp:36-42`),
`can_build` = not `disable_3d` (`config.py:1-2`). Licence MIT, "Copyright 2022 K. S. Ernest (iFire) Lee &
V-Sekai; Copyright 2021 MMMaellon" (`modules/lasso/LICENSE`). Written on a 4.8-dev tree (`version.py`:
4.8 dev; merge base upstream 2026-10-09). Depends only on `Node3D`, `RefCounted`, `ClassDB`, `Math`.
- `LassoPoint : RefCounted` (`lasso.h:41-72`): `register_point(database, origin Node3D)`, `unregister_point`,
  `size` (default 0.3), `snapping_power` (1.0), `snapping_enabled`, `snap_locked`, `get_snap_score`, `get_origin`.
- `LassoDB : RefCounted` (`lasso.h:74-87`):
  - `calc_top_two_snapping_power(source: Transform3D, current_snap: Node, snap_max_power_increase: float,
    snap_increase_amount: float, snap_lock: bool) -> Array[LassoPoint first, LassoPoint second]`. Score per
    point (`lasso.cpp:173-186`): point in the source's frame; `power / (1 + distance) / (k + angle to -Z)`
    with k = 0.01 when the point's lateral offset is within its `size`, else 0.1; the currently snapped
    point gets a hysteresis bonus and, if locked, wins outright (`:188-197`).
  - `calc_top_redirecting_power(snapped_point: Node, viewpoint: Transform3D, redirection_direction: Vector2)
    -> Node`: joystick flick from the current target to the neighbour in that screen direction (`:214-296`).
- The same branch carries `proofs/Lasso/{InputDelivery,Mapping}.lean` (the proofs README there is the
  predictive-BVH one).
Porting onto the engine of (1): copy `modules/lasso/` into the tree; it is on by default as a module; in a
`modules_enabled_by_default=no` template add `module_lasso_enabled=yes`. No source change expected (not
compiled here). The lasso gives a ranking only; hover/press/2D delivery are the interaction system's.

`V-Sekai/interaction_system` (MIT, addon, "not finished yet" per README): `interaction_manager.gd`,
`input_delegator.gd`, `lassodb.gd`. It ALREADY CONTAINS a GDScript port of LassoDB with the same scoring
(`lassodb.gd:50-90`) and the same redirect, with one extra argument `min_snap_score`. Mapping 3D -> 2D
(`interaction_manager.gd`): every focusable Control of a canvas gets a `Canvas3DAnchor` Node3D placed at the
control's centre in 3D (`:26-54`; anchor maths in canvas_plane `canvas_3d_anchor.gd:31-59`), registered as a
lasso point; the pointer ray is turned into a source transform (`:72-82`), the lasso picks the anchor, and a
mouse-motion event is pushed into the canvas viewport at the control's centre (`:92-100`); a click becomes
`ui_accept` on the focused control (`:156-160`). So it snaps to controls; it does not deliver continuous
coordinates. Continuous mapping lives in canvas_plane: `global_to_viewport(local point) -> pixel`, Y flipped
(`canvas_plane.gd:72-85`), fed by `function_pointer_receiver.gd` (Area3D; `untransform_position` = point x
global transform, `:13-15`). Depends on `V-Sekai/canvas_plane` branch `interaction_system` at
`res://addons/canvas_plane` (`interaction_manager.gd:4-5`), a `Camera3D` (`:72`), mouse events only (no XR
source yet). `global_to_viewport` still has debug prints (`:73-77, 84`).

Fallback with the same interface (GDScript, usable today)
```
# pointer_pick.gd  (interface = LassoDB + LassoPoint, so ClassDB.class_exists("LassoDB") can swap it)
class PointOfInterest: origin: Node3D; size := 0.3; snapping_power := 1.0; snapping_enabled := true; snap_locked := true; last_snap_score := 0.0
func add_point(point) / remove_point(point)
func calc_top_two_snapping_power(source: Transform3D, current_snap: Node, snap_max_power_increase: float,
        snap_increase_amount: float, snap_lock: bool) -> Array   # [first_or_null, second_or_null]
```
Inputs: `source` = pointer pose in world space, -Z forward (hand aim pose, or camera ray for the mouse);
`current_snap` = the node held last frame or null; the three hysteresis arguments (ignored by the plain
pick). Output: the two best points, each with `get_origin()` and `get_snap_score()`. Plain nearest-target
body: for each enabled, visible point, `local = source.affine_inverse() * origin.global_position`; reject
`local.z >= 0`; score = `1 / (0.001 + local.angle_to(Vector3.FORWARD))`; reject angle > 15 degrees; return
the top two. For the lasso itself in GDScript, `interaction_system/lassodb.gd` can be used as is (MIT), with
its sixth argument defaulted.

## 5. VRM (`V-Sekai-fire/godot-vrm`)

Head `dfadba0d` 2026-10-19, "Release godot-vrm 2.1.1", a fork of `V-Sekai/godot-vrm`. MIT (`LICENSE`:
V-Sekai Contributors, VRM Consortium, Masataka SUMI for MToon); sample models have their own terms
(`vrm_samples/LICENSE_SAMPLES.txt`). README: "Compatible with Godot Engine 4.0 stable or newer" (`README.md:6`);
project file says 4.2; not run on 4.8 here.
- Run time: yes. `vrm_samples/load_at_runtime_scene.gd:31-51`: `GLTFDocument` + `vrm_extension.gd` registered
  as a `GLTFDocumentExtension`, `append_from_file(path, state, 8)`, `generate_scene(state)`. Needs the engine's
  glTF module: present in the editor binary, ABSENT from the client's current template.
- Spring bones: `VRMSecondary` node holds `spring_bones: Array[VRMSpringBone]` (`vrm_secondary.gd:84`);
  `VRMSpringBone` resource = joint bone names, stiffness, drag, gravity, hit radius, collider groups, centre
  (`vrm_spring_bone.gd:14-49`); `VRMCollider` resource = `bone` OR `node_path`, `offset`, `tail`, `radius`,
  `is_capsule` (`vrm_collider.gd:7-31`), run-time `SphereCollider` / `CapsuleCollider` (`:119, 144`). Step:
  Verlet with drag, stiffness, gravity, then collider push-out (`vrm_spring_bone_logic.gd:68-87`), called from
  `tick_spring_bones(delta)` (`vrm_secondary.gd:267-312`) on a `SkeletonModifier3D`'s `modification_processed`
  on 4.3+ (`:134-142`), else `_process`/`_physics_process` (`:321-330`). All GDScript ("needs optimization",
  `README.md:36`).
- Tracked poses: the skeleton is `%GeneralSkeleton` with `SkeletonProfileHumanoid` bone names
  (`README.md:45`). The addon has no IK. The engine has `TwoBoneIK3D` and other `IKModifier3D` nodes
  (`scene/3d/two_bone_ik_3d.h` etc. on dev/speech). Capsule colliders on head and hands: a `VRMCollider` can
  follow any Node3D by `node_path` (`vrm_collider.gd:7, 153-161`), so the tracked nodes can carry them.
- MToon: `addons/Godot-MToon-Shader` is in the same repository (MIT) and must keep that path (`README.md:88`).
Smallest working way: copy `addons/vrm` and `addons/Godot-MToon-Shader` into the client, run the client on the
release's editor binary (or a template with glTF), call the 20-line loader above on a local path, add the
scene under the XR origin, set `Head` global pose from the camera each frame and hide the head for first
person; hands next with two `TwoBoneIK3D`.

## 6. Order

| step | adds | engine | success check (script) | planted control | risk |
|---|---|---|---|---|---|
| 1 pointing | `pointer_pick.gd` nearest-target with the LassoDB interface; lasso swapped in by `ClassDB.class_exists` | none (today's) | scripted pointer 3 degrees off each of 5 close targets picks the intended one; panel corners + centre map to expected pixels | plain pick with a planted nearer-by-angle decoy picks wrong where lasso scoring picks right; flipped Y fails | low |
| 2 VRM local | addons + loader; head bound | the release's EDITOR binary (has glTF, OpenXR, http3) | headless: load a .vrm, `%GeneralSkeleton` has Head/LeftHand/RightHand, a spring bone tail moves after the root is shaken, a capsule collider on a node keeps the tail outside its radius | `disable_colliders = true` -> the tail enters the capsule | medium: addon on 4.8 double not run; GDScript spring bones cost |
| 3 speech | Speech node, datagram kind, relay | NEW build: 4.8-stable + http3 + speech, double | loopback: 1 kHz tone -> `copy_and_clear_buffers` -> datagram -> `on_received_audio_packet` -> frames pushed > 0 and jitter stats sane; two clients through the relay | drop the sequence unwrap or corrupt the kind byte -> no frames; interest off -> far listener hears | high: first compile of the merge; 2 to 4 hours |
| 4 spatial audio | HRTF + reverb description | same build + dev/spatial-audio (rebuild) | bus type spatial: left/right energy flips when the listener yaws 180 degrees; RT60 from the server equals a client bake of the same geometry | conventional bus -> no flip beyond panning threshold; tracer ignoring a build -> RT60 unchanged | medium-high: core audio server edits; Eigen/HRTF licences to list |
The lasso C++ module rides along in the step-3 build (9 files, no conflicts expected) and replaces step 1's
pick with no client change.

## Not done / not checked
- No build, no run of any engine, client or addon.
- AEC3, SADIE, PFFFT, picoquic licence texts not read in full; AEC3 has no README entry found.
- V-Sekai/godot-speech head vs the module's subrepo commit not diffed.
- `NetphysWire.h` not read; the datagram kind byte is a proposal.
- Whether the editor release binary really exposes `OpenXRInterface` was inferred from build flags.
