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

**The engine to use now** is a custom build: Godot 4.8-stable with the transport module, speech, the C++ lasso
(`LassoDB`, `LassoPoint`), order-independent transparency and tapered capsule shapes, double precision, Vulkan.
For now it is a file on the desk, under `%USERPROFILE%\Desktop\artemis-test\engine\`:
`transparency-capsules-2\godot.windows.editor.double.x86_64.exe` (and `.console.exe`); when that is absent,
`transparency-capsules\`, then the first custom build in `engine\` itself (no transparency, no tapered shapes),
then the release above. The project asks for Jolt Physics, because the tapered shapes taper only there; the
client has no physics body yet, so nothing else changes with it. The first custom build has a
`BUILD-INFO.txt` beside it that names the engine tree and the branches merged; a pinned source for it is to come.
Every check of `client_checks.sh` passes on it as on the release, and on it the lasso's own cases run instead of
being skipped. `headset_session.ps1` uses it when it is there and the release otherwise; `-Engine` names another.
`client_checks.sh` takes the engine in `GODOT`. An import cache made by one engine is not for the other: use a
checkout for each, or delete `client/.godot` when changing.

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
`GUEST_ELF=`). Under WSL with mirrored networking, Windows reaches these ports on `127.0.0.1`. Run the desk scripts from a
checkout with LF line ends (a clone inside WSL): in a Windows checkout that converts line ends, bash refuses them.

## Running the client

In `client/`, with `godot` the editor binary above:

    godot --path . -- --gw=https://127.0.0.1:7483/zone --disc=http://127.0.0.1:7484/cert-hash --zone=7777 --player=201

| Argument (after `--`) | Meaning |
| --- | --- |
| `--gw=`, `--disc=`, `--cert=`, `--zone=` | The session URL, the certificate-hash URL, a pinned hash, the zone |
| `--player=N` | The player this client acts for; without it, a random one |
| `--body=14,15,16` | The cubes that are the head, left hand and right hand of a tracked person |
| `--poses=SOURCE` | What tracks the person: `openxr`, `file:<path>` (`desk/poses/`), `generator:<name>` or `desktop` |

Before the `--`, `--xr-mode on` starts OpenXR on the active runtime, and `--poses=openxr` after it puts the person in it. The project leaves OpenXR off otherwise, and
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
`desk/poses/head_turn_and_hands.poses` into the pilot (a slow head turn and two hands moving). A second, flat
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

## XR Pilot: the stand-in's headset

XR Pilot is a headset for the OXRSys OpenXR runtime. It does not attach to the registered runtime: an application
loads OXRSys only when its own process has `XR_RUNTIME_JSON` set, OXRSys then announces a streaming server, and a
running pilot connects to it as a headset.

Scripted poses go to one `xr-pilot --agent` process of the installed XR Pilot. `headset_session.ps1 -Mode stand_in`
starts it for the run and stops it after; nothing of it is left running, and nothing is registered at logon. The
script that does it can also be used by hand:

    powershell -ExecutionPolicy Bypass -File client\desk\xr_pilot_resident.ps1 start
    powershell -ExecutionPolicy Bypass -File client\desk\xr_pilot_resident.ps1 status
    powershell -ExecutionPolicy Bypass -File client\desk\xr_pilot_resident.ps1 stop

`start` runs a supervisor that keeps that one pilot alive (it starts it again 2 s after it exits), moves its window
off the screen without activating it and gives the focus back, and passes lines written to the named pipe
`\\.\pipe\atelier-xr-pilot` to the pilot (`... | xr_pilot_resident.ps1 send`). The log (`resident.log`), the
pilot's replies (`resident.replies.log`) and the process ids are in `%LOCALAPPDATA%\atelier-client\xr-pilot\`.
A session that finds a pilot already started this way uses it and leaves it running. `status` names any other
XR Pilot on the desk, and `stop` stops only the one `start` started. `register` and `unregister` write and delete
one file, `atelier-xr-pilot-resident.cmd`, in the user's Startup folder, which would run `start` at logon; it is
not in use.

Measured on 23 December 2026: with a pilot already up, the client had it as its headset 2.4 s, 2.4 s and 2.5 s
after the client started; with the pilot started 3 s before the client, 4 s. The session fails above 10 s.

**Limits.**
- OXRSys listens for a headset on the desk's network addresses while a client runs on it, and the pilot finds it
  by a broadcast. This release (`v0.1.0-dev.6`) has no setting that keeps that to the loopback address.
- With a real headset: the pilot serves only processes given `XR_RUNTIME_JSON`. `headset_session.ps1` in its
  default mode sets none, runs on the active runtime, and is not affected by a pilot.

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

## Joints: bone roll and rotation, shown

`cube_sandbox/joint_display.gd` draws joints in the form rigging tools have settled on:

- **Each bone an octahedron** from its joint (the wide end) to the child joint, with a square cross-section, so
  the root, the tip, the length and the roll all read at a glance; a line shows none of them
  ([Blender manual, armature display](https://docs.blender.org/manual/en/4.2/animation/armatures/properties/display.html)).
  One long face is tinted, on the side of the bone's secondary axis, so a quarter turn of roll shows even with
  the axes off.
- **Each joint's own axes as a tripod**, X red, Y green, Z blue
  ([Maya, display a joint's local axis](https://download.autodesk.com/global/docs/maya2014/en_US/files/CSS_Display_a_joints_local_axis.htm),
  [Maya, joint orientation](https://help.autodesk.com/cloudhelp/2017/ENU/Maya/files/GUID-0FA96723-0CB3-47E8-8881-37CABF6C4E09.htm)).
  The ends differ as well as the colours, for an eye that cannot tell red from green: X ends in a cone, Y in a
  cube, Z in a ball.
- **Rotation away from rest**, in the full mode and only past 5 degrees: twist as an arc round the bone from where
  its mark would be to where it is, swing as a faint line where the bone would lie at rest and an arc from it to
  the bone.

The bone's primary axis is the direction to the child joint, taken from the skeleton and not from a convention
(glTF and VRM fix none); the secondary axis is the joint's own axis least along the bone. Bones and marks take
the scheme's ink and accent colours; the axis colours are fixed.

| | |
| --- | --- |
| `J` | off, bones, bones and axes, full (in a headset: the left controller's upper button) |
| `K` | draw in front of everything, or behind what hides it |
| `--joints=0..3` | the mode to start in |

It draws every `Skeleton3D` that enters the scene, spring-bone chains included, so a loaded avatar gets it with no
further step. A tracked head and two hands have no bones between them (a bone from the head to a hand would
claim a joint that is not there), so they are drawn as tripods alone: your own, and every cube another player
holds, which today is all the wire says of another person's body.

`tests/cube_sandbox/joint_display_test.gd` reads the generated geometry of a three-joint chain whose middle
joint is rolled 90 degrees and swung 30: the marked corner turns 90.00 degrees, the twist arc spans 90.00, the
swing arc spans 30.00, and the tripod's arms are the joint's own axes. Its planted defects, both caught: a bone
that ignores roll (it turns 0 degrees), and a tripod in the parent's frame. Building the geometry of a 55-bone
skeleton takes 2.1 ms a frame for bones and 5.0 ms with every mark, measured headless on a loaded desk; drawing
it was not timed. `tests/cube_sandbox/joint_display_capture.gd` saves pictures of the three modes from two views.

The joint the pointing hand aims at, within 4 degrees, shows its bone's name, and no other joint does. A tripod's
arm is never shorter than 2.5% of its distance from the camera. Not built yet: a wrist control, and the axes'
place along the bone.

## Where the feed drops and regains a peer

`tests/cube_sandbox/visibility_walk.gd` runs two clients in one process against the live desk: a viewer with a
body of three held cubes, and a peer that carries one cube away from the viewer along a line and back. Held cubes
carry no tick, so "fed" is read from the packet's commit counter moving, and every distance is between the
places the cubes were fed back from. The authority carries a held cube toward the hand at its own pace, which
changes with its tick rate, so a step ends when the cube is fed back from where it was asked to go.

A silence of the feed that ends with the peer where it was is counted as a stall of the feed, not as the halo
dropping the peer; one run in seven had one, of more than 0.75 s, with the peer 45 m out.

Seen on 23 December 2026, the same in every run:

| Step | Seen |
| --- | --- |
| The peer walks out to 56 m | dropped with its cube 52.3 m from the viewer's head (52.0 m from the nearer hand) |
| It comes back to 51 m and parks (the control) | not fed for the 5 s: it was not seen before |
| It comes in to 47 m | fed again with its cube 50.3 m from the head (50.0 m from the nearer hand) |
| It goes out to 51 m and parks | fed for the 5 s: it was seen before |
| It walks out to 56 m | dropped at 52.2 to 52.3 m |

So the feed follows halo 0 as written (in at 50 m, kept to 52 m), and the viewer stands at every cube it holds:
the nearest one decides, here a hand 0.3 m nearer than the head. With all of a body within arm's reach that
moves the line by an arm's length. Not settled: what a hand or a carried cube held far from the head does to the
line. A step that moved one hand cube 10 m toward the peer while the head stayed did not move the cube the
script watched, in 240 s, so it shows nothing either way; that step is not in the script.

## A person without OpenXR

Everything the client does with a tracked person reads one thing, a pose source (`cube_sandbox/pose_source.gd`):
the head and two hands, each with a pose in the world, whether it is tracked, and the tick it was read at; the
actions (`grab`, `joint_step`) as down or up; and haptic pulses out, kept as a record. `--poses=` chooses it:

| `--poses=` | The person is |
| --- | --- |
| `openxr` | in a headset. The only source that touches OpenXR (`pose_source_openxr.gd`); the engine needs `--xr-mode on` |
| `file:<path>` | played from a pose file (`desk/poses/`) |
| `generator:<name>` | played from a generator: `still`, `slow_head_turn`, `fast_head_turn`, `hands_crossing`, `hand_reaching_far`, `tracking_lost`, `button_held`, `tracking_jump` |
| `desktop` | at a desk: hold the right mouse button to look, `W A S D` to walk, `Q` and `E` raise the left and right hand, `R` and `F` push the hands out and back, `G` grabs, `B` steps the joint display |

With any source but `openxr` the client does not find, ask or start an XR interface, and the view is a plain
camera at the head. A flat participant on `desktop` has a body like anyone.

**Every check but the last look runs with no OpenXR**, headless, from one command:

    GODOT=<the editor binary> GOLDEN=<the golden vectors> client/desk/client_checks.sh --live

It runs the drawing oracle, the joint display check, the avatar check, the pointing check, the desktop source check (keys through the engine's input,
mouse moves through the source's own handler) and the upstream tests, and with `--live`, against the desk,
the flat play-through, the visibility walk, and `tests/cube_sandbox/person_session.gd`. It fails if any check
fails or any line of any log names OpenXR. `person_session.gd` is the session of a tracked person: the person on
scripted poses and a second participant watching, in one process. It requires:

| Case | Required | Control or planted defect, which must be caught |
| --- | --- | --- |
| follow | the three body cubes move every second for the second participant and are fed within 0.3 m of their poses | a `still` person: no cube moves |
| button | a scripted press steps the joint display once | the button bound to another action: no step |
| tracking lost | a hand that loses tracking is marked lost, is not pushed, and keeps its last pose | a source that reports the lost hand as tracked at the origin |
| tracking jump | the person's own hand is drawn at its pose in the same frame, to 1 mm | the own hand read through the buffer other players' cubes go through: 430 mm off |
| hand reaching far | recorded only, never judged: with the hand asked 9 m out its cube has been fed 0.39 m out in one run and 5.08 m out in another. How fast the authority carries a held cube toward a far hand is not steady, cause not found | |
| point and grab | the right hand aimed 3 degrees off a free cube and `grab` pressed: the authority commits that cube, and the second participant sees it carried 0.4 m | the hand pointing away from every cube grabs nothing |

and that no XR interface is started. `client/desk/headset_session.ps1` stays for the real headset and for an
occasional run on the stand-in runtime; it is the one look through OpenXR, not the check.

## Pointing

The lasso is the engine's C++ module (`LassoDB`, `LassoPoint`). Where the engine the client runs on has it,
`cube_sandbox/pointing.gd` calls it as its header declares it (`LassoPoint.register_point(database, origin)`,
`LassoDB.calc_top_two_snapping_power(source, current_snap, snap_max_power_increase, snap_increase_amount,
snap_lock)`) and adds nothing of its own. On the custom engine build this is what chooses, and the stand-in below
is not used; `pointing_test.gd` asserts that.

Until one does, a **temporary stand-in** chooses what a hand points at, `cone_pick`: the target at the smallest
angle from the hand's ray, among those within 6 degrees of the ray and within 6 m, and the nearer one when two are
at the same angle. It has none of the lasso's snapping: no score, no staying with a target, no locking, so aim
must be more exact with it. It is used only when the engine has no `LassoDB`.

The person's right hand points, and the `grab` action grabs the cube it points at (`G` on the desktop source, the
grip on a controller); the cube then goes where the hand goes. The mouse still drags cubes as before. The joint
display's label uses the same pick, with a cone of 4 degrees. `panel_pixel` gives the pixel of a flat panel under
the ray; it was written here, from the geometry, and is not taken from another project.

`tests/cube_sandbox/pointing_test.gd`, with no server: aimed 3 degrees off each of five cubes half a metre apart
(about 18 degrees between neighbours), to either side, 10 of 10 aims pick the intended cube; aimed between two
cubes inside the cone it picks the nearer in angle, which is what it is defined to do; of two on one ray it picks
the nearer; 8 degrees off, beyond reach, or behind the hand it picks nothing; a panel's four corners and centre
map to their pixels. Its planted controls: a pick that ignores the cone picks the cube behind the hand, and a
panel with its vertical axis flipped maps 1 of 5 points. The lasso's own cases are skipped, with a line saying so,
unless the engine has `LassoDB`. On the custom engine build they run, through the same seam, and pass: 3 degrees
off among five close targets, 10 of 10 aims pick the intended one; the current target is kept under a small
wobble toward its neighbour; a locked target stays when the hand aims at another. The live case is `point and grab` in
`person_session.gd`.

## The avatar

A tracked person can wear one VRM, loaded from a file when the client runs (`cube_sandbox/avatar.gd`):
`--avatar=<path to a .vrm>`, or `--avatar=none`. **No avatar file is in the tree.** Without the argument the
avatar is Mire, from a cache outside the tree, when it has been fetched, and none (the three cubes) when it has
not:

    godot --headless --path . --script res://tools/fetch_mire_avatar.gd

That fetches `VRM_mire.vrm` (52 MB) from `chibifire-stages/character-mire` at
`cc9e4fb76fc523aaa5d26a09facb485f4833c24f`, checks its sha256, and puts it, unchanged, in the user's data
directory (`%APPDATA%\atelier-client\avatars\` on Windows). `tools/MIRE_NOTICE.txt` gives the model's own credit
and licence, as its metadata carries them. Nothing published or deployed from this tree includes it.

Mire's file has a humanoid skeleton of 118 bones and bone chains for the hair, ears, tail and skirt, but no
spring bones. When the client loads it, in memory only, it puts a spring on each of the 18 chains
(`cube_sandbox/avatar_recipe.gd`). It writes no changed copy: the addon's exporter writes VRM 1.0, and the addon
does not read a VRM 1.0 file back outside the editor's importer on these engines, while it does read VRM 0.x, which
Mire's file is. **Mire's hair is opaque by design**: every one of her ten materials is opaque, and 0.0% of the
hair texture's sampled texels are soft alpha, so the client leaves it opaque and this avatar does not exercise the
transparency setting.

- The loader is the VRM addon of `V-Sekai-fire/godot-vrm` at `dfadba0dfb11ea39d53f667d7613bc8c7aa9bcd2`, vendored
  as `addons/vrm` and `addons/Godot-MToon-Shader` with their `LICENSE` files (MIT). The shader addon's path is
  kept, because the materials the importer makes name it. None of that repository's sample models is here.
- The avatar is sized once to the person (its head at rest as high as theirs when first seen), stands under
  their head, turned the way they face, and its head bone takes the head's whole turn. The addon steps the
  model's spring bones. The joint display draws its skeleton, springs included.
- Each arm reaches for its tracked hand through the engine's `TwoBoneIK3D`, from the upper arm to the hand, with
  the elbow drawn down and back. The hands keep the model's rest turn; the tracked hand's turn is not applied yet.
- Two things the solver needs, found the hard way. `TwoBoneIK3D` does nothing for a chain with no pole node, so
  each arm has one. And after the importer has made the skeleton, the skeleton's record of where its bones are
  is out of date (every bone as if it had no rest turn), so a bone posed later is placed from a wrong parent
  and the shoulders collapse; `avatar.gd` sets every pose again once after loading, which makes the skeleton
  work them out afresh.
- What a skeleton's modifiers do (arms solved, springs swung) is in the bones only while the skeleton updates.
  `cube_sandbox/skeleton_probe.gd`, a modifier that changes nothing and runs last, is how the checks read it.
- Where the engine has the setting `rendering/oit/enabled`, the client turns it on when it loads an avatar, so
  that alpha-blended hair is blended whatever its order. `tests/cube_sandbox/avatar_capture.gd` saves pictures of
  an avatar's head and hair and says whether the engine has the setting.
- **The wearer does not see their own head.** Their own avatar is loaded in the addon's `BothLayersWithShadow`
  mode: the meshes as they are go on render layer 12, for anyone looking at the wearer; copies with every
  triangle that follows the head taken out (head, face, hair, ears) go on layer 11, for the wearer's own eyes; and
  a copy that only casts shadows keeps the head's shadow on layer 11. The camera at the wearer's eyes, in a
  headset or flat, does not draw layer 12; the spectator camera does not draw layer 11. Everything else the
  client draws is on layer 1. This mode is used because the wearer and a spectator view can then share one
  loaded avatar. Mire's file marks no mesh for first or third person, so the split is the addon's automatic one,
  by which bones a triangle follows; an accessory hung on a bone outside the head is not hidden. A peer's avatar,
  when bodies are on the tick, is to be loaded whole.
- Capsules on the tracked head and hands, for the springs to collide with, are not built yet.

Maro (`chibifire-stages/character-marocchino`) has no VRM: she is there as `.blend`, `.fbx` with separate textures,
and USD, and is not used yet. The author's licence files for both characters are in
`chibifire-stages/character-marocchino` and `chibifire-stages/character-mille-mire-feuille`.

**Other participants do not see the avatar.** It is local. What another participant sees of a person is still
three held cubes. For others to see an avatar the wire needs, per player: which avatar, as the content address
of its file, so a client can fetch it and know it has the same one; and the tracked parts as parts of a person
(head, left hand, right hand: pose, whether tracked, and the tick), in place of three cubes that only happen to be
held.

`tests/cube_sandbox/avatar_test.gd` and `tests/cube_sandbox/avatar_arms_test.gd` run on Mire from the cache, or on
`-- --avatar=<path>` (`client_checks.sh` passes the path in `AVATAR`). When Mire has not been fetched and no path
is given they print `AVATAR_SKIPPED` and pass. Measured on Mire on 23 December 2026: the head bone is 0.0 mm from
the person's head; an ear's tail swings 159 mm in the head's frame when the person is shaken and 0.0 mm when they
stand, and 4.4 mm with the springs not stepped; a hand in reach has the hand bone 0.0 mm from it, an arm out of
reach points 0.00 degrees off and is stretched to 100.0%, and with the hands swapped a hand is 587 mm off. A
model with no spring bones is reported as such and fails the first check. The first requires that the model loads with `Head`, `LeftHand` and `RightHand`, that the head bone is on
the person's head, that the joint display draws the skeleton, and that a spring's tail swings in the head's frame
when the person is shaken and is still when they stand; its control is the springs not stepped, where the tail
must not swing. The second plays the person through all eight pose generators and judges every frame of each
arm: a hand within reach has the hand bone on it, to 10 mm; a hand out of reach has the arm straight, to 97% of
its length, and pointing at it, to 3 degrees; its control is the two hands swapped, which must fail.

`tests/cube_sandbox/avatar_head_test.gd` counts triangles by render layer, with no window. On Mire: a camera with
the wearer's cull mask draws 0 triangles above the head bone and 37,578 of the body; a spectator's draws 11,036
head triangles; the shadow-only mesh holds the same 11,036; and every skinned mesh, the headless copies
included, follows the avatar's one skeleton, so the springs move them all. Its controls, both caught: the avatar
loaded whole shows the wearer 11,036 head triangles, and so does a camera whose cull mask is not set.

## At a distance: dead reckoning

Between samples a body is drawn inside the interpolation buffer; when no later sample has come it is
dead-reckoned from its newest sample's velocity codes, starting from the sample itself, so there is no jump
between the two (`cube_feed.gd` `_reckoned_metres`). The dead reckoning is the contract's, not the client's own:
`cube_sandbox/motion_predict.gd` is `EntityPacket/Predict.lean` of `V-Sekai-fire/contract-entity-packet`, as
`fdbserver/netphys/netphys_motion_sample.h` has it in C, line for line and in whole numbers. The kernel needs 128
bits, which the script language has not, so `cube_sandbox/wide_int.gd` gives it wider whole numbers. It goes no
farther than 16 ticks past the newest sample, and it covers delay and loss only: when no heartbeat with a later
tick has come for 0.25 s, the authority's time has stopped and bodies stop with it.

- `tests/cube_sandbox/motion_predict_test.gd`: all 512 rows of the contract's `predict_golden.csv`
  (`tests/vectors/`, with where it is from) come out exactly. Its controls: rounding the last division down gets
  356 of 512, and holding the last pose gets 5. A prediction takes about 1.4 ms on these rows, whose lags reach
  255 ticks; the feed predicts once a tick for each body and axis, not once a frame.
- `tests/cube_sandbox/dead_reckoning_test.gd`: 12 ticks past its newest sample a cube is 0 µm from the contract's
  place; it stops at 16 ticks; with the heartbeat stopped it does not move; the control, holding the last pose, is
  366,222 µm off.

Measured on 23 December 2026 against the live desk (authority at 42 to 46 ticks a second), with the client's own
delay, jitter and loss options, each way, 30 s at 60 frames a second, the bot's cube seen by a flat client:

| One way, jitter, loss | Dead reckoning | Frames of 1800 above 3 times the median step | Frames still | Longest arrival gap |
| --- | --- | --- | --- | --- |
| 0 ms, 0 ms, 0% | on | 0 | 0 | 67 ms |
| 0 ms, 0 ms, 0% | off | 1 | 0 | 117 ms |
| 100 ms, 10 ms, 1% | on | 6 | 7 | 367 ms |
| 100 ms, 10 ms, 1% | off | 1 | 0 | 134 ms |
| 150 ms, 10 ms, 1% | on | 1 | 0 | 84 ms |
| 150 ms, 10 ms, 1% | off | 0 | 0 | 100 ms |

At these conditions the 125 ms buffer already covers the jitter and the loss, so dead reckoning hardly shows:
the counts are 0 to 6 of 1800 either way, and the run with 6 had one gap of 367 ms, longer than the buffer and
the 16 ticks together. It will matter with a shorter buffer: the contract's is three ticks, 94 ms at 32 ticks a
second, and the client's is still 125 ms.

A carried cube, as the authority feeds it back, trails the hand by 0.05 m with no added delay, 0.11 m at 100 ms
one way and 0.13 to 0.14 m at 150 ms (a hand going round a 0.25 m circle every 4 s). A grab whose request or
answer is lost is now asked again every half second until the authority answers: at 1% loss a grab was otherwise
sometimes never committed.

**The unit of a velocity code** is the physics substep of 1/64 s, not the island tick
(`layers/vsekaiCommons/design/tick.md`, `entity_packet.md`); the client names it `VELOCITY_SUBSTEP_HZ` and the
16-step limit of dead reckoning is 16 substeps, a quarter of a second. No message carries the unit.

**The prediction is too slow in script for a full halo.** At the lags the client uses, 1 to 16 substeps, one
prediction takes about 0.8 ms, nearly all of it the wide-integer division; 200 bodies, three axes, two
predictions each would be about 950 ms a tick. Today it runs only for a body that has gone past its newest
sample, which is a handful at once, but a burst of loss on a full halo would not fit a frame. Proposed, not
built: first an exact 64-bit path for the common case, taken only when a bound on the operands shows it cannot
overflow, with the wide path kept for the rest and the golden vectors run through both; and the native
extension the distance page names if that is not enough.

**What a person holds follows their hand at once.** The cube is drawn at the hand from the moment of the grab,
see-through until the authority acknowledges it (pending), and solid after. When it is let go, or the authority
refuses the grab, it moves from where the hand left it to the authority's place for it over 0.25 s, and jumps
only when the two are more than 0.5 m apart. A grab the authority has not answered is asked again every
`GRAB_RESEND_SECONDS`, 0.5 s. Measured on 23 December 2026 with `play_through.gd` (a hand going round a 0.25 m
circle every 4 s; 10 ms jitter and 1% loss where delay is added):

| One way | Grab pending | Drawn from the hand, at most | Control: drawn from the feed (`--own-from-feed=1`) | Authority's echo behind the hand |
| --- | --- | --- | --- | --- |
| 0 ms | 48 ms | 0 mm | 38 mm | 0.02 m |
| 100 ms | 234 ms | 0 mm | 121 mm | 0.11 m |
| 150 ms | 344 ms | 0 mm | 155 mm | 0.14 m |

The holder's own view has no trail at any delay; another participant still sees the cube the echo's distance
behind the hand, which is the route's delay and not the client's to remove.
