# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## What an avatar's legs are made from, for one person in one drawn frame: the same for the wearer's own body and for
## everybody else's. avatar.gd fills it in follow() and hands it to `legs.step(frame)`, once the body has been put
## under the head and before the skeleton's modifiers run. The legs write the pelvis and the leg bones, from modifiers
## of their own, and leave the head, the shoulders and the arms where they are.

const VELOCITY_SETTLES_SECONDS := 0.12
## A person who goes farther than this in one frame was moved and did not walk.
const JUMP_METRES := 0.5

var delta := 0.0
## When this is, in seconds of the world: its tick, with the fraction, over the ticks a second. -1 when it is not known.
var moment := -1.0
## Where the person stands: the floor under the head, in the world, and how fast that goes. Not the authority's root,
## which stays where it is when somebody walks about their own room.
var root := Vector3.ZERO
var velocity := Vector3.ZERO
## How much of the way since the last frame was no walking: a place that was drawn wrong is made good by it, and the
## feet and the stride are carried along. It is not in `velocity`.
var shifted := Vector3.ZERO
## The person was moved: the feet go with them.
var jumped := false
## The way the person faces, about +Y; 0 is -Z.
var facing := 0.0
var floor_height := 0.0
var head := Transform3D.IDENTITY
var skeleton: Skeleton3D
var _known := false


func advance(p_delta: float, p_root: Vector3, p_head: Transform3D, p_shifted := Vector3.ZERO) -> void:
	shifted = p_shifted if _known else Vector3.ZERO
	var moved := Vector3(p_root.x - root.x - shifted.x, 0.0, p_root.z - root.z - shifted.z)
	jumped = _known and moved.length() > JUMP_METRES
	if _known and not jumped and p_delta > 0.0:
		velocity = velocity.lerp(moved / p_delta, 1.0 - exp(-p_delta / VELOCITY_SETTLES_SECONDS))
	_known = true
	delta = p_delta
	root = p_root
	floor_height = p_root.y
	head = p_head
	facing = atan2(p_head.basis.z.x, p_head.basis.z.z)
