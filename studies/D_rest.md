# D_rest: private repositories, SOC 2 description, voice prior art, glTF 2.1 pins, certificate hash rotation

Read on 2026-12-23/24. Read-only. Refs: `origin/main` and `spatial-fabric-version-003` of atelier-commons (the files cited
below are the same on both refs unless said). GitHub API by GET only. Code search covers default branches only.

## 1. The 34 private repositories

| Repository | Purpose (from README or tree) | Licence | Last push | Archived | Plan task served |
|---|---|---|---|---|---|
| asyncapi-tanstack | Node build tool: typed TanStack Query client from an AsyncAPI 3.1 document (`models.ts`, `transport.ts` with a WebSocket transport, `client.ts`, `hooks.ts`). 11 files | MIT (LICENSE) | 2026-12-01 | no | `interfaces`, `wire_contract_gate` (AsyncAPI to code, one direction only); portals of `front_door` if they are web pages |
| atelier-commons | This fork. No root README (API 404) | none at root (SPDX None; upstream Apache-2.0 headers) | 2026-12-23 | no | all |
| atelier-editor | Anime Atelier web editor (Three.js); now `editor/` in the fork | MIT + `LICENSES/` | 2026-12-22 | yes | `deploy` (editor carried unchanged) |
| atelier-xr | See below. Four files only | none (README says "FOSS / MIT"; no LICENSE file) | 2026-12-20 | yes | `headset_bot`: almost nothing reusable |
| bao-seal-architecture | One README: Seal Bao on Fly unsealed by Fly KMS | MIT (LICENSE-MIT) | 2026-10-30 | yes | none (secret store background for `sign_in_real`) |
| contract-design-chibifire | Design system: DTCG 2025.10 tokens (OKLab), two schemes, `dist/css/*.css`, `dist/godot/tokens.gd`, `look.gd`, fonts, icons, `docs/index.html`, `tools/build.exs --self-test` | MIT (LICENSE; fonts OFL; SPDX NOASSERTION because of `LICENSES/`) | 2026-12-22 | no | `front_door` (CSS for landing page and portals), `publish_documents` (style guide), in-headset panels (Godot tokens) |
| contract-manifest-fabric-private | `repo` manifest rows for private repositories (`private.xml`, `motion-matching.xml`) | none | 2026-11-21 | yes | none |
| contract-presence-take | "The take": one OpenUSD `.usda` carrying face, eyes, speech transcript, body, vitals channels between stages; Elixir lib, headcam capture scripts, Godot check | MIT | 2026-11-22 | no | none on the path (an offline recording format, not a wire); nearest is `vrm_local` face data later |
| desk-dsl | Scripts and logs for the 12-dollar-server load work on SQLite over FoundationDB; `PROTOCOL.md` pre-registered scaling protocol. No README | none | 2026-11-07 | yes | none (method prior art for "measured capacity" in `deploy`) |
| hidama-fdb-fly-spike | Fly deploy files: 3-node TLS FDB spike, and the live cube-sandbox authority (`cube-sandbox-one-node/`: `deploy.sh`, `offlive.sh`, `entrypoint.sh`, `fly.toml`, smokes). No README; `AGENTS.md` describes it | none | 2026-12-08 | no | `deploy`, `front_door` (sets `NETPHYSD_RELOAD_SECONDS=43200`; `offlive.sh` reads `/cert-hash`), `live_desk` |
| interactor-charuco-clip | Godot app: outfit of VRM A on body of VRM B, shows clipping | MIT | 2026-11-03 | no | none |
| interactor-charuco-viewer | Godot app: garment against body on ChArUco boards, GPU compare | MIT | 2026-11-04 | no | none |
| interactor-gnm-guest | GNM head keypoints as Lean 4 guest ELF for godot-sandbox | MIT (`LICENSES/`) | 2026-11-22 | no | none (`study_guests` inventory) |
| interactor-hair-cards-guest | HairDeck hair-card mesher and decoders as guest ELFs on ggml-rd | Apache-2.0 | 2026-11-21 | no | none (`study_guests`) |
| interactor-hair-cards-viewer | Godot viewer: hair cards meshed in a RISC-V guest, sprung on an ANNY body, VRM export | no root LICENSE; `LICENSES/` Apache-2.0, CC0, OFL | 2026-11-26 | no | weak: `vrm_local` (spring bones and VRM export in Godot) |
| interactor-isekai-saga | Godot 4 game, planner as art director (`persona.elf`) | Apache-2.0 OR MIT (LICENSE says so; REUSE) | 2026-11-26 | no | none |
| interactor-launchd-services | Hermes plugin: launchd jobs with a plan to approve | MIT | 2026-11-01 | no | none |
| interactor-marker-train | RF-DETR keypoint training for suit markers, Hailo compile | none | 2026-11-02 | no | none |
| interactor-model-console | Phoenix console to load and chain local models, loopback, token | no root LICENSE; `LICENSES/` Apache-2.0, MIT | 2026-11-27 | no | none |
| interactor-muscle-drive | Muscle-driven rollout on MS-Human-700 with MuscleMimic | MIT | 2026-11-23 | no | none |
| interactor-rotator-guest | See below | MIT | 2026-11-17 | no | `four_forms` (GuestRV form of a script), `study_guests` |
| interactor-stream-persona | OBS stream avatar: Godot depth panels and OBS shader; `web/wt.js` is a WebTransport client using `serverCertificateHashes` | MIT | 2026-11-23 | no | none (a second example of the pin on the client side) |
| interactor-tool-freehand-sandbox | Freehand in bubblewrap, root broker, `fh-unit` | none | 2026-12-17 | no | none ("Running without you" tooling) |
| interactor-tool-puzzleboard-chart | One PuzzleBoard chart per mesh | MIT | 2026-11-22 | no | none |
| interactor-tool-spring-bone-calibration | See below | MIT | 2026-11-16 | no | `vrm_local` (reference for the VRM 1.0 spring-bone update), not code to reuse |
| ninfer-ex | NInfer engine as Erlang NIF under a GenServer | Apache-2.0 | 2026-12-22 | no | none |
| plot-parcel-filesystem | FUSE filesystem for avatar creation stages (has a `booth/` scraper stage) | MIT | 2026-11-04 | no | none (booth scraping, not booth sign-in) |
| repository-apple-sdks | Apple SDK archives for osxcross; must stay private | none (Apple's terms) | 2026-11-02 | no | none |
| server-perf-model | Lean 4 model: users a one-core server holds | MIT (LICENSE; SPDX NOASSERTION) | 2026-11-07 | yes | none (method for `deploy` capacity) |
| service-auto-ontology | Plans and measurements: auto-ontology on SQLite over FDB with NInfer | Apache-2.0 and MIT files | 2026-11-28 | no | none |
| service-ninfer-windows | NSSM config for NInfer on the Windows desk, stunnel mTLS | none | 2026-11-05 | yes | none |
| skill-rebocap-steam-frame | See below. No README; `SKILL.md` | none | 2026-11-11 | no | `headset_bot` (facts about the Steam Frame), body tracking later |
| windows-ble-inspector | Lean 4 CLI for BLE scan and GATT on Windows | none | 2026-11-05 | no | none |
| xdp-quic-steer | See below | MIT | 2026-12-01 | yes | none inside the time; later for `deploy` with more than one authority machine |

Flagged repositories:

- **atelier-xr** (commit `43d857c7`, one commit, 2026-12-20). Files: `.gitignore`, `README.md`, `flake.lock`, `flake.nix`.
  `flake.nix` lines 7-15 pin `V-Sekai-fire/godot-4-8-stable@6b1d9928daae3867beddb1110a99468b4b09cf34` and
  `V-Sekai-fire/hidama-cube-sandbox@30719286df215f2f45e8722365afcc257b71f075`; lines 34-58 are a dev shell with nixpkgs
  `godot_4`, scons, and `atelier-sync-sandbox` (`cp -rn` of the pinned project into `./sandbox`). There is **no OpenXR
  setup, no export preset, no scene, no script**. The README's "XR rig" claim for the cube sandbox is not true of the
  pinned commit or of HEAD: `godot/project.godot` has no `[xr]` section (features "4.8", "Double Precision", "Forward
  Plus"), `godot/export_presets.cfg` has one preset, "Windows Desktop", and no path in the 64-file tree contains "xr".
  Reusable for `headset_bot`: only the two pins and the overlay pattern. The OpenXR work starts from nothing.
- **skill-rebocap-steam-frame** (`SKILL.md`, `scripts/`, `patches/`). Facts that bear on `headset_bot`: the Steam Frame is
  **aarch64 SteamOS** (host `fire-s-frame`, kernel 7.2.0), x86-64 programs run under FEX with an extracted Fedora 44
  RootFS; non-Steam shortcuts are made and launched over CDP (`SteamClient.Apps.AddShortcut`, `RunGame`); `vrserver` is
  native aarch64 and cannot load an x86-64 driver; VRChat runs on the device (holds UDP 9000). So a client running *on*
  the headset needs an aarch64 Linux export or FEX; streaming from the PC (the plan's choice) avoids that.
- **contract-presence-take**: `.usda` take with presence bools, time-sampled channels, transcripts (BCP 47, asr/tts/
  authored); `lib/take/unified.ex` and `scripts/send_unified.exs` send Unified Expressions weights. Not a network
  protocol for the plan.
- **contract-design-chibifire**: tokens in `tokens/*.tokens.json`, built CSS `dist/css/paper-and-ink.css`,
  `dist/css/tokens.css`, Godot `dist/godot/tokens.gd`; no SOC 2 text in it (code search found none).
- **asyncapi-tanstack**: `src/cli.mjs`, `src/generate.mjs`, `examples/chat.asyncapi.yaml`. Transport is WebSocket,
  "WebTransport/fetch are drop-ins" by hand.
- **xdp-quic-steer**: `quic_lb.h` (shared QUIC-LB server-id decode), `xdp_quic_steer.bpf.c`, `xdp_quic_steer_win.c`. A
  spike; the SOC 2 document names this steerer in its system boundary.
- **hidama-fdb-fly-spike**: `cube-sandbox-one-node/entrypoint.sh:81-82` makes the CA seed (`head -c 32 /dev/urandom |
  base64`), line 114 `NETPHYSD_RELOAD_SECONDS="${NETPHYSD_RELOAD_SECONDS:-43200}"`; `offlive.sh:94-101,139` reads
  `http://$ip:7544/cert-hash` and fails the smoke when the hash changed during it. Root `gen-certs.sh:10-18` is the FDB
  cluster's own TLS (prime256v1, 7 days), unrelated to WebTransport.
- **interactor-rotator-guest**: `guest/main.cpp` (`_process(delta)` in `spinner.elf`), `src/rotator.hpp`,
  `docs/lua-to-guest.md` (each Lua line mapped to C++), `tests/check.gd`, `tools/build.exs`. A worked example of one
  script moved to a guest ELF.
- **interactor-tool-spring-bone-calibration**: `analytic.py` writes the `VRMC_springBone` update as MuJoCo forces
  (pull toward rest `a = s * FPS * (e_rest - (e_rest . d) d)`, drag `gamma = -FPS * ln(1 - drag)`); result "not settled".

## 2. The SOC 2 description

Found: `V-Sekai-fire/hidama-netphysd` (public, Apache-2.0), `hidama-fdb/docs/compliance/soc2-security.md`, 43,195 bytes,
last commit `3d9999094d92af907c73bf073aa68ac706b5fb1f` (2026-12-06); the three access layers came in
`7871468a8f96a0d8948666b5c883a5c00a06d6f1`. It is a readiness document (line 8: "This is a readiness document, not a claim
of compliance."). Second mention: `hidama-fdb/docs/design/edge-transport.md:115-122` ("SOC 2 (Confidentiality)").

**The words "landing page", "user portal" and "staff portal" are not in the organisation** (code search `"staff
portal"`: 0; `"user portal"`: 0; this tree, both refs: 0). The document's own names for the three faces:

Lines 84-88:
> - **Frontend split (security by exposure).** (1) static public customer/marketing site — engine
>   queried at build time only, never in the live request path; (2) public self-service portal —
>   static SPA, live, **per-customer-scoped macaroons** (own data only); (3) internal staff/ops
>   console — separate deployable, **broad scopes, VPN/SSO/IP-allowlisted, not public, code not
>   shipped to the public servers** (OWASP administrative-interface separation).

Lines 97-102:
> - **Three access layers and the machine layout (decided 2026-12-06).** The separation of duties is
>   three layers, each with its own access path:
>   - **Storefront:** the static site. It is a store page, holds only the play server's host name, and
>     has no live path to the engine.
>   - **Play:** clients reach the game only over HTTP/3. No client links or holds FoundationDB access.
>   - **Customer and support:** through contract-zone-backend, over HTTPS.

Lines 141-143:
> - **Staff access:** a separate mTLS listener on zone-backend, which is not public, with a short-lived
>     staff certificate issued by Bao after OIDC+MFA plus a broad-scope macaroon. Customers use
>     zone-backend's public HTTPS listener with per-customer macaroons.

It does not name "documentation" as a face. Line 13 gives the scope as "static Next.js frontends, the thin Elixir
edge/control-plane".

What else it requires that touches `front_door`:

| Subject | Text (line) | Meaning for `front_door` |
|---|---|---|
| Staff face is not public | 86-88; CC6.6 row line 373 "console behind VPN/SSO/IP-allowlist"; evidence "the console network-isolation proof (unreachable from public internet)" | The staff portal can't be a path on the public listener. Separate listener, mTLS |
| Staff code not shipped publicly | 87-88 | Staff portal files are not in the public deployment |
| Authentication | 93-96 "OIDC Authorization-Code + PKCE in the SPA (public clients, no server secret) ... no transactional email"; 279 "OIDC + TOTP/passkeys ... MFA on external access"; backlog item 5, lines 470-472 | Sign-in by provider, MFA for staff; no e-mail flows |
| Portal scope | 85-86, 370 "console = broad scopes, portal = own-data scopes"; evidence "a test showing a customer scope cannot read another customer's data" | A gate: one account can't read another's rows |
| Logging | 149-150 "OpenTelemetry → collector → AppSignal for security events (auth success/failure, capability use, admin actions), alongside OpenBao audit devices"; 138-139 "every such write is logged with the staff identity"; backlog item 1, lines 446-449 | Every sign-in success and failure, and every staff action, is a log entry with identity |
| Tick is audit-free | 303-305 | Logging lives at the edge and sign-in path, not in the tick |
| Access review | CC6.2 row 369 "No joiner/mover/leaver process; no periodic access review"; backlog item 2, lines 450-452 "quarterly access review ... ≥2 cycles in a 6-month window" | Staff portal should list who has staff access and record a review |
| Storefront has no live path to the engine | 84-85, 99-100 | Landing page is static; it holds only the play host name. Serving `/cert-hash` from the same listener is a live answer and is a departure to record |
| Certificates | CC6.7 row 374 "cert inventory + rotation evidence (Bao PKI)"; item 6 lines 473-475 | Rotation must leave evidence (a log line per rotation exists: `netphysd_main.cpp:1798`) |
| Two clusters | 110-113: game cluster and customer cluster (accounts) | The plan's `accounts` in the map host puts accounts with the game; a departure to record |

## 3. Voice as FoundationDB actors: prior art

**No voice code runs as Flow actors or as a FoundationDB role anywhere in the organisation.** This tree has no file with
"voice", "VoIP", "opus" or "speech" as a word under `layers`, `fdbserver/netphys`, `fdbserver/workloads`,
`fdbserver/spatial_fabric`, `design`, `guests`, `packaging`, `gates`, `contrib/fz/src`, `flake.nix` (both refs). Code
search `speech fdbserver`: 0; `"voice relay"`: 0; `voice flow actor recruit`: only upstream `WorkerSupport.cpp`.

What exists:

| Repository | Path | What it does | How frames are carried | Licence |
|---|---|---|---|---|
| interactor-voice-guest (public) | `src/voice_codec.h:1-36`, `src/voice_codec.cpp`, `guest/main.cpp:23-73`, `project/voice.elf`, `tests/gate_voice_loopback.gd`, `tests/Main.lean` | Opus codec in a godot-sandbox guest ELF: `voice_open`, `voice_encode_frame(PackedByteArray pcm)`, `voice_decode_packet(packet)`, `voice_stats`. 48 kHz mono, 960 samples (20 ms) a frame. Decoder writes one concealed frame per missing packet, drops late or repeated ones, counts received, concealed, late | **Each packet is a 16-bit little-endian sequence number, then the Opus packet** (`VOICE_HEADER = 2`, max 4002 bytes). It does not carry packets: README line 7 "Carrying the packets is the zone's job, not this repository's" | MIT; vendored Opus keeps its own |
| rfds | `rfd/2401-the-talk-step-carries-voice-as-datagrams.txn` | The decision: "voice encoded with Opus and sent as datagrams"; host sets mix rate 48000, captures with `AudioEffectCapture` on a Mic bus, "sends packets as `CH_VOICE` datagrams through the local `zone.elf`, and plays each remote player at their avatar's head bone through an `AudioStreamPlayer3D` fed by `voice_pull`". Jitter buffer "lifted from `speech.cpp`". Check: 15 dB SNR; control: one dropped packet with the expectation kept | Datagrams on a `CH_VOICE` channel of the zone guest. `CH_VOICE` appears in no code in the organisation (search: 1 hit, this RFD) | RFD text |
| rfds | `rfd/2410-rc-two-people-in-one-zone-talking.txn`, `rfd/2437-voice-is-an-independent-native-slice.txn` (abandoned) | Release rung "two people in one zone, talking" | none | RFD text |
| interactor-fabric-zone-guest (public) | `guest/zone`, `src/zone`, `src/transport` | The zone, CA and QUIC peer as guest ELFs; README does not mention voice | not found | MIT |
| transport-zone-relay (public) | `src/zone_relay.c`, `service/zone-relay.asyncapi.yaml`, `docs/zone-relay.md` | Zone relay in C on two UDP sockets and a 64 Hz tick. No "voice", "audio", "opus" or "speech" in those files or the README | not voice | MIT |
| mixer-broadcaster (public) | Elixir | "Mixer" is the Blender collaboration protocol, not an audio mixer | not voice | MIT |
| this tree | `fdbserver/netphys/NetphysInterest.h` | Per-session relay of held cubes: the forwarding the speech actor can copy | props only | Apache-2.0 |

So the prior art for `speech_actor` is a codec guest with a 2-byte sequence header and a written decision to send it as
datagrams. The relay, the channel number, forwarding within a halo, and any actor are new work.

## 4. glTF 2.1 draft

No pin and no implementation. This tree, both refs: `draft-2.1`, `glTF 2.1`, `8f63bfc`, `specification/2.1`: 0 lines.
Organisation: `"draft-2.1"`: 0; `8f63bfc`: 0; `"specification/2.1"`: 0. `"glTF 2.1"`: prose only:

| Repository | Path | What it says |
|---|---|---|
| garrison-sandbox-fire | `docs/issues/RFD66606-6002.md:1,8,72-77,97-101,127-137`; `docs/asset-inventory.md`; `docs/rfd/SERIALS.md` | A codec that bakes each model to "one glTF 2.1 file"; lines 72-77 note it "is a Khronos draft ... not ratified". No commit named, no schema, no writer |
| rfds | `rfd/2497-mixer-clients-in-own-repositories.txn` | "The bridge that writes one glTF 2.1 file per zone for the vk_gltf_renderer path tracer" (plan text) |
| entities-godot-4-8, godot-4-8-stable | `modules/gltf/extensions/physics/gltf_physics_shape.cpp` | False hit (physics extension aliases) |

Scratch `gltf21/branch.json`: branch `draft-2.1`, head `8f63bfc62dd12d242f7c77944191725e4086785f`, 2026-12-08, "glTF 2.1:
Add Extension Promotions (#2756)", which agrees with the plan. `compare.json` (596 kB) was not parsed (no Python on the
Windows side; not worth a WSL pass).

## 5. Certificate hash for WebTransport

Implemented in netphysd, the same code on both refs (and a copy in `hidama-netphysd/src/netphysd_main.cpp`).

| Question | Answer | Where |
|---|---|---|
| Who generates the certificate | netphysd itself at start: an `fz_ca` root, then a server leaf and a client leaf | `netphysd_main.cpp:880-896`, `mintLeaves` 573-585, `NetphysFeed.cpp:35` `issueSessionLeaves` |
| Key type | ECDSA P-256 (`NID_X9_62_prime256v1`). Root key from a 32-byte seed by RFC 9180 DeriveKeyPair when `NETPHYSD_CA_SEED_FILE` holds 32 bytes; otherwise an ephemeral root ("dev only") | `contrib/fz/src/ca/fz_ca.cpp:94,130-170,305-323`; `netphysd_main.cpp:881-891` |
| Validity | 13 days: `NETPHYSD_CERT_SECONDS` default 1123200; `fz_ca_issue` refuses more than `FZ_MAX_SECONDS` 1123200. notBefore is now − 60 s | `netphysd_main.cpp:863`; `fz_ca.h:38-41`; `fz_ca.cpp:371` |
| Who computes the SHA-256 | netphysd: PEM body to DER, `netphys::Sha256`, base64url without padding; also written to `<cert dir>/server-cert-hash.b64url` | `netphysd_main.cpp:440-470,581-583`; `fdbserver/netphys/Sha256.h` |
| Listener | A plain TCP socket in netphysd's epoll loop, port `NETPHYSD_HASH_PORT` (default UDP port + 1: 7444 local; 443 on Fly behind Fly's TLS and HTTP handlers). HTTP/1.1, hand-written. It does not check the method or path: any request without `/owner` and `zone=` gets the hash | `netphysd_main.cpp:811,824-825,938-955,1819-1897`; `packaging/fly/vsekai-commons-bench/fly.toml:21,34-41` |
| Response | `HTTP/1.1 200 OK`, `Content-Type: application/json`, `Access-Control-Allow-Origin: *`, `Connection: close`; body `{"serverCertificateHashes":[{"algorithm":"sha-256","value":"<b64url>"}],"hash":"<b64url>"}`. `/owner?zone=N` gives `{"zone","owner","epoch","endpoint"}` | `netphysd_main.cpp:1861-1879` |
| Rotation | Exists. `SIGHUP`, or a timer when `NETPHYSD_RELOAD_SECONDS > 0` (default 0: off). Mints a new leaf from the same root, logs `ROTATED leaf old -> new`, republishes the node endpoint; live sessions are kept, new peers get the new leaf | `netphysd_main.cpp:501-505,812,1789-1809` |
| Overlap of old and new hash | None. One hash is held and served (`CertState.hash`); the array always has one entry | `netphysd_main.cpp:527-531,1871` |
| Who turns the timer on | Windows service 86400 s; the Fly spike entrypoints 43200 s; the in-tree Fly app `vsekai-commons-bench` and `run_local.sh` do not set it, so they mint only at start | `packaging/windows/install-services.cmd:75`; `hidama-fdb-fly-spike/cube-sandbox-one-node/entrypoint.sh:114`, `cube-sandbox-netphys-fly/entrypoint.sh:98` |
| Flow build | `packaging/netphys-flow/NetphysdFlow.cpp:74,89,144`: binds the discovery port; comment says its answers "join with the shared" code; not read further | |
| Client | `hidama-cube-sandbox/godot/cube_sandbox/cube_sandbox_discovery.gd` (HTTP3Client fetch; connects unpinned when discovery fails) and `cube_sandbox_config.gd` (`DISCOVERY_PATH := "/cert-hash"`, reads the array) | |
| Policy | `rfds/rfd/2145-certificate-lifetimes.txn`: "WebTransport leaf  14 days  <=10 days" (notAfter, rotate every) | |
| Other repositories | `hidama-wt/fz/src/ca/fz_ca.h` is the same CA library; `multiplayer-fabric-webtransport` and `service-multiplayer-fabric-generate-secrets` gave no hit for `serverCertificateHashes` or `cert-hash` | |

Missing for "rotated inside 14 days, checked by a gate":

1. No gate checks any of it. `gates/` has no line with `cert-hash`, `ROTATED` or `SIGHUP` for netphysd; the gates that
   start netphysd (`feed-gate.sh`, `vis-gate.sh`, `netphysd-seal.sh`) never read the hash port. The only check is outside
   the tree (`offlive.sh`), and it asserts the hash did *not* change.
2. The timer is off by default, and the in-tree Fly app doesn't set it.
3. No overlap: a client that read the hash just before a rotation connects to a leaf it didn't pin. Nothing retries
   discovery on that failure as far as read (the Godot client's retry path was not read).
4. The root certificate gets the same 13-day validity, set once at start (`netphysd_main.cpp:883`), and is never
   re-made in the process. After 13 days of uptime new leaves chain to an expired root. A browser pinning by hash
   doesn't check the chain, but the mTLS path with a client that verifies `root.pem` would. Inferred from the code; not run.
5. The listener is in netphysd, not in the map host's Flow listener (`fdbserver/spatial_fabric/map_listener.h`,
   `http_request.h`, `map_connection.h`), which is where the plan puts the HTTP/1.1 landing site. That listener has no
   `/cert-hash` route.
6. No evidence record beyond a stderr line (SOC 2 CC6.7 asks for rotation evidence).

## 6. The smallest functional step this makes possible (`front_door`)

**Step:** a gate `gates/cert_rotation.sh` that starts the netphysd already built, with a seed file,
`NETPHYSD_CERT_SECONDS=1123200` and `NETPHYSD_RELOAD_SECONDS=2`, and reads `GET /cert-hash` over HTTP/1.1 on the hash
port twice, three seconds apart. No new server code.

**Success check:** (a) both replies parse and hold one `sha-256` value; (b) each value equals the SHA-256 of the DER of
`<cert dir>/server-cert.pem` read at the same moment, computed by `openssl`, not by netphysd; (c) that certificate's
notAfter − notBefore is at most 14 days and the key is P-256; (d) the second value differs from the first, and stderr
has one `ROTATED leaf` line naming both.

**Planted controls, each must fail in the same run:** (1) `NETPHYSD_RELOAD_SECONDS=0`: the hash must not change, so (d)
fails; (2) `NETPHYSD_CERT_SECONDS=1296000` (15 days): `fz_ca_issue` refuses and netphysd exits with "initial leaf mint
failed", so (a) fails; (3) the hash compared against `client-cert.pem` instead of the server leaf: (b) fails.

The next step after it is the same route on the map host's listener beside one static landing page, held to the same
gate; then the overlap of old and new hash.
