# Inventory: the client, the engine and the editor

This page lists what exists in this repository for the native client, what the tree records about the engine builds it
runs on, and the web editor with its companion. It is one page of [the inventory](innovations.md), which says how an
entry is laid out and what each state means.

State of this page: written on December 24, 2026 from the tree at commit `ef3f6f4` and the branches named in each
entry. No gate runs the client: its checks are run by hand with `client/desk/client_checks.sh`, so every client entry
is "built and ungated" or an experiment, and its results are those `client/README.md` records. Nothing was run for
this page.

## The client

### The native client

- **What it is:** A Godot project that speaks WebTransport and the 100-byte entity packet, draws the cubes, grabs and
  carries one, and runs flat or in OpenXR.
- **Where:** `client/project.godot`, `client/cube_sandbox/cube_sandbox.gd`,
  `client/cube_sandbox/cube_sandbox_transport.gd`, `client/cube_sandbox/entity_packet.gd`,
  `client/cube_sandbox/cube_hold.gd`.
- **State:** [built and ungated][states].
- **Evidence:** A play-through whose controls are stopping the bot and stopping the authority. An exported build is
  flat only.
- **Used by:** [client](client.md); the tasks [`client_flat`][plan] and [`headset_bot`][plan].
- **Easy to forget because:** Not applicable.
- **Related:** [the check runner and the live setup](#the-check-runner-and-the-live-setup).

### Pose sources

- **What it is:** One interface for head, hands, actions and haptics, with three sources behind it: OpenXR, mouse and
  keyboard, and a script. Everything but the last look runs with no headset. Eight pose generators and a file of
  recorded poses feed the scripted source.
- **Where:** `client/cube_sandbox/pose_source.gd`, `pose_source_openxr.gd`, `pose_source_desktop.gd`,
  `pose_source_scripted.gd`, `pose_generators.gd`, `pose_track.gd` and `xr_rig.gd` in the same directory;
  `client/desk/poses/head_turn_and_hands.poses`.
- **State:** [built and ungated][states].
- **Evidence:** The check runner fails if any log names OpenXR. Planted controls in the desktop test: a mouse move
  with no button held, and the wrong hand's key.
- **Used by:** [client](client.md#what-exists-today) and [bots and players](bots_and_players.md#one-body); the tasks
  [`stand_ins`][plan] and [`headset_bot`][plan].
- **Easy to forget because:** Not applicable.
- **Related:** [the headset session script](#the-headset-session-script-and-the-stand-in-runtime).

### A person as three held cubes

- **What it is:** Head and hands pushed to the authority as three held cubes at the tick's rate. It is marked
  temporary.
- **Where:** `client/cube_sandbox/body_cubes.gd`, `client/tests/cube_sandbox/person_session.gd`.
- **State:** [experiment with a recorded result][states]: six cases (follow, button, tracking lost, tracking jump, far hand,
  point and grab), five with controls. A planted defect that buffers the person's own hand was 430 mm off.
- **Evidence:** The far-hand case is recorded and never judged: 0.39 m in one run and 5.08 m in another, with the
  cause not found.
- **Used by:** the tasks [`headset_bot`][plan] and [`players_on_tick`][plan].
- **Easy to forget because:** Not applicable.
- **Related:** [hand tracking in the authority](innovations_authority.md#hand-tracking).

### The joint display

- **What it is:** A drawing of a skeleton for judging rotations by eye: bones as octahedra with one tinted face for
  roll, axis tripods with distinct ends, and arcs for twist and swing.
- **Where:** `client/cube_sandbox/joint_display.gd`, `client/tests/cube_sandbox/joint_display_test.gd`.
- **State:** [built and ungated][states].
- **Evidence:** Roll 90.00 degrees, twist 90.00, swing 30.00; two planted defects caught (a bone that ignores roll, a
  tripod in the parent's frame); 2.1 ms for the bones of a 55-bone skeleton and 5.0 ms for all marks.
- **Used by:** [client](client.md#building-by-hand); the task [`vrm_local`][plan].
- **Easy to forget because:** Not applicable.
- **Related:** [the avatar and its arms](#the-avatar-and-its-arms).

### Pointing and the seam for the engine's lasso

- **What it is:** A cone pick (6 degrees, 6 m) used only when the engine has no lasso; a call into the engine's C++
  lasso when it has one; and a mapping from a ray's hit on a panel to a pixel.
- **Where:** `client/cube_sandbox/pointing.gd`, `client/tests/cube_sandbox/pointing_test.gd`.
- **State:** [built and ungated][states].
- **Evidence:** 10 of 10 aims at 3 degrees off pick the intended target, for the cone and for the lasso on the custom
  engine. Planted controls: a pick that ignores the cone, and a flipped panel axis.
- **Used by:** [logic](logic.md#pointing); the task [`pointing`][plan].
- **Easy to forget because:** a script port of the lasso was written and removed in commit `78624ac`; the lasso is the
  engine's, and only the seam is here.
- **Related:** [the engine pins](#the-engine-pins).

### The interpolation buffer

- **What it is:** Other participants' held cubes are drawn 125 ms behind the newest packet and never ahead of the
  authority.
- **Where:** `smoothed_pose` in `client/cube_sandbox/cube_feed.gd`;
  `client/tests/cube_sandbox/drawing_oracle_test.gd`; `client/tests/cube_sandbox/smoothness.gd`.
- **State:** [experiment with a recorded result][states]: 8 of 8 against an oracle to 2 micrometres; three planted defects (no
  buffer, drawing ahead, a stale packet accepted) each caught 8 of 8; live, frames with no movement fell from 880 to 0
  of 1800 and outlier frames from 503 to 7.
- **Evidence:** The live check still fails its own rule of no outliers, which the client's page lays to gaps of more
  than 125 ms from the authority. The file says the position predictor isn't ported to the client.
- **Used by:** [tick](tick.md#motion-and-actions); the task [`smoothness`][plan].
- **Easy to forget because:** the client interpolates between received samples; the velocity codes in each packet and
  the authority's predictor aren't used on this side.
- **Related:** [motion samples](innovations_authority.md#motion-samples-and-the-position-predictor).

### The avatar and its arms

- **What it is:** A VRM avatar loaded at run time, sized to the person, with the head bone turned by tracking and the
  arms solved by a two-bone solver. Other people are drawn with it too when an authority sends them as people, which none on `main` does yet.
- **Where:** `client/cube_sandbox/avatar.gd`, `client/cube_sandbox/avatar_pose_modifier.gd`,
  `client/cube_sandbox/skeleton_probe.gd`, the add-ons `client/addons/vrm/` and [`client/addons/Godot-MToon-Shader/`].
- **State:** [built and ungated][states].
- **Evidence:** The head bone is 0.0 mm off; a hand in reach is 0.0 mm off; the control with swapped hands is 587 mm
  off. Capsule colliders aren't built.
- **Used by:** [avatars and props](avatars_and_props.md); the tasks [`vrm_local`][plan] and [`body_on_tick`][plan].
- **Easy to forget because:** two pages still deny it: the plan's row says arms don't work, and the client page says
  there is no VRM on `main`.
- **Related:** [spring bones added at load](#spring-bones-added-at-load), [hiding the wearer's own
  head](#hiding-the-wearers-own-head).

### Hiding the wearer's own head

- **What it is:** The avatar add-on can split a model into a head-hidden copy for the wearer's eyes and a whole copy
  for everyone else, with a shadow-only copy so the head still casts a shadow. The client's use of it sets the
  camera's layers so the wearer sees no head.
- **Where:** the add-on's part is on `main` in `client/addons/vrm/` ([`vrm_utils.gd`], `1.0/VRMC_vrm.gd`). The client's
  use of it is on the local branch `client-next`, commit `ce00e54`: `client/cube_sandbox/avatar.gd` and
  `client/tests/cube_sandbox/avatar_head_test.gd`.
- **State:** [built and ungated][states]. The client's part isn't on `main`.
- **Evidence:** The wearer sees 0 head triangles and 37,578 body triangles; a spectator sees 11,036 head triangles.
  Planted controls: the avatar loaded whole, and the cull mask not set. As recorded on the branch.
- **Used by:** [avatars and props](avatars_and_props.md); the task [`vrm_local`][plan].
- **Easy to forget because:** the capability is inside a vendored add-on, so a search of the client's own scripts on
  `main` finds nothing.
- **Related:** [the avatar and its arms](#the-avatar-and-its-arms).

### Spring bones added at load

- **What it is:** Springs put on 18 chains (hair, ears, tail, skirt) of the avatar in memory when it loads, for a
  model that ships without them.
- **Where:** `client/cube_sandbox/avatar_recipe.gd`.
- **State:** [built and ungated][states].
- **Evidence:** An ear's tip swings 159 mm when shaken and 0.0 mm at rest; the control with springs not stepped gives
  4.4 mm.
- **Used by:** [avatars and props](avatars_and_props.md); the tasks [`vrm_local`][plan] and [`tapered_capsule_collider`][plan].
- **Easy to forget because:** Not applicable.
- **Related:** [bodies of several kinds in one
  solver](innovations_physics_and_scale.md#bodies-of-several-kinds-in-one-solver).

### The avatar kept outside the tree

- **What it is:** The organisation's own avatar is fetched by commit from its own repository, checked against a
  digest, and kept in the user's data directory. With no avatar, a person is three cubes, and the avatar tests report
  a skip and pass.
- **Where:** `client/tools/fetch_mire_avatar.gd`, `client/tools/MIRE_NOTICE.txt`,
  `client/cube_sandbox/avatar_cache.gd`.
- **State:** [built and ungated][states]. The sample avatars the client once used were removed in commit `db56794`.
- **Evidence:** The notice file carries the avatar's terms unaltered.
- **Used by:** [avatars and props](avatars_and_props.md) and [interop](interop.md).
- **Easy to forget because:** Not applicable.
- **Related:** [the avatar and its arms](#the-avatar-and-its-arms).

### The visibility walk

- **What it is:** Two clients in one process, one walking away and back, to find where the feed drops a peer and
  brings it back.
- **Where:** `client/tests/cube_sandbox/visibility_walk.gd`.
- **State:** [experiment with a recorded result][states]: dropped at 52.3 m and fed again at 50.3 m, which is halo 0's rule.
  Planted control: parking at 51 m before and after being seen.
- **Evidence:** One run in seven had a stall of the feed longer than 0.75 s.
- **Used by:** [presence](presence.md); the task Step 2.
- **Easy to forget because:** Not applicable.
- **Related:** [the visibility check](innovations_authority.md#the-visibility-check).

### The headset session script and the stand-in runtime

- **What it is:** One command for a session: a real headset, a scripted stand-in through a stand-in OpenXR runtime, or
  a flat control in which the second client must see no body.
- **Where:** `client/desk/headset_session.ps1`, `client/desk/xr_pilot_resident.ps1`,
  `client/tests/cube_sandbox/pilot_poses.gd`.
- **State:** [built and ungated][states].
- **Evidence:** A warm start takes 2.4 to 2.5 s against a limit of 10 s. A person in a real headset hasn't tried it.
- **Used by:** [gate](gate.md#the-play-through); the tasks [`stand_ins`][plan] and [`headset_bot`][plan].
- **Easy to forget because:** Not applicable.
- **Related:** [pose sources](#pose-sources).

### The check runner and the live setup

- **What it is:** A script that runs the drawing, joint, desktop, pointing and avatar checks, and with a flag the
  play-through, the person session and the visibility walk; and two scripts that start and stop a one-process
  database, a seeded zone, the authority and a bot.
- **Where:** `client/desk/client_checks.sh`, `client/desk/live_desk_start.sh`, `client/desk/live_desk_stop.sh`.
- **State:** [built and ungated][states]. In `gates/`, the client appears only as a directory that one style gate skips.
- **Evidence:** Not applicable.
- **Used by:** the tasks [`live_desk`][plan] and [`client_flat`][plan].
- **Easy to forget because:** the plan's rows for the client say "landed", and no row of the gate table can show it.
- **Related:** [the gate runner](innovations_tooling.md#the-gate-runner).

## The engine

### The engine pins

- **What it is:** What the tree records about engine builds. Three different engines are named: the one the guests'
  work pinned, the release the client first ran on, and the custom build with speech, the lasso, order-independent
  transparency and tapered capsule shapes.
- **Where:** [`flake.nix`] (earlier version) (`.#godot-engine-source`, at [`V-Sekai-fire/godot-4-8-stable`] commit
  `780382cd0c1f1ab873a8af5a150882c0aba754ee`, and `.#client-engine-windows`, a release of
  [`V-Sekai-fire/entities-godot`] that the client first ran on); [`guests/README.md`] (earlier version); `client/README.md`. A pin of the
  custom build by digest is on the local branch `client-engine-pin`, commit `1f5b1ae`, in `flake.nix`.
- **State:** [built and ungated][states]. The custom build is outside this repository; on `main` it is found only by a path on
  one machine. The pin by digest isn't on `main`.
- **Evidence:** The client's page records that every client check passes on the custom build and that the lasso's
  cases run there. [The plan](CORE.md#current-condition) records tile-sized blocks on dense hair cards under
  order-independent transparency, and that spatial audio is in no build. The pinned branch name on the unmerged branch
  differs from the one the plan names.
- **Used by:** [client](client.md), [voice](voice.md#the-engine) and [logic](logic.md#pointing); the task
  [`engine_build`][plan].
- **Easy to forget because:** the engine pinned in the flake isn't the engine the client runs on, and the client
  doesn't build on it.
- **Related:** [the whole engine as a guest](innovations_interpreter_and_logic.md#the-whole-engine-as-a-guest).

### Tapered capsules

- **What it is:** A capsule with two radii. It is a primitive of the geometric IR with a code on the wire, and a
  collision shape in the custom engine build. The plan's task is to carry it as avatar colliders in a glTF extension.
- **Where:** [geometric IR](geometric_ir.md#the-operation-set); [geometry codes](geometry_codes.md) (code `0x05`); the
  task [`tapered_capsule_collider`][plan] in [the plan](CORE.md#the-plan).
- **State:** [model or proof only][states], in this repository. The shape's code is in the engine build; no file of this tree
  generates or reads one.
- **Evidence:** See the plan's row.
- **Used by:** [avatars and props](avatars_and_props.md); the tasks [`tapered_capsule_collider`][plan] and [`vrm_local`][plan].
- **Easy to forget because:** the working generator is in the engine's repository and in work elsewhere in the
  organisation; here there is only the definition and the code number.
- **Related:** [spring bones added at load](#spring-bones-added-at-load).

### The transparency check for hair

- **What it is:** A script that compares rendered hair cards under order-independent transparency with an exact
  depth-ordered blend.
- **Where:** branch `handover/desk-notes`, commit `5e57fb3`: `scripts/oit_hair_check.gd`.
- **State:** [parked][states]. No result is in the notes.
- **Evidence:** The defect it looks for is listed in [the plan](CORE.md#current-condition).
- **Used by:** the task [`engine_build`][plan].
- **Easy to forget because:** it exists only on an orphan branch.
- **Related:** [the engine pins](#the-engine-pins).

## The editor and its companion

### The web editor

- **What it is:** A web application for authoring a character: body, face, hair, clothing and animation, with export
  to glTF and to engine scenes. It is the authoring path that the native client replaces.
- **Where:** `editor/src/`, `editor/editor.html`, `editor/docs/`, `editor/AGENTS.md`.
- **State:** [built and gated][states]. Gate [`editor`][gates]: the flake's outputs evaluate, the hooks and licence notices pass, no
  restricted file is in the source or the build, the public tests pass, and the web build and the package build.
- **Evidence:** Not applicable.
- **Used by:** [atelier](atelier.md); the tasks [`character_publish`][plan] and [`deploy`][plan].
- **Easy to forget because:** it is a project of its own inside the tree with its own rules, so searches from the
  root's conventions skip it.
- **Related:** [the companion](#the-companion-service).

### The companion service

- **What it is:** A service on the local machine that does what a browser can't: it runs local tools behind an
  allowlist of exact paths, pairs with one origin, and installs packages checked by digest.
- **Where:** `editor/companion/`, `editor/services/`, `editor/docs/companion.md`.
- **State:** [built and gated][states]. Gate [`editor`][gates], through the sealed install check `companion-linux`; the install tests
  plant a corrupt download, a tampered release and a path that escapes.
- **Evidence:** A second check runs the installer under a Windows runtime by hand; the gate only evaluates it.
- **Used by:** [atelier](atelier.md#the-wire-between-the-editor-and-its-companion).
- **Easy to forget because:** Not applicable.
- **Related:** [the pinned package sources](#the-pinned-package-sources).

### The pinned package sources

- **What it is:** Assets with restrictive terms are fetched by the user from pinned sources and never enter the
  repository or a build. An audit keeps them out, and a gate asks each pinned download whether it still answers with
  the pinned size.
- **Where:** `editor/services/package-catalog.mjs`, `editor/scripts/package-audit.mjs`, `gates/editor-sources.sh`.
- **State:** [built and gated][states]. Gates [`editor`][gates] and [`editor-sources`][gates]. The second reads the network and has no planted
  control.
- **Evidence:** Not applicable.
- **Used by:** [atelier](atelier.md) and [interop](interop.md).
- **Easy to forget because:** Not applicable.
- **Related:** [the avatar kept outside the tree](#the-avatar-kept-outside-the-tree).

### Scenes baked by a guest

- **What it is:** The editor turns a character into a list of engine calls, and a cut-down engine running as a RISC-V
  guest plays them and saves a scene file.
- **Where:** `editor/src/godot/`, `editor/services/scene.mjs`, `editor/tests/godot/`.
- **State:** [built and gated][states]. Gate [`editor`][gates], in its public tests.
- **Evidence:** The guest program comes from [`V-Sekai-fire/interactor-scene-bake-guest`].
- **Used by:** [interop](interop.md#who-owns-what); the task [`world_import`][plan].
- **Easy to forget because:** it is a guest doing real work in production, found only by reading the editor.
- **Related:** [the whole engine as a guest](innovations_interpreter_and_logic.md#the-whole-engine-as-a-guest).

### The local models

- **What it is:** Tools the companion runs on the local machine in place of paid online services: speech baked to face
  shapes, vocals separated from a song, images for hair designs and lip relief, a garment settled on a body, and a
  portrait turned to hair strands.
- **Where:** `editor/scripts/speech/`, `editor/scripts/audio/`, `editor/scripts/image/`, `editor/scripts/cloth-bake/`,
  `editor/scripts/hair-studio/`; the record of replacements in `editor/FOSS-SWAP.md`.
- **State:** [built and ungated][states]. The editor's gate runs its public tests; which of these the tests cover wasn't
  confirmed for this page.
- **Evidence:** The first lip-sync model was replaced on December 22, 2026 because it left brows and eyes still. The
  image-to-mesh step lost its provider and has no replacement. Of the replacement plan's four units, one is marked
  done.
- **Used by:** [atelier](atelier.md).
- **Easy to forget because:** Not applicable.
- **Related:** [what the editor left behind](innovations_removed.md#the-editors-paid-services).

### The editor's deployment

- **What it is:** One command builds the web editor and the documents and deploys them together; nothing deploys on a
  push. The library of assets is laid into the image by digest.
- **Where:** [`flake.nix`] (earlier version) (the app `atelier-deploy`, the package `atelier`, the module `nixosModules.atelier`),
  `editor/deploy/web.mjs`, `editor/scripts/bake-library.mjs`.
- **State:** [built and ungated][states] for the deploy itself. The documents' half of the bundle is checked by the gate
  [`documentation`][gates].
- **Evidence:** The combined bundle passes its dry check and hasn't been deployed, as [the
  plan](CORE.md#current-condition) records.
- **Used by:** [front door](front_door.md#deployment); the tasks [`deploy`][plan] and [`publish_documents`][plan].
- **Easy to forget because:** Not applicable.
- **Related:** [the documents' site bundle](innovations_tooling.md#the-documents-site-bundle).

[`client/addons/Godot-MToon-Shader/`]: https://github.com/V-Sekai-fire/godot-vrm/tree/dfadba0dfb11ea39d53f667d7613bc8c7aa9bcd2/addons/Godot-MToon-Shader "carried from V-Sekai-fire/godot-vrm"
[`flake.nix`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/flake.nix
[`guests/README.md`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/README.md
[`V-Sekai-fire/entities-godot`]: https://github.com/V-Sekai-fire/entities-godot
[`V-Sekai-fire/godot-4-8-stable`]: https://github.com/V-Sekai-fire/godot-4-8-stable
[`V-Sekai-fire/interactor-scene-bake-guest`]: https://github.com/V-Sekai-fire/interactor-scene-bake-guest
[`vrm_utils.gd`]: https://github.com/V-Sekai-fire/godot-vrm/blob/dfadba0dfb11ea39d53f667d7613bc8c7aa9bcd2/addons/vrm/vrm_utils.gd "carried from V-Sekai-fire/godot-vrm"
[gates]: innovations_tooling.md#every-gate
[plan]: CORE.md#countermeasures-and-plan
[states]: innovations.md#how-to-read-an-entry
