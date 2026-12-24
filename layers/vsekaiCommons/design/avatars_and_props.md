# Avatars and props

This page covers a participant's body and the things in the world. Read [entity packet](entity_packet.md)
first, for the classes `avatar`, `tracked_part`, and `prop`, and then [content format](content_format.md), for
the `avatar` kind.

> Decided, not yet built. Today the wire carries props and commands only.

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

## Gates

| Gate                                                                          | Planted control, which must fail     |
| ----------------------------------------------------------------------------- | ------------------------------------ |
| Head and hand bones are within the stated distance of the scripted poses      | With tracking unbound, the check passes |
| A peer's feed holds the avatar and its parts within the stated distance of the oracle | A position sent by a client; a planted miss |
| An avatar that fails to verify isn't drawn                                    | A tampered avatar that is drawn      |
