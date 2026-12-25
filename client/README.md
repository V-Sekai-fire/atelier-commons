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
It is published on the release `v0.0.0-20261224041238-2f0795f5b226` of `V-Sekai-fire/godot-4-8-stable`, with its
build note, checksums and licences, and `nix build .#client-engine-custom-windows` fetches it by hash. The scripts
look for it under `%USERPROFILE%\Desktop\artemis-test\engine\`, so put the two files there:
`transparency-capsules-2\godot.windows.editor.double.x86_64.exe` (and `.console.exe`); when that is absent,
`transparency-capsules\`, then the first custom build in `engine\` itself (no transparency, no tapered shapes),
then the release above. The project asks for Jolt Physics, because the tapered shapes taper only there; the
client has no physics body yet, so nothing else changes with it.
Every check of `client_checks.sh` passes on it as on the release, and on it the lasso's own cases run instead of
being skipped. `headset_session.ps1` uses it when it is there and the release otherwise; `-Engine` names another.
`client_checks.sh` takes the engine in `GODOT`. An import cache made by one engine is not for the other: use a
checkout for each, or delete `client/.godot` when changing.

The engine in `.#godot-engine-source` is a different one, with no WebTransport; the client does not build on it.

## From nothing, one command

On a Windows desk with WSL, `client\desk\walking_skeleton.ps1` starts the whole of the simplest thing and checks it:
the cluster, the authority, a seeded zone and a bot in WSL, then two scripted participants in the client, the
first seeing the bot's cube move and carrying a cube, the second seeing both. It says what is there and what is
missing before it starts anything (`-Check` only says), and opens the project once with the engine, which a tree
that has never been opened needs before anything that names a class of the VRM add-on will load: by hand that is
`godot --headless --path . --import`. `client/GALLS_LAW.md` is the test this came out of.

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

Another player's held cubes are drawn a short time behind their newest packet (three ticks of the contract, 94 ms,
or more when packets come unevenly: see "The delay follows the waits" below), on the straight line between the two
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
| `desktop` | at a desk (see "A person at a desk"): hold the right mouse button to look, `W A S D` to walk, `Q` and `E` raise the left and right hand, `R` and `F` push the hands out and back, `G` grabs, `B` steps the joint display |

With any source but `openxr` the client does not find, ask or start an XR interface, and the view is a plain
camera at the head. A flat participant on `desktop` has a body like anyone.

**Every check but the last look runs with no OpenXR**, headless, from one command:

    GODOT=<the editor binary> GOLDEN=<the golden vectors> client/desk/client_checks.sh --live

It runs the drawing oracle, the checks of the kernel, the delay, the resend wait, the party and featuring, the joint display check, the avatar check, the pointing check, the desktop source check (keys through the engine's input,
mouse moves through the source's own handler) and the upstream tests, and with `--live`, against the desk,
the flat play-through, the visibility walk, placing, Liking, and `tests/cube_sandbox/person_session.gd`. It fails if any check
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
avatar is Mire, from a cache outside the tree: with springs and colliders in her file when that has been made, her
author's file when only that has been fetched, and none (the three cubes) otherwise:

    godot --headless --path . --script res://tools/fetch_mire_avatar.gd
    node tools/make_mire_vrm.mjs <avatars>/VRM_mire.vrm <avatars>/mire_springs.vrm

`nix build .#mire_springs` makes the second file too, with its notice and licence, and checks it.

**The springs' steps.** The format has a spring's drag act once a step and not by the second, so a stepper that steps
once a frame, as the addon's does, hangs the same file looser at 144 frames a second than at 72. The hair library
(`avbd_hair/native/spring_chains.hpp`, `cube_sandbox/spring_chains.gd`) steps them 60 times a second at every frame
rate and shows the turn between the last two steps. The arms are posed first, then the constraints are evaluated,
then the springs are stepped. Without the library the addon's stepper stays at work.

The first line fetches `VRM_mire.vrm` (52 MB) from `chibifire-stages/character-mire` at
`cc9e4fb76fc523aaa5d26a09facb485f4833c24f`, checks its sha256, and puts it, unchanged, in the user's data
directory (`%APPDATA%\atelier-client\avatars\` on Windows). `tools/MIRE_NOTICE.txt` gives the model's own credit
and licence, as its metadata carries them. Nothing published or deployed from this tree includes it.

**Springs and colliders in the file.** Her author's file is VRM 0.x, with bone chains for hair, ears, tail and skirt and
no spring bones. `tools/make_mire_vrm.mjs` makes a VRM 1.0 from it, with both by the standard (`VRMC_springBone`), so
that every program that reads the format moves her alike. Its parts serve any avatar: `vrm_one.mjs` (VRM 0 to 1, T-pose),
`body_colliders.mjs` and `hang_springs.mjs`. How stiff a chain is follows from how far it may lean in all: the leans of
its joints add up, so a long chain must be stiffer than a short one. Where the client loads the author's file itself, it
adds springs in memory only (`cube_sandbox/avatar_recipe.gd`).

The colliders follow a human skeleton, MS-Human-700 (LNS Group, MuJoCo Menagerie, Apache-2.0): which segments there are and
where each is thick. No number of it is in the program; places and radii are fitted to the avatar's own skin at rest.

- *Joints.* Its hip joints are 0.155 m apart and hers 0.200; its thigh is 0.404 m and hers 0.410, shin 0.400 and 0.451,
  upper arm 0.291 and 0.289, forearm 0.244 and 0.240. Its shoulders are 0.341 m apart and hers 0.190, so that her shoulder
  joint lies inside the chest and the arm needs a shape of its own for the ball of the shoulder. She has one bone each for
  waist and chest where it has 17 vertebrae, and no upper chest.
- *Bending.* From straight to a right angle, its muscles at the front of the hip go from 22 to 38 mm off the joint and at
  the back from 57 to 46; behind the knee from 40 to 57, before it from 50 to 30; at the shoulder they hardly change. The
  front of a sitting person's hip is where a skirt goes through, then the shoulder with the arms up, then the chin.
- *More than one shape.* The thigh is thick above and thin below, the shin has its calf in the upper half: two capsules each.
  The pelvis is wider than high with the seat on both sides behind: four shapes. Ribs, breast and shoulder girdle are six,
  the girdle on the shoulder bones. The hand is flat: two capsules side by side. 39 in all.

A raised thigh pushes the chains of a skirt off to both of its sides, and the cloth between them goes through it, however
many joints they have. So what carries each chain turns by a share of either thigh's turn (`VRMC_node_constraint`), and
colliders do the rest; there are 14 chains of four joints where the author has seven of two.

`tools/check_springs.mjs` moves the bones through the client's own stepper with no engine: 27 seconds of a scripted person
(ahead, backwards and sideways, stops, a half turn, a corner, the head turned and nodded, arms up, sitting down) at a stroll
of 1.5 m/s and at the client's own 4 m/s with stops in an eighth of a second, and `engine_walk.json`, the bones of the
client's own avatar on a walk that ends in a deep crouch. It measures the visible mesh, not the joints. Allowed: 5 mm in the
skin at 95% and 15 at worst, 35 degrees of lean, 0.5 s to stand still once the body does, 10 mm past the place, and 5 mm
between 144 and 72 frames a second. That last limit was 3 mm until 24 December 2026; the coordinator of the work raised it,
since the skirt that stays out of the thighs in a crouch comes to 3.6 mm and nobody sees that between two computers.

| In the skin at worst, mm | 1.5 m/s | 4 m/s | the client's walk |
| --- | --- | --- | --- |
| Skirt | 0.4 | 4.1 | 20.2 (the crease at the hip, crouching: the known failure) |
| Side bangs | 10.2 | 10.8 | 0.3 |
| Ears | 9.7 | 8.1 | 0.0 |
| Tail | 0.0 | 0.0 | 3.9 |
| Ahoge | 0.0 | 0.0 | 0.0 |

At 95% all of it is 0.0. Hair leans 34 degrees at most, the side bangs 22, the skirt 34; everything stands still within
0.02 s of the body; 1.1 mm past. On the client's walk the body never stands still for longer than 0.18 s, so it says nothing
about settling. The skirt's swing is counted against the hips (the format's `center`), so that going fast does not press
it into the thighs. Two controls must fail: the file without its colliders, and every kind put into the hips, which the
measurement must see there. That second one is here because the measurement twice called what was in the body outside it.

Look at her too: the numbers passed a skirt that stood up as she sat. `tools/view.mjs` draws her on the processor, springs
at work but without the client's shaders (it needs `ffmpeg`; REPLAY is `avbd_hair/native/spring_chains_replay.cpp`, compiled).
Sitting, from the front and the side, then in the deep crouch, from the front and from above:

    node tools/view.mjs REPLAY mire_springs.vrm OUT.png 440 script@23.5@20@.95@1.9@hips script@23.5@90@.95@1.9@hips walk@13.9@0@.95@1.9@hips walk@14.17@-25@1.35@1.2@hips

What it does not do:

- Hands and forearms go through the skirt. With the client's hands at rest they are beside it, and as colliders they lifted
  it now from outside and now from within.
- The back hair goes more with the head than with its chain in the author's weights. No spring takes it out of the way:
  it goes up to 18.7 mm into the body as she stops from a side step, 15.7 looking up, and an arm held straight up goes through it. The check says so and does
  not count it.
- The front and side hair is all but fixed to the head in those weights (no vertex goes with its chains by a fifth), so its
  springs hardly show.

**Where Mire and Maro stand** (24 December 2026, work stopped here).

**Mire's file is `mire_springs.vrm`, sha256 `9ace2c9370aad61fb1d2d57479d7ff357e7e176b461a6ae4d5786378bfb3cd40`** (25 December 2026).
The one before, `1ee0cc23...`, must not ship or be filmed: when she sits, the front of its skirt stands up and leaves her
uncovered.

- The share of the thighs in the skirt (`RIDE` in tools/make_mire_vrm.mjs) is .65. It was chosen by a rule written before
  the run, over .60 to .85 in steps of .05: she must be covered when she sits, every limit but the skirt's depth must hold,
  and of those the smallest crease wins, the one nearer .60 within a millimetre. With .60 the skirt leans 35.16 degrees on
  the client's walk, and 35 are allowed. From .75 on she is not covered. .65 and .70 are left, with creases of 20.2 and 19.8 mm.
- The crease at the hip is 20.2 mm deep when she crouches. `tools/check_springs.mjs` names it as a known failure that shows
  in every run; the limit stays at 15.
- The check measures a sitting wearer: how far the front of the hem is from the nearer thigh bone, 95% of it. 198 mm are
  allowed, between a file that was seen covered (139) and one that was seen uncovered (257). The new file has 144.9, and
  the old one fails with 257.4. The limit comes from two pictures of one avatar, and has not been tried on another.

- Proved: `tools/check_springs.mjs` passes with both of its controls, at a stroll, at 4 m/s and on the client's own walk.
- Not proved: the client's own engine has not loaded this file. It loaded the one before (`a3898007...`), with its springs and
  constraints; nixpkgs' Godot 4.7.2 has loaded this one. `cube_sandbox/twist_constraints.gd` and the stepper that goes by
  time (e5867faa) had not run in any engine when this was written. No film has been drawn; there are pictures drawn by the
  processor, without the client's shaders.
- Seen in those pictures, and in no number: when she sits, the front of the skirt stands up and leaves her uncovered; with .6
  it lies on her thighs. In a deep crouch, seen from above, her shorts and thighs show through the skirt at both hips with
  either share. Giving the cloth there a share of the thigh's weight did not help.
- `tests/mire_film/mire_before_and_now.sh` is to film her before and now. It has never been run; only its assembling of the
  project was tried. It refuses the present file.
- The other weak places are above: back hair, hands and forearms through the hem, an arm held straight up.

*Maro* (Marocchino by Mohka Noir, Apache-2.0) is begun and not finished. `tools/make_maro_vrm.mjs` makes a VRM 1.0 of her from
the author's FBX and pictures, which `tools/maro_sources.json` names with commit and sha256: `Marocchino.fbx` is
`52a645cd20990e354eb06b1a6560465bf13b05d6505423c2bce01e2809d5d288` in `chibifire-stages/character-marocchino` at
`dcd38ff7f6f2ea10a584dca383a6b7c3fab27d36`. She has the humanoid map, the T-pose, expressions, sweater, stockings and shoes,
MToon materials, springs and colliders, and looks whole in pictures drawn by the processor. Left to do:

1. Springs: the check fails. The outer locks of the back hair go 30 mm and more into the upper arms (1 to 2% of them) when
   she goes backwards or turns her head, the side locks 27 into raised arms, the tail 24 into hips and thighs.
2. The proof that with the arms as the author has them no vertex is off by more than 0.1 mm, and a look at the shoulders.
3. To decide: horns, ears and tail are one mesh, the cow set. Only the tail is kept now. Of the bikini the lower part is.
4. A notice like tools/MIRE_NOTICE.txt with the author's licence beside it, a build in the flake with the sum, and the client's
   constants for her.
5. MToon by eye beside the author's pictures, then the engine.

**Mire's hair is opaque by design**: every one of her ten materials is opaque, and 0.0% of the
hair texture's sampled texels are soft alpha, so the client leaves it opaque and this avatar does not exercise the
transparency setting.

- The loader is the VRM addon of `V-Sekai-fire/godot-vrm` at `dfadba0dfb11ea39d53f667d7613bc8c7aa9bcd2`, vendored
  as `addons/vrm` and `addons/Godot-MToon-Shader` with their `LICENSE` files (MIT). The shader addon's path is
  kept, because the materials the importer makes name it. None of that repository's sample models is here.
- The avatar is sized once to the person (its head at rest as high as theirs when first seen), stands under
  their head, turned the way they face, and its head bone takes the head's whole turn. The joint display draws its skeleton, springs included.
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

## Hair that moves

An avatar's hair is moved by the editor's own solver (`editor/src/physics/core`, one Slang source), compiled as an
engine extension in `avbd_hair/native`. `avbd_hair/hanging_hair.gd` puts it on when a file with the avatar's name and
the ending `.strands` lies beside the avatar. When that file is missing, of another version or only half there, or the
library is not built, the avatar keeps its springs and the log says why in one line.

`nix build .#avbd_hair` makes the library for Linux and Windows. `nix build .#mire_hair` makes a folder with Mire's
own file, unchanged, the hair file made from it by `tools/make_mire_hair.mjs`, and their licence. Nothing of either is
in this tree.

The file holds the hairstyle and the solver's memory, and either strands to draw or the avatar's own hair mesh with the
guides each vertex goes with. Mire has the second: she keeps her own hair, its colour and its shading.

No frame waits for the solver: what is drawn is the last result, on the head where it is now. Other people's hair moves
nearest first, for as many as fit in `hidama/hair_solver_milliseconds` (3 by default) a frame; the rest have it at
rest. The solver runs on the engine's worker threads, as many as the file has groups of guides: 8 for each avatar.

`gates/avbd_core.sh` compares the solver's C++ with the page's WebAssembly bit for bit. `gates/avbd_hair.sh` builds both
outputs above and, on a desk that runs Windows programs, plays the page's recording through a skeleton in the engine;
elsewhere it says that this part was not run.

Known limits:

- No real headset has shown it, and no recorded person has moved it: only scripted walks and turns.
- The hair mesh is shaded with the normals it has at rest.
- Hair casts no shadow of its own strands on the face.
- After jogging and in quick turns, an inner lock passes the one over it by up to 6 mm.
- The hair of the deployed editor still runs on that page's older solver. `editor/tests/physics/site_motion.test.mjs`
  compares the two on six movements of a head: the tips swing 1.0 to 1.3 times as far as that page's do.

## At a distance: dead reckoning

Between samples a body is drawn inside the interpolation buffer; when no later sample has come it is
dead-reckoned from its newest sample's velocity codes, starting from the sample itself, so there is no jump
between the two (`cube_feed.gd` `_reckoned_metres`). The dead reckoning is the contract's, not the client's own:
`cube_sandbox/motion_predict.gd` is `EntityPacket/Predict.lean` of `V-Sekai-fire/contract-entity-packet`, as
`fdbserver/netphys/netphys_motion_sample.h` has it in C, line for line and in whole numbers. The kernel needs 128
bits, which the script language has not, so `cube_sandbox/wide_int.gd` gives it wider whole numbers. It goes no
farther than 16 substeps (a quarter of a second) past the newest sample, where the body is held. Late or lost
packets say nothing about the authority's time; only its heartbeat does. A heartbeat that repeats the tick of the
one before states that the island's time has stopped, and that island's bodies go back to their newest samples at
once; a later tick starts them again. (The heartbeat is to carry a time scale; until it does, a repeated tick is
how it says so. In seven runs of 45 s the live island's heartbeat never repeated a tick: 0 of about 300 each.)
The rule before this one stopped bodies when no heartbeat with a later tick had come for 0.25 s. That froze them
on an ordinary gap: in the run below with a 367 ms gap the 7 still frames were that rule, 117 ms at 60 frames a
second, and it also threw the body back to its newest sample.

- `tests/cube_sandbox/motion_predict_test.gd`: all 512 rows of the contract's `predict_golden.csv`
  (`tests/vectors/`, with where it is from) come out exactly. Its controls: rounding the last division down gets
  356 of 512, and holding the last pose gets 5. A prediction takes about 1.4 ms on these rows, whose lags reach
  255 ticks; the feed predicts once a tick for each body and axis, not once a frame.
- `tests/cube_sandbox/dead_reckoning_test.gd`: 12 ticks past its newest sample a cube is 0 µm from the contract's
  place; it stops at 16 substeps and is held; through a 400 ms gap in every arrival it goes on to that horizon
  (488,296 µm) where the earlier rule, kept as a control, has it back at 0; a heartbeat stating stopped time takes
  it from 183,111 µm to 0 at once, and another island's heartbeat or one out of order does not; the control,
  holding the last pose, is 366,222 µm off.

An earlier measurement, on 23 December 2026, with the 125 ms buffer and the earlier stall rule (authority at 42 to
46 ticks a second; the client's own delay, jitter and loss options, each way; 30 s at 60 frames a second; the
bot's cube seen by a flat client):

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

**What the prediction costs.** Through the wide numbers one prediction takes about 0.8 ms at the lags the client
uses, which for 200 bodies, three axes and two predictions each would be about 950 ms a substep. So the kernel has
a second path in the language's own 64 bits (`motion_predict.gd` `displacement_fast`), taken only when a bound
shows it cannot overflow: a lag of at most 16 substeps and scaled accelerations of at most 2^29, which with no
later sample means a velocity code that changes by at most 4096 over the lag from one sample to the next (256
codes at 16 substeps, about 16 m/s^2). The head of the function derives the bound. Anything outside it goes through
the wide numbers, which stay the oracle. `motion_predict_test.gd`: the 512 golden rows are exact through whichever
path each takes and through the wide path alone (none of them is inside the bound: their codes jump by
thousands); of 3000 seeded cases the 64-bit path answered 1702 and agreed with the wide path on every one; with
the bound set far too loose it answered 2955 and was wrong on 556, which is the control. 200 bodies a substep,
moving at a few metres a second, cost 5.7 ms, all on the 64-bit path: it fits, and it is paid only for bodies
past their newest sample. No native extension is built.

**What a person holds follows their hand at once.** The cube is drawn at the hand from the moment of the grab,
see-through until the authority acknowledges it (pending), and solid after. When it is let go, or the authority
refuses the grab, it moves from where the hand left it to the authority's place for it over 0.25 s, and jumps
only when the two are more than 0.5 m apart. Measured on 23 December 2026 with `play_through.gd` (a hand going round a 0.25 m
circle every 4 s; 10 ms jitter and 1% loss where delay is added):

| One way | Grab pending | Drawn from the hand, at most | Control: drawn from the feed (`--own-from-feed=1`) | Authority's echo behind the hand |
| --- | --- | --- | --- | --- |
| 0 ms | 48 ms | 0 mm | 38 mm | 0.02 m |
| 100 ms | 234 ms | 0 mm | 121 mm | 0.11 m |
| 150 ms | 344 ms | 0 mm | 155 mm | 0.14 m |

The holder's own view has no trail at any delay; another participant still sees the cube the echo's distance
behind the hand, which is the route's delay and not the client's to remove.

**The delay follows the waits.** How far behind its newest packet another participant is drawn is no longer a
fixed 125 ms (`cube_sandbox/jitter_buffer.gd`): it is the 97th percentile of the last 256 waits between a held
cube's packets, never under three ticks of the contract (94 ms, `tick.interpolation_buffer_ticks`) nor over eight
(250 ms), and it moves toward that at 0.05 s a second, so drawn time runs a little fast or slow and never jumps.
`--buffer-ms=N` fixes it; `--buffer-floor-ticks`, `--buffer-ceiling-ticks` and `--buffer-percentile` move the
bounds. The percentile, the ceiling and the slew are provisional. `tests/cube_sandbox/jitter_buffer_test.gd`
(no server): on a feed sent every tick the delay is the floor with 5 ms of jitter and 0.1% loss, and with 30 ms and
2%; with 200 ms and 20% it is 183 ms and 1.3% of draw instants run past the newest packet; following the median
wait, or holding the floor, runs past at 15.4% and is caught.

Measured again on 23 December 2026 against the live desk, 45 s at 60 frames a second, the bot's cube seen by a
flat client. Each row is one run, and its columns are the same packets drawn three ways, so they compare like
with like (`tests/cube_sandbox/smoothness.gd`). The conditions are those of
`layers/vsekaiCommons/design/distance.md` for the far participant with the authority near the other one: half the
round trip each way, with the page's jitter and loss.

| Condition (one way, jitter, loss) | Longest wait between packets | Frames past the newest packet at 3 ticks | Still frames: 3 ticks, dead reckoning off | Still frames: 3 ticks, dead reckoning on | Frames above 3 times the median step: off, on | As it was (125 ms, off): still, above |
| --- | --- | --- | --- | --- | --- | --- |
| The desk (0 ms, 0, 0%) | 1150 ms | 230 | 212 | 135 | 28, 29 | 198, 27 |
| 100 ms, 10 ms, 1% | 1167 ms | 174 | 164 | 88 | 19, 23 | 153, 20 |
| 150 ms, 10 ms, 1% | 717 ms | 107 | 98 | 22 | 18, 22 | 86, 17 |
| New York-Tokyo typical (94.5 ms, 5 ms, 0.1%) | 1100 ms | 110 | 106 | 73 | 15, 17 | 99, 13 |
| New York-Tokyo bad (120.5 ms, 30 ms, 2%) | 1333 ms | 74 | 70 | 55 | 15, 16 | 68, 22 |
| London-Sydney typical (141.5 ms, 5 ms, 0.1%) | 650 ms | 128 | 121 | 48 | 20, 25 | 107, 21 |
| London-Sydney bad (179.5 ms, 30 ms, 2%) | 166 ms | 2 | 1 | 0 | 38, 38 | 0, 44 |

What the table says:

- Dead reckoning now shows. With the delay at three ticks, the frames in which a body stood still fall by a
  fifth to three quarters when it is on. What is left is the body held at the horizon: every run but the last had
  a wait of 0.65 to 1.3 s, far past the delay and the quarter second together. Those long waits are the desk's
  (the machine was loaded, and the authority ticked at 34 to 49 a second), not the route's: they are there with
  nothing added.
- It costs a few frames of jump: 1 to 5 more frames above three times the median step with it on. When the next
  packet comes the body goes straight to the true place from the reckoned one. Blending that correction over a
  few frames is not built.
- The followed delay stayed at its floor in every run: the 97th percentile of the waits was under 94 ms each
  time, so its columns were the same as the three-tick ones and are left out.
- In the last row nothing stalled, and 38 frames were still above three times the median step: with 30 ms of
  jitter each way a packet's arrival time is a poor stand-in for when it was made, and a held cube's packet
  carries no tick to use instead (the first of the two authority defects above).

**Asking again.** A grab or a release the authority has not answered is asked again after about the time its
answers take, not after a fixed half second (`cube_sandbox/round_trip.gd`): a smoothed value and its deviation
from request and answer pairs, kept as a transport keeps them; the wait is the smoothed value plus
`DEVIATIONS` (4) deviations plus `COMMIT_ALLOWANCE_SECONDS` (13 ms), never under `FLOOR_SECONDS` (100 ms) nor over
`CEILING_SECONDS` (1 s), `INITIAL_SECONDS` (0.5 s) before any answer has been timed, and doubled on each further
asking. Only a request sent once gives a sample. `--resend-ms=N` fixes the wait. All provisional. Asking twice is
safe: for a grab by the player who already holds the cube the authority writes the same rows again and answers
committed (`rebacApply` in `fdbserver/netphys/NetphysCore.h` refuses only a cube held by another), and the hold
starts again from where the cube then is. Its "already landed" test (`rebacLanded`) is for its own retry of an
unknown commit and is not what makes a client's repeat safe. One thing found on the way: an answer names the cube
and not the request, so the late answer to a release sent twice was taken for a refusal of the next grab of that
cube. The client now takes a refusal that comes within one wait of a release sent again for that release's;
the answer should name its request.

How long a grab took to be acknowledged when its first request was lost (`tests/cube_sandbox/grab_recovery.gd`,
six lost grabs a run, the median; the far participant of each route):

| Condition | An answer takes | Wait that follows the answers | Lost grab acknowledged, following | Lost grab acknowledged, fixed 0.5 s |
| --- | --- | --- | --- | --- |
| The desk | 31 ms | 100 ms | 124 ms | 517 ms |
| New York-Tokyo typical | 225 ms | 275 ms | 551 ms | 724 ms |
| New York-Tokyo bad | 320 ms | 399 ms | 759 ms | 800 ms |
| London-Sydney typical | 337 ms | 404 to 420 ms | 800 to 835 ms | 814 ms |
| London-Sydney bad | 428 ms | 575 ms | 1035 ms | 924 ms |

The gain is where the route is short. On London-Sydney the fixed half second was already about right, and in
the bad case it is shorter than the answers' time plus four deviations and so recovers sooner; it is also only
65 ms above the answer's time there. `tests/cube_sandbox/round_trip_test.gd` (no server) holds the estimator to
its floor, ceiling and doubling, and to asking again for nothing in under 2% of answers; a wait of the floor alone
at a distance (100%) and a wait with no deviations added (50%) are caught.

## Placing, the party, and the Like

All of this is the client's half of the game loop of `layers/vsekaiCommons/design/CORE.md`. No authority has a
build command, announces a party or keeps a Like, so what is not the authority's is local and says so.

**Placing.** Letting go of a cube with the hand slower than 0.25 m/s is a placement: the last pose goes up with
no velocity, so the cube is put down at rest where the hand is (in the air it then falls: the authority's physics
goes on). Faster is a throw and no placement. A placement
is pending, and drawn see-through, until the authority has answered its release as committed and fed the cube
back as nobody's, in one place for 0.25 s; only then is it recorded (`placements` in `cube_sandbox.gd`), with the
authority's commit counter on the cube, its place, and three times: to the answer, to the first sight of the cube
as nobody's, and to the record, which holds the wait for rest. A placement another player took first, or one the
authority refused, is not recorded. `--circle=` and `--creator-name=` say who makes what this person places, and
a build shows "circle / creator name" and its Likes; never a player number or an account.
`tests/cube_sandbox/placement.gd` (live, two clients): three placements were answered and echoed in 28 to 122 ms on the desk
and recorded 375 to 753 ms after the hand let go (the 0.25 s of rest and the cube settling onto the floor), each
within 0.01 m of the hand and fed to the second participant within 0.01 m of the record. How near the record is to
the hand is printed and not judged: the authority brings a held cube to the hand at a limited speed, and on a
loaded desk a cube was let go 0.15 m short of it. Controls: with every datagram of the placing client lost for
0.3 s the placement stays pending and unrecorded, and is answered when the network returns, 0.5 to 0.65 s after the
hand let go; a cube let go at 1.5 m/s is no placement. The checks put each cube back where they took it from.
They do not use the reset: a reset ends the bot's hold, and the bot does not take its cube again.
The 0.3 s of that control is not a free choice: it is bounded by the authority's hold lease. A release first
heard more than a second after the last push is refused, so a longer silence turns a placement into no placement.
That lease against a slow release is a defect, being fixed on the authority's side; when it is, the control's
window can be as long as the silence it is meant to show.
The authority ends a hold itself after a second without a push, and then refuses the release: a placement unheard
for longer than that is not recorded, and the cube is where the authority left it.

**The party's schedule.** `cube_sandbox/party_schedule.gd` is the seeded schedule of `party.md` and `core.json`'s
`event` in whole numbers: `splitmix64` from the seed, a point every 1920 ticks, each a jump of 500 m from the last
in a drawn direction, reflected into the region. Two things are this client's choices, because the pages do not
fix them, and both are provisional: the region is a square of 1000 m half-width less the 100 m margin, and the
direction is a drawn lattice vector scaled with a whole-number square root (the file's head states it exactly).
`layers/vsekaiCommons/design/party_vectors.json`, outside the project and shared with the authority's side, holds 38 vectors (seed, period, point before, jump, bound, point) written by
another program from that statement, for the authority's side to agree with.
`tests/cube_sandbox/party_schedule_test.gd`: all 38 agree, 16 of them reflected; the generator gives
`splitmix64`'s published outputs; 1996 periods stay inside the bound. Planted: another seed's stream disagrees on
38, a jump not reflected on exactly the 16, a point that forgets the point before on 33.

**The beacon.** `--party-seed=N` shows the party: a pillar and a ring of its radius at its point, and at the left
wrist (low in front of the camera without a tracked person) a level arrow toward it, the distance and the seconds
to the next move, marked "local preview". It follows the island's heartbeat, at two of this authority's ticks to
one of the contract's. `tests/cube_sandbox/party_beacon_test.gd` checks the point, the arrow from either side of
the party, the countdown and the words. `cube_sandbox/provisional_commands.gd` lays out a party command and a
Like command as `commands.md` lays a command out, with numbers that are not reserved; the client reads them and
sends neither, since today's authority would take any 100 bytes it does not know for a pushed pose.

**The Like.** A tracked person points at a build and gives it a Like (`L` on the desktop source; the right
controller's lower button in a headset, which has not been tried on one). It is give-only: once a person a
build, nothing to take it back with. A cube with no confirmed build on it, a pending placement among them, has
nothing to Like. The count is shown on the build with "(local)": `cube_sandbox/likes.gd` keeps it in the client.
`tests/cube_sandbox/like_session.gd` (live, two clients handed one `likes.gd` between them, standing in for the
authority; the Likes are given by calling the client, not by pointing): three builds of two circles; counts 2, 1
and 1; both clients show each build's circle, creator name and count; a second Like from the same person, a Like
on a pending placement and a Like on an unplaced cube are refused.

**What is featured.** `cube_sandbox/featuring.gd` is the proposed rule of `party.md` as a function of the rows
and the seed: four slots a period, Likes counted over 60 periods, a sit-out of 4, one slot a circle, the first
slot kept for work never featured, the rest drawn with weight 1 plus recent Likes, the three tiers taking turns.
The tiers are bands of a circle's Likes (under 10, under 100, more) and are never shown. The file's head states
the draws exactly, and `layers/vsekaiCommons/design/featured_vectors.json`, shared likewise, holds three scenarios, 34 periods, written by another
program from that statement. The beacon lists the period's featured builds. `tests/cube_sandbox/featuring_test.gd`:
the vectors agree; over 240 periods of a world with one great circle, six middle ones and new work every period,
something new is featured every period, no circle holds two slots, no build returns inside its sit-out and every
tier is featured every period; a build with nine Likes is featured 7 times in 60 periods against 1.17 for one
alike without, and the leader in 13% of periods. Each rule taken away is caught: no kept slot, 104 periods with
nothing new; no sit-out, 248 early returns; no circle limit, 86 double slots; one scale for all, a tier waits 27
periods; Likes ignored, 2 times against 1.19; the strict top of the list, the leader in every period and nothing
new in 239.

**The correction after dead reckoning is blended.** When a packet comes for a body that was being reckoned, the
true place is not the reckoned one. The body keeps the difference as an offset that runs out over
`BLEND_SECONDS` (0.2 s), and a difference over `BLEND_MOST_METRES` (0.5 m) is made at once; both provisional
(`cube_feed.gd` `smoothed_pose`). `dead_reckoning_test.gd`: a correction of 20 mm is drawn in steps of at most
1.6 mm and ends on the true place; made at once, the control, it is one step of 19.7 mm. Against the live desk on
24 December 2026, 45 s a run, the delay at three ticks, the same packets drawn both ways:

| Condition | Longest wait | Frames past the newest packet | Above 3 times the median: at once, blended | Largest step: at once, blended |
| --- | --- | --- | --- | --- |
| New York-Tokyo typical | 67 ms | 0 | 0, 0 | 4.2 mm, 4.2 mm |
| New York-Tokyo bad | 83 ms | 0 | 2, 2 | 7.2 mm, 7.2 mm |
| London-Sydney typical | 300 ms | 16 | 4, 1 | 25.2 mm, 11.8 mm |
| London-Sydney bad | 200 ms | 9 | 47, 47 | 10.0 mm, 8.7 mm |

The desk was quiet for these runs, so only two of them reckoned at all; where one did, the jumping frames went
from 4 to 1 and the largest step from 25.2 mm to 11.8 mm. The blended drawing had 2 to 4 still frames that the
other had not, cause not looked into. The 47 frames of the last row are the arrival-time jitter described above,
which the blend does not touch.

**The head, in pixels.** `tests/cube_sandbox/avatar_head_render.gd` needs a renderer, so it runs with a window
kept off the screen and is not in `client_checks.sh`:

    godot --path . --position 4000,3000 --resolution 640x640 --script res://tests/cube_sandbox/avatar_head_render.gd

Every mesh is painted by where its surface is after skinning: magenta inside a ball of 9 cm around the head,
green elsewhere. From the left eye and from the right, with the head level, down 35 degrees, down 70, up 40, and
turned 55 degrees over a shoulder and down, no frame holds a magenta pixel (0 in all ten), and looking down the
body fills 169,000 to 296,000 of 409,600 pixels. The controls show the head: with the camera's cull mask not set,
and with the avatar loaded whole, 156,000 pixels each in their worst view. With the model's own materials and a
sun behind, looking far down, the head's shadow darkens 50,773 pixels of what the wearer sees (it falls on their
own chest) against the same frame with the shadow-only meshes taken away. Both eyes here are cameras of the
check, 32 mm either side. A right-eye frame out of the stand-in headset was not captured: its video goes to the
XR Pilot already running in the tray, and a second one is not started beside it.

**Arm length, found as the person moves.** Nobody is asked to hold a pose (`cube_sandbox/arm_calibration.gd`).
Stature is the highest the eyes have been, over 0.936. The shoulders are placed under the head at 0.818 of
stature, 0.129 of it either side, turned by a slow following of the head's turn (0.6 s), so that a quick look
aside does not swing them. Each arm starts at 0.332 of stature, shoulder to wrist. Once a hand has been more than
0.9 of that from its shoulder, the arm's length is the most the 98th percentile of the last 600 distances has
been, kept within 0.85 to 1.15 of the start and changed by at most 2 cm a second. A hand is then carried over to
the avatar: as far along the avatar's own arm, from the avatar's own shoulder, so the avatar's arm is straight
exactly when the person's is. The proportions are Figure 4.1 of D. A. Winter, *Biomechanics and Motor Control of
Human Movement*, fourth edition, which the book gives as prepared by Drillis and Contini (1966); the figure was
read and the five numbers are as printed (0.936, 0.818, 0.129, 0.186 and 0.146).

`tests/cube_sandbox/arm_calibration_test.gd` (no server, no avatar): a scripted person 1.70 m tall with a 0.56 m
arm works with the elbow bent, straightens it once, and goes on. Before that the length is the 0.564 m from
stature; after it 0.566 m; it changes at most 0.020 m/s; looks aside of 35 degrees twice a second sway the
shoulder 0.029 m; at the person's full reach an avatar with a 0.47 m arm has its hand 0.0000 m off its own full
reach. Controls, each caught: an arm of 0.66 m is found as 0.649 m (the upper bound); an elbow never past 120
degrees is not converged and stays at 0.564 m; without the carrying over the avatar's hand is 0.153 m off its
full reach; with the chest turning as the head does the shoulder sways 0.131 m.

What it cannot do. A head and two hands do not tell hips, legs or spine, the chest's turn beyond the slow
following, a shrugged shoulder, or where the elbow swings. Arm length and shoulder width trade against each other
unless the person reaches both sideways and forward. A controller is not a wrist, and the offset is not found.
An arm shorter than 0.9 of the start is never accepted, since no sample passes the gate. And a hand carried over
is no longer where the person's hand is: with an avatar of other proportions the avatar's hand and the cube it
holds are drawn apart by the difference. `calibrate_arms` on the avatar turns the carrying over off. This has
run on scripted poses only, not on a person.

## Colliders: the tapered capsule

`client/design/tapered_capsule_collider.md` is the design. The project reads and writes standard VRM only. An
extension that put a tapered collider into a VRM file was built here and is withdrawn: no code reads or writes
it, and nothing of the client's own goes into a VRM file. What is left:

- The client's copy of the VRM add-on differs from the add-on at `dfadba0` by two lines of
  `vrm_collider.gd`, the two fixes below, and by two icon `.import` files the engine rewrote when the add-on
  was brought in. A capsule collider took its place along its axis as a distance and used it as a share, right
  only for a capsule one metre long; and it took that place from the bone's head, where the VRM specification
  collides the joint's tail. Each fix can be offered to the add-on as it stands; neither has been sent.
- `cube_sandbox/tapered_capsule.gd` is the tapered capsule as a function of numbers, and
  `cube_sandbox/tapered_collider.gd` a collider resource that extends the add-on's and answers with a tapered
  runtime collider. They are for the colliders the client makes itself when an avatar is loaded. The tail radius
  is not a stored property: a collider saved as a resource has one radius.

- `tests/cube_sandbox/vrm_capsule_test.gd`: on capsules 0.2 m, 1 m and 2 m long a tail inside the capsule is
  pushed out, six tenths along and at the far end from the bone's head. Before the first fix it failed on the
  0.2 m and 2 m capsules, and before the second on all three; the two earlier formulas are kept in the check as
  its controls.
- `tests/cube_sandbox/tapered_capsule_test.gd`: the nearest sphere agrees with a slow search over 10,000
  spheres to under 0.00001 mm (the slope left out: 19.3 mm); a pushed point is never inside (pushed by the
  smaller radius: 72.1 mm inside); with equal radii it is the add-on's capsule exactly (its earlier formula:
  47.3 mm off); a collider with a tail radius, saved and loaded, has one radius and the saved text does not name
  the other. The slow search caught a wrong sign in the first writing of the function, 90 mm off.
- `tests/cube_sandbox/avatar_test.gd`, on Mire: the left hand's collider is made tapered, 10 mm at the wrist and
  90 mm at its far end, and held so that a spring's tail is 50.0 mm inside the wide end with the colliders off;
  with them on the tail is 31 to 34 mm outside; with the narrow radius at both ends, the control, it is 50.0 mm
  inside again.

**VRM is an input only.** A standard VRM file, 1.0 or 0.x, is taken in through the add-on's readers and becomes a
Godot scene (`avatar.gd` `load_model`). The scene is the intermediate format: the springs given to Mire's chains,
the wearer's colliders below, the layers that hide the wearer's own head and the arm calibration are all in the
scene and only there. Nothing goes from a scene back to VRM, and no key outside the standard is read from a VRM
file. The add-on's exporter is present as vendored and unused: nothing of the client's calls it, and the add-on's
editor plugin, which would add an export menu, is not enabled in this project.

`tests/cube_sandbox/avatar_vrm1_ingest.gd` holds the VRM 1.0 side of that, on Seed-san, the VRM consortium's own
sample (`tools/fetch_vrm1_samples.gd` fetches it and a second one by commit and hash into the avatar cache outside
the tree; `tools/VRM1_SAMPLES_NOTICE.txt` has their terms: VRM Public License 1.0, VirtualCast, Inc. and pixiv Inc.). Everything
is counted against the file's own JSON, read without the add-on:

- the model's name, a humanoid skeleton, its 9 spring bones and its 8 colliders, 7 of them capsules, with the
  file's radii. Control: the VRM 0.x reader alone, which is how the client read files before, gives none of it;
- an animation for each of its 18 expressions, and for blink, aa and happy, played to the end, the 4 blend shapes
  the file binds go from 0 to the file's weight on the head's mesh. Control below;
- its 23 node constraints, and the first rotation constraint acts: `LeftShoulder` turned 0.5 rad, `robo_shoulder.L`
  turns 0.500 rad. Control: with the weights at zero, 0.000;
- its first person annotations: loaded for the wearer, the three meshes marked `thirdPersonOnly` (hair, hair tail,
  head) are off the wearer's layers and the two marked `both` are on;
- its own colliders act: the file's collider on the spine, moved in the scene onto the resting tail of the hair
  spring that collides with it, holds the tail 68.8 mm from its centre; with the colliders disabled, 16.6 mm.

**Why a VRM 1.0 file did not come in whole before, and what it took.** Nothing in the add-on. Two things in how
the client called it. It registered only the VRM 0.x reader. And when the VRM 1.0 readers were registered too,
they came after a reader the engine itself has outside the editor, which turns the meshes a file is first made
into (the kind the add-on's readers work on) into the meshes a scene is drawn from; every reader after it found
the first kind gone, so no expression was animated, the node constraints met freed nodes, and the head was not
hidden. `load_model` now puts each of the add-on's readers ahead of the engine's, in the add-on's own order. The
control in the check registers them the careless way and gets an animation for none, or for some, of the 18
expressions, never all. The add-on at its newest public commit is the one vendored, and it is unchanged by this.

**A VRM 1.0 avatar is in the suite.** With `VRM1=<the directory of the two samples>`, `client_checks.sh` runs the
ingestion, avatar, arms, head and held-in-hand checks on each of the consortium's two samples as it runs them on
Mire, and with `RENDERED=1` the rendered head check on all three, in a window kept off the screen (it needs a
renderer, which a machine with no display has not). The second sample, pixiv's constraint and twist sample, is
there so that nothing is fitted to one model: its hand hangs straight off its lower arm, its constraints are
rolls and not rotations, and it marks no mesh for a view.

Two of the checks were wrong about a VRM 1.0 rig, and it was the checks that changed:

- **Arms.** On Seed-san an arm out of reach was reported stretched to 90% of its length. The arm was right. The
  check took the arm's length as the lower arm's and the hand's offsets from their parents, and Seed-san has a
  twist bone between the two: in the file, `hand.L` hangs 0.1599 off `forearm.twist.L`, which hangs 0.0600 off
  `forearm.L`. The check so had the forearm at 0.192 m where it is 0.264 m, the arm at 0.499 m where it is
  0.571 m, and called a hand at 0.51 m out of reach when it was in reach and the elbow rightly bent at 128
  degrees. The length is now taken between the joints as they stand at rest, as the avatar's own carrying over
  of hands already took it. All three models then give 0.0 mm in reach and 100.0% out of reach, and the swapped
  hands, the control, 519 to 641 mm.
- **Head.** The count of head triangles follows the file: a mesh the file marks for the third person only must
  be off the wearer's layers, one it marks for both views or the first person only must be on them and is the
  wearer's to see wherever its triangles are, and only the rest is counted for a head. Seed-san marks all five
  of its meshes, and the 492 triangles that failed it are on the two it marks for both. Mire and the second
  sample mark none and are judged as before. What the wearer is actually drawn is the rendered check's to say:
  no head pixel on any of the three.

The avatar check also changed in two ways that a VRM 1.0 model showed up and Mire did not: it watches a spring
with no centre (one with a centre rightly stays still when the whole person is shaken), and it lets a long spring
settle for six seconds before calling it still. Its collider part asks that the hand's
collider put a tail lying inside it out of it, on the finished skeleton, and is left out for a file with colliders of
its own.

`tests/cube_sandbox/visibility_walk.gd` failed one run in some, and it was the check: it paired a silence of the
feed with its end only inside one step and only when the peer had not moved, so a stall that began as a park
ended was read as the halo dropping the peer in that step and taking it in again in the next. The failing run's
own lines show it: dropped at 47.0 m, well inside the halo, with the park fed 4.8 of its 5.0 s, and fed again at
47.0 m as the next step began. A park now waits out a silence under way when it ends, and a silence that begins
with the peer well inside the halo is a stall wherever it ends. `--stall-step=2` makes such a stall (the viewer
hears nothing for 1.5 s from 0.4 s before the park ends): the check as it was (`--stall-wait=0`) fails on it
exactly as the suite did, and the mended check passes and counts one stall across the end of a step.

**The wearer's own colliders.** To a file without colliders of its own the avatar gives a capsule on the head and on each upper arm, forearm
and hand, of 0.0515, 0.033, 0.026 and 0.019 of the person's stature. They are the mean radii of those parts in
the sample output of a generator of capsules for a parametric body (its commit is in `avatar.gd`); that output
shows no direction of taper that can be trusted, so each has one radius. Shaken, Mire's ear now swings 79 mm
where it swung 155 mm: it meets the head.

**Why colliders seemed to stop the springs before.** They had not stopped. When its colliders change the add-on
makes its skeleton modifier again, after everything already on the skeleton; the check's own modifier, which
reads the bones, was then no longer last and read them before the springs had moved them. Shown by flagging the
change with no collider added: the swing read 4.4 mm, and 155.7 mm once the reader was put last again.
`skeleton_probe.gd` now puts itself last.

**The still frames of the blended correction** were its own: the offset was taken from where the body was last
drawn, so in the frame a packet came the body was drawn exactly there again, one still frame a correction. It is
now taken from where the body would be had it gone on at its last drawn speed. `dead_reckoning_test.gd`: for a
body found 20 mm behind where it was reckoned, no step differs from its own by more than 1.7 mm and it ends 1 µm
from the true place; made at once, a step is 20 mm short. Against the live desk on 24 December 2026 the two
routes' four conditions gave no frame past the newest packet, so nothing was corrected and nothing was shown.
With 30% of packets dropped at each route's typical delay, to make corrections happen, 12 and 14 frames were
reckoned in 45 s and the blended drawing had no still frame and no frame above three times the median step;
with dead reckoning off the same packets gave 5 and 6 still frames.

**A held thing stays in the avatar's hand.** With arms carried over, the avatar's hand is not where the person's
is. The cube a tracked person holds is drawn as far from the avatar's hand as it truly is from their own
(`avatar.gd` `in_avatar_hand`), and what is pushed to the authority is still the true place. That way round
because the true place is the only one the authority and everyone else can know (no message carries an avatar's
proportions), and because where a thing is put down must be where the person's hand is. The cost is the
wearer's alone: while held, the cube is drawn off its true place by the difference of the arms, and on release
it settles onto the true place over a quarter of a second. `tests/cube_sandbox/held_in_hand_test.gd`, on Mire,
for a person whose arm is 1.12 of what their stature gives: the held thing is drawn 0.0 mm from its place in the
avatar's hand, bent and straight; drawn at its true place, the control, it is 184 mm from it. The check is of the
drawing rule on the avatar; that the scene pushes the true place is held by the live checks, which wear no
avatar.

## A person at a desk

To try it, with the desk up (`desk/live_desk_start.sh`, from WSL) and `godot` the editor binary, in `client/`:

    godot --path . -- --gw=https://127.0.0.1:7483/zone --disc=http://127.0.0.1:7484/cert-hash --zone=7777 --player=201 --poses=desktop --party-seed=7

| Key or mouse | What it does |
| --- | --- |
| Right button held, mouse moved | Looks round. The `+` in the middle of the view is what both hands point at |
| `W` `A` `S` `D` | Walks |
| `Q`, `E` | Raises the left hand, the right hand |
| `R`, `F` | Pushes both hands forward, and back |
| `G` held | Grabs the cube the `+` is on; it is carried while held, by looking. Let go with the view still and it is put down |
| `L` | Gives a Like to the build the `+` is on |
| `B`, `J`, `K` | Steps the joint display; `J` steps it too; `K` draws it in front |

`--avatar=<a .vrm>` chooses the avatar (without it, the default one that has been fetched), `--circle=` and `--creator-name=` say who
makes what is placed. A second person is the same line with `--player=202 --body=11,12,13`.

`tests/cube_sandbox/flat_person.gd` is that person as a check, in the live suite. The first client is driven by key
and mouse events alone: keys through the engine's `Input`, whose state the pose source reads as it reads a real
key, and mouse moves into the client's viewport, where a window's events go. It looks round, walks, raises both
hands, looks at a cube so that the hand points at it, grabs, carries, puts down, gives a Like, and has the beacon
counting down; a second client must see the head turn, the head walk, the hands rise, the cube carried and the
cube at its recorded place. Then the second person takes that cube from where it lies, carries it and puts it
down, the first seeing each, and the first Likes the second's build with `L`. Passes on both engines. Measured on
24 December 2026 (the custom engine, then the release):

| | No added delay | London-Sydney typical (141.5 ms each way, 5 ms, 0.1%) |
| --- | --- | --- |
| Grab acknowledged | 88 ms, 71 ms | 366 ms, 387 ms |
| Placement answered | 47 ms, 85 ms | 350 ms, 368 ms |
| Placement recorded (with its rest) | 301 ms, 339 ms | 601 ms, 631 ms |
| The second person's placement recorded | 365 ms, 527 ms | 812 ms, 637 ms |
| Frames the carried cube stood still for the second, of about 80 | 0, 0 | 20, 12 |

Controls: with no second participant (`--second=0`) every "seen by the second" fails; with the relay stopped the
first step fails, nothing after it is counted, and the client is still saying "Connecting to the netphys server…"
at twelve seconds. With `--wear=1 --capture=DIR` and a window, the person's own view and a spectator's are
saved: on Mire and on the VRM 1.0 sample the own view shows the arms and no head, and the spectator's the whole
avatar. The spectator there is a second camera in the same client.

What this found, and what was changed for it:

- A hand on the desktop source pointed level, whatever the person looked at, so it could not point at a cube
  lying on the floor and a flat person could not grab one. Each hand now points at where the middle of the view
  meets the floor, and a `+` marks that middle.
- With a person on the desktop source a left click still grabbed through the overview camera, which that person
  is not looking through. A click now does nothing when a person is tracked.
- The check of the desktop source gave mouse moves straight to the source. A mouse event given to `Input` in a
  script-run tree does not reach the window; this check puts it into the client's viewport, one step higher.

What a person at a desk cannot do that a person in a headset can, as the code stands: move a hand apart from the
head (the hands ride at fixed places under the view, up or down, in or out), turn a hand, or reach behind; put a
thing down anywhere but where they are looking; and see their own body cubes out of the way (the three cubes of
their own body are drawn on their head and hands, in front of the avatar's hands). What a person in a headset
cannot do that a person at a desk can: walk (there is no movement in a headset but their own steps). Neither can
see another person's avatar: a peer is three cubes. A Like is counted in the client that gave it, since no
authority keeps one; the check hands its two clients one count between them.

Three more things it showed and did not change. The beacon counts the island's ticks, and this authority ticks
at 34 to 49 a second where the contract counts on 64 of its ticks, so a countdown of 60 runs about 90 seconds by
the clock. A client that stops for more than a second while it holds a cube (saving two pictures did it) loses
the hold at the authority and does not notice: it goes on drawing the cube in the hand. And
`desk\headset_session.ps1 -Mode flat` is not a flat person: it is the control of the stand-in run, which passes
when, with OpenXR off, the second participant sees no body (`HEADSET_CONTROL_PASS`, no frames captured), on both
engines.
