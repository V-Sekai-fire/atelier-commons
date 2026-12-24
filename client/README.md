# client/

The world client: a Godot project that speaks the authority's wire (WebTransport datagrams, the 100-byte entity
packet) and draws the cube sandbox. It runs flat on a desktop and in OpenXR in a headset.

It is the Godot project of `V-Sekai-fire/hidama-cube-sandbox` (its `godot/` directory) at
`30719286df215f2f45e8722365afcc257b71f075`, vendored here with that repository's `LICENSE` (MIT) because the
client now changes with this tree. The fonts keep their own notice, `cube_sandbox/fonts/OFL-NOTICE.txt`. Nothing
in a C++ build reads this directory: it is out of the flake's FoundationDB source filesets.

## The engine

The client runs on the engine build it was made with: the `V-Sekai-fire/entities-godot` release
`v0.0.0-20261208040009-1437b1cd6e5a` (MIT; Godot 4.8 beta, double precision, Vulkan, with `WebTransportPeer` and
`HTTP3Client` over picoquic). The flake pins the four Windows files by hash:

    nix build .#client-engine-windows

or download them from that release's page. The scripts below expect them in
`%LOCALAPPDATA%\atelier-client\engine\v0.0.0-20261208040009-1437b1cd6e5a\`.

- `godot.windows.editor.double.x86_64.exe` (and `.console.exe`, which prints to a terminal): every default
  module, OpenXR and glTF among them. **Run the project on this binary**, flat or in a headset.
- `godot.windows.template_release.double.x86_64.exe`: the export template. It has WebTransport but no OpenXR and
  no glTF, so an exported build is flat only.

The engine in `.#godot-engine-source` is a different one, with no WebTransport; the client does not build on it.

### The engine with speech, the lasso and order-independent transparency

`nix build .#client-engine-windows` now fetches a newer editor: `V-Sekai-fire/godot-4-8-stable` branch
`engine/transport-speech-lasso-transparency-capsules-2` at `2f0795f5b226` (4.8-stable merged with `dev/speech`, `dev/http3`,
`dev/order-independent-transparency` and `dev/tapered-capsules`, plus `modules/lasso`), Windows x86_64, double precision, Vulkan. It is the
folder `ghcr.io/v-sekai-fire/godot-4-8-stable:v0.0.0-20261224041238-2f0795f5b226`, pulled by digest
(`oras pull ghcr.io/v-sekai-fire/godot-4-8-stable@sha256:85d927b7c76c85a694731f77dadecdd62d595aae1b9a3def9bfd3bef648802c4`):
the editor, its console wrapper, `BUILD-INFO.txt` and `licences/`. Besides what the release has, it has the classes
`Speech`, `SpeechProcessor`, `LassoDB` and `LassoPoint`, and the project setting `rendering/oit/enabled`, which
makes alpha-blended surfaces with Mix blending (hair cards) composite the same in any draw order on Forward+ and
Mobile; and `CapsuleShape3D` can taper (`tapered`, `top_radius`, `bottom_radius`, `mid_height`; Jolt Physics only). It has no godot-sandbox module (`ELFScript`), which the client does not use, and there is no export
template for it yet.

- `.#client-engine-windows-speech`: the same without order-independent transparency
  (`engine/transport-speech-lasso` at `74e07582f18d`).
- `.#client-engine-windows-release`: the `entities-godot` release above, the only one with an export template.

## The desk: an authority with a bot

`desk/live_desk_start.sh` (Linux, or WSL on Windows) starts a one-process FoundationDB cluster, seeds zone 7777
with 16 cubes, starts `netphysd`, and starts one bot (`netphys_loadclient --roster`) that carries cube 1 to
(0, 1.2, -0.2) and keeps it circling there. Each is a systemd user unit named `atelier-live-desk-*`;
`desk/live_desk_stop.sh` stops those units and nothing else (`live_desk_stop.sh netphysd` stops one).

| What | Where |
| --- | --- |
| FoundationDB | `127.0.0.1:4595` (TCP) |
| WebTransport session | `https://127.0.0.1:7483/zone` (UDP 7483) |
| Certificate hash | `http://127.0.0.1:7484/cert-hash` (TCP 7484) |
| Zone | 7777 |
| Players | 101 the bot; 201 and 202 flat clients; 203 the person in the headset; 204 spare |
| State and logs | `~/.local/state/atelier-live-desk/` |

The binaries come from the flake (`fdbserver`, `fdbcli`, `seed`, `netphysd`, `netphys-loadclient`,
`avbd-guest`), which is a long build when the store has none. To use binaries that are already built, name them
in `~/.config/atelier-live-desk.env` (`FDB_SERVER=`, `FDB_CLI=`, `SEED=`, `NETPHYSD=`, `LOADCLIENT=`,
`GUEST_ELF=`). Under WSL with mirrored networking, Windows reaches these ports on `127.0.0.1`.

## Running the client

In `client/`, with `godot` the editor binary above:

    godot --path . -- --gw=https://127.0.0.1:7483/zone --disc=http://127.0.0.1:7484/cert-hash --zone=7777 --player=201

| Argument (after `--`) | Meaning |
| --- | --- |
| `--gw=`, `--disc=`, `--cert=`, `--zone=` | The session URL, the certificate-hash URL, a pinned hash, the zone |
| `--player=N` | The player this client acts for; without it, a random one |
| `--body=14,15,16` | The cubes that are the head, left hand and right hand of a tracked person |
| `--poses=FILE` | Track the person from a pose file (`desk/poses/`) instead of a headset |

Before the `--`, `--xr-mode on` starts OpenXR on the active runtime. The project leaves OpenXR off otherwise, and
a start that fails is a logged line and a flat run: the engine's alert dialog is turned off
(`xr/openxr/startup_alert=false`).

**The body is temporary.** A tracked person is three held cubes, pushed at tick rate
(`cube_sandbox/body_cubes.gd`), because the authority already relays held cubes and stands a player where its
cubes are. It lasts until players are on the tick.

## The checks

All run headless on the editor binary, in `client/`.

- `tests/cube_sandbox/cube_sandbox_test.gd -- --golden=DIR`: the upstream tests (decoder against the wire's golden
  vectors of `V-Sekai-fire/contract-entity-packet` at `7fa164b66cc9d3f4d74eae7554e50069a57a02f2`, configuration,
  the scene with a fake transport).
- `tests/cube_sandbox/play_through.gd -- <server> --player=201 --watch=101:1`: against the live desk, grabs a
  cube, carries it, and requires the bot's cube to move in every one of 10 seconds. Prints `PLAY_THROUGH_PASS` or
  `PLAY_THROUGH_FAIL` with what was missing and what the client's banner said. Its controls: stop the bot, or stop
  `netphysd` before or during the run; each must fail, and with `netphysd` gone the banner must say the server is
  unreachable.
- `--grab=0 --watch=101:1,203:3` makes it the second participant: it requires the bot's cube and three cubes
  held by player 203 to move.

## The headset session, from one command

On Windows, with WSL holding the desk:

    powershell -ExecutionPolicy Bypass -File client\desk\headset_session.ps1

Put the headset on first, with its runtime the active OpenXR runtime. The script restarts the desk and runs the
client in OpenXR as player 203 until its window is closed. You stand 1.6 m back from the cubes, facing them; the
bot's cube circles in front of you at 1.2 m; your head and hands are cubes 14, 15 and 16.

With nobody in the headset:

    powershell -ExecutionPolicy Bypass -File client\desk\headset_session.ps1 -Mode stand_in
    powershell -ExecutionPolicy Bypass -File client\desk\headset_session.ps1 -Mode flat -KeepDesk

`stand_in` runs the client on the OXRSys OpenXR runtime with XR Pilot as its headset
(`V-Sekai-fire/interactor-xr-pilot`, Apache-2.0 OR MIT, its `oxrsys/` MPL-2.0), named to the client's process
alone through `XR_RUNTIME_JSON`, so the active runtime is not touched. `tests/cube_sandbox/pilot_poses.gd` plays
`desk/poses/head_turn_and_hands.csv` into the pilot (a slow head turn and two hands moving). A second, flat
client must see the bot's cube and the three body cubes move, and the left eye is saved to
`Desktop\artemis-test\stand_in-<time>\` as PNG frames, and as `left_eye.mp4` when `ffmpeg` is on the path. It
prints `HEADSET_SESSION_PASS` or `HEADSET_SESSION_FAIL`. `flat` is its control: the same with OpenXR off, where
the second client must see no body.

The stand-in needs XR Pilot (below) installed for the user (`%LOCALAPPDATA%\Programs\XR Pilot`, release
`v0.1.0-dev.6`; a desk without it can unpack the MSI with `msiexec /a` and name the copy with `-Pilot`), and a manifest
`%LOCALAPPDATA%\atelier-client\xr-pilot\oxrsys-runtime.json` that names `liboxrsys-runtime.dll` by its full path
with forward slashes (the manifest in the MSI has a backslash the OpenXR loader refuses). While it runs, OXRSys
listens for a headset on the desk's network addresses.

### Not yet seen in a real headset

The stand-in proves the path from OpenXR poses to cubes another participant sees. It does not show: the session
on the headset's own runtime (frame timing, reprojection, the mirror window); whether 1.6 m back at floor level is
a comfortable place to stand; controller grip poses of real controllers against the `grip` pose the client reads;
hand tracking without controllers (the hands are then untracked and have no cubes); grabbing a cube with a hand
(the pointer hold is still the mouse's); comfort and presence, which no script judges.

## XR Pilot, resident

XR Pilot is a headset for the OXRSys OpenXR runtime. It does not attach to the registered runtime: an application
loads OXRSys only when its own process has `XR_RUNTIME_JSON` set, OXRSys then announces a streaming server, and a
running pilot connects to it as a headset. So the pilot can stay up, and a client started on OXRSys has a headset
at once.

    powershell -ExecutionPolicy Bypass -File client\desk\xr_pilot_resident.ps1 start
    powershell -ExecutionPolicy Bypass -File client\desk\xr_pilot_resident.ps1 status
    powershell -ExecutionPolicy Bypass -File client\desk\xr_pilot_resident.ps1 stop

`start` runs a supervisor that keeps one `xr-pilot --agent` alive (it starts it again 2 s after it exits), moves
its window off the screen without activating it and gives the focus back, and passes lines written to the named
pipe `\\.\pipe\atelier-xr-pilot` to the pilot (`... | xr_pilot_resident.ps1 send`). The log
(`resident.log`), the pilot's replies (`resident.replies.log`) and the process ids are in
`%LOCALAPPDATA%\atelier-client\xr-pilot\`. `headset_session.ps1 -Mode stand_in` uses a resident pilot when there is one and leaves it running;
otherwise it starts one for the run and stops it after.

Measured on 23 December 2026 with the pilot resident: the client had the pilot as its headset 2.4 s, 2.4 s and
2.5 s after it started (three runs in a row; the session fails above 10 s).

**At logon.** Nothing is registered. `xr_pilot_resident.ps1 register` writes one file,
`atelier-xr-pilot-resident.cmd`, in the user's Startup folder
(`%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup`), which runs `start` at logon;
`xr_pilot_resident.ps1 unregister` deletes it. Neither needs administrator rights. Register from a checkout
that stays where it is: the file names this script by its full path.

**Limits.**
- OXRSys listens for a headset on the desk's network addresses while a client runs on it, and the pilot finds it
  by a broadcast. This release (`v0.1.0-dev.6`) has no setting that keeps that to the loopback address.
- The runtime sends its video to one headset. If a second XR Pilot is connected (the pilot window opened from an
  installed XR Pilot's tray), that one may get the video: the scripted poses still reach the client, but the
  resident pilot has no eye to save and the session says so and fails on the capture.
- With a real headset: the pilot serves only processes given `XR_RUNTIME_JSON`. `headset_session.ps1` in its
  default mode sets none, runs on the active runtime, and is not affected by a resident pilot.

## Who may grab

`netphysd` does not read the grants the seed writes. Its grab path (`rebacApply`, `NetphysCore.h`) reads three
rows of the cube (who holds it, who controls it, its clock) and refuses a grab only when another player holds
the cube; the seed's `may_grab` and `member` rows are read by the workload's relational evaluator, not by
`netphysd`. So `--player=999`, a player the seed names nowhere, grabs and carries a cube on the live desk. The
feed gate's "ungranted player" control is refused for another reason: the granted bot before it still holds the
same cubes. Until the authority checks the grant, the `players` list of the desk decides nothing.

## Smoothness

Another player's held cubes are drawn 125 ms behind their newest packet, on the straight line between the two
packets around that time, and at the newest pose when packets stop: never ahead of the authority
(`cube_feed.gd` `smoothed_pose`). `--smooth=0` turns it off. Your own head, hands and carried cube are drawn
where they are, with no delay. A held cube's packets carry no tick (the field is 0), so the buffer runs on
arrival times, and on the packet's `hlc` (the authority's commits on the cube) to drop a reordered datagram.

`tests/cube_sandbox/drawing_oracle_test.gd` (no server, no clock, so the same verdict under load) plays packets
at scripted times and requires every drawn position to equal an oracle written apart from the feed, to 2 µm, in
eight situations: even packets, uneven arrival, one packet in five lost, a burst of late packets, the peer stops
sending, release and grab again, a late joiner, a fast peer. Result: 8 of 8. Its planted defects, each caught on
8 of 8: no buffer, drawing ahead of the newest packet, a stale packet accepted.

`tests/cube_sandbox/smoothness.gd` measures a live desk for 30 s at 60 frames a second. On 23 December 2026,
with the desk's load average at 25 (builds running), the bot's cube seen by a flat client:

| | Smoothing off (`--smooth=0`) | Smoothing on |
| --- | --- | --- |
| Authority | 33 ticks/s | 37 ticks/s |
| Packet arrival, ms: median / 95th / 99th / longest | 33 / 83 / 100 / 167 | 33 / 83 / 100 / 183 |
| Frames in which the drawn cube did not move | 880 of 1800 | 0 of 1800 |
| Frames above 3 times the median step | 503 of 1800 | 7 of 1800 |
| Drawn step, mm a frame: median / 99th / longest | 1.5 / 33.6 / 97.4 | 2.2 / 6.0 / 9.8 |

The check asks for no frame above 3 times the median, so it still fails with smoothing on: the seven frames are
where the authority left more than 125 ms between two packets. **The authority's part:** it ticked at 28 to 38 a
second, not 64, and unevenly, and a held cube's packets carry no tick, so a client cannot place them in the
authority's time. **The client's part**, done here: it drew each packet as it came, with no interpolation.
Not measured: whether the cube set a session is sent matches the visibility oracle tick by tick. Everything on
this desk is within a few metres, far inside the 50 m line, and a held cube's feed had no gap longer than 183 ms,
so the stutter seen here is not cubes leaving and entering the feed; the per-tick comparison needs the tick in
the packet and belongs with the authority's gates.

## One pilot process more than the tray's

The installed XR Pilot's tray cannot be driven: in `v0.1.0-dev.6` only a pilot started with `--agent` (or
`--window`) reads the line protocol, on its standard input, and the tray's own pilot window reads none; the tray
has no pipe or port. So scripted poses need one `xr-pilot --agent` process of the installed binary beside the
tray, for the length of a run. `xr_pilot_resident.ps1 status` names any other pilot it finds, and `stop` stops
only the process it started. The protocol has no way to ask for the video alone: when the tray's pilot window is
connected too and gets it, the session reports `HEADSET_SESSION_PASS (poses verified by the second participant;
no capture…)`.

A defect to report to `V-Sekai-fire/interactor-xr-pilot`: the installed `runtime\oxrsys-runtime.json` is

    {"file_format_version": "1.0.0", "runtime": {"name": "OXRSys Runtime", "library_path": ".\liboxrsys-runtime.dll"}}

and `".\l"` is not a JSON escape, so the OpenXR loader refuses the file ("Bad escape sequence in string", line 1,
column 88). The scripts use a copy that names the library by its full path with forward slashes.

## Two defects of the authority, to hand on

Neither is changed here.

1. **A held cube's packets carry no tick.** `netphysd` builds a cube's packet in `cubeFrame`
   (`fdbserver/netphys/netphysd_main.cpp`, line 1042 at this commit) through `frameOfCubeMotion`, which is given
   the zone, the motion sample, the poses and the cube's authority, and no island tick; `publishCube` (line 1444)
   sends it. The client reads the prop payload's tick at byte 68 (`entity_packet.gd` `PROP_OFFSET_TICK`,
   `cube_feed.gd` `_receive_state`) and finds 0 in every packet of a held cube on the live desk, so its
   stale-packet rule on ticks never fires and nothing downstream can place such a packet in the authority's
   time. What the wire offers instead: the packet's `hlc`, which counts the authority's commits on that cube
   (order, but not time), and the island heartbeat's `tick` and `durable_tick` (`NetphysFeed.h`), which arrive as
   their own datagrams and so date a cube's packet only to "between these two heartbeats".
2. **The authority never reads the grants** (see "Who may grab"). The experiment that proves the feed gate's
   control passes for the wrong reason: on a freshly seeded zone, before any granted player has grabbed, have a
   player the seed names nowhere grab a cube nobody holds. With grants enforced it is refused; today it commits
   (player 999 did so on this desk, `play_through.gd --player=999`).
