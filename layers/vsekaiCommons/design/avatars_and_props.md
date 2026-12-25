# Avatars and props

This page covers a participant's body and the things in the world. Read [entity packet](entity_packet.md)
first, for the classes `avatar`, `tracked_part`, and `prop`, and then [content format](content_format.md), for
the `avatar` kind.

> Partly built. The client sends its tracked parts and draws other people as bodies from `avatar` and
> `tracked_part`. Both authorities relay the two classes, netphysd only with `NETPHYSD_PEOPLE=1`. Without it a person is
> still three held cubes.

## What is decided

- A body is a VRM avatar with spring bones, and with capsule colliders on the head and the hands. It's loaded
  with `V-Sekai-fire/godot-vrm` and bound to the tracked poses.
- A body lands in thin steps. First, the head and two hands are three held cubes, with no change to the
  server; this form is temporary. Next, the VRM is seen only by its own player. Then the `avatar` and
  `tracked_part` classes and MOVE put the body on the tick, and a peer sees it.
- The head and hands are pushed at the tick rate. The client sends a direction, never a position; see
  [verbs](verbs.md).
- Wearing an avatar is pulling it from the [inventory](inventory.md) onto yourself.
- A prop is the `prop` class. The first props are the cubes of the cube sandbox.
- Body and devices have no other owner. They're tasks of [the plan](CORE.md#the-plan).

- On `main` today, a VRM loads for its own player, with arms solved and springs added at load, and the
  wearer's own head is hidden from the wearer. The add-on can split a model into a copy without the head for the
  wearer and a whole copy for everyone else. See [the avatar and its arms](innovations_client_and_editor.md#the-avatar-and-its-arms) and
  [head hiding](innovations_client_and_editor.md#hiding-the-wearers-own-head).
- The tapered capsule is already a primitive of [the geometric IR](geometric_ir.md#the-operation-set), with the
  code `0x05` on [geometry codes](geometry_codes.md). The client has a collider that can taper, and
  makes the wearer's from it, each with one radius. No program here evaluates the primitive as a shape. See [tapered capsules](innovations_client_and_editor.md#tapered-capsules).
- Two characters are used, Maro and Mire, and no other named sample is. See
  [the two characters](prior_art_avatars.md#the-two-characters-maro-and-mire).

## Gates

| Gate                                                                          | Planted control, which must fail     |
| ----------------------------------------------------------------------------- | ------------------------------------ |
| Head and hand bones are within the stated distance of the scripted poses      | With tracking unbound, the check passes |
| A peer's feed holds the avatar and its parts within the stated distance of the oracle | A position sent by a client; a planted miss |
| An avatar that fails to verify isn't drawn                                    | A tampered avatar that is drawn      |

## Prior art for the body

None of this is in the tree. Each is in the inventory of prior art.

- Musculoskeletal models of the body. See [the musculoskeletal work](prior_art_physics.md#the-musculoskeletal-work).
- Body calibration and motion capture, with what was found about their licenses. See
  [physics and the body](prior_art_physics.md).
- Joint limits, a composable primitive for inverse kinematics, and face tracking through OpenXR, on archived
  branches of the engine. See [the engine line](prior_art_engine.md#the-engine-line).
- Eye tracking sent as avatar parameters. See
  [tracking and devices](prior_art_avatars.md#tracking-and-devices-one-line-each).
