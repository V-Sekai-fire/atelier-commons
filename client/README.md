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

The stand-in needs XR Pilot unpacked, not installed: the release `v0.1.0-dev.6` MSI extracted with
`msiexec /a <msi> /qn TARGETDIR=%LOCALAPPDATA%\atelier-client\xr-pilot\extracted`, and a manifest
`%LOCALAPPDATA%\atelier-client\xr-pilot\oxrsys-runtime.json` that names `liboxrsys-runtime.dll` by its full path
with forward slashes (the manifest in the MSI has a backslash the OpenXR loader refuses). While it runs, OXRSys
listens for a headset on the desk's network addresses.

### Not yet seen in a real headset

The stand-in proves the path from OpenXR poses to cubes another participant sees. It does not show: the session
on the headset's own runtime (frame timing, reprojection, the mirror window); whether 1.6 m back at floor level is
a comfortable place to stand; controller grip poses of real controllers against the `grip` pose the client reads;
hand tracking without controllers (the hands are then untracked and have no cubes); grabbing a cube with a hand
(the pointer hold is still the mouse's); comfort and presence, which no script judges.
