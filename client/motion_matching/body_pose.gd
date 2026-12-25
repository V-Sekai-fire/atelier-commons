# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## Where the named parts of a person's body are, between the matcher and the avatar's bones. The parts are the joints
## of the clips (native/clips.hpp). A place is in the world, in metres; its basis is the turn from rest, and a body at
## rest faces +Z, so it is the identity for every part of a body that stands so.

const PARTS: PackedStringArray = ["Hips", "Head", "LeftHand", "RightHand", "LeftLeg", "LeftShin", "LeftFoot", "LeftToeBase",
		"RightLeg", "RightShin", "RightFoot", "RightToeBase"]

var placements: Array[Transform3D] = []
## How high the foot's joint and the toes' are over the floor when the sole is flat on it.
var ankle_height := 0.066
var toe_height := 0.015


## As the library takes it: for each part the rotation by rows and the place, and then the two heights.
func numbers() -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for place in placements:
		var turn := place.basis
		out.append_array([turn.x.x, turn.y.x, turn.z.x, turn.x.y, turn.y.y, turn.z.y, turn.x.z, turn.y.z, turn.z.z, place.origin.x, place.origin.y, place.origin.z])
	out.append(ankle_height)
	out.append(toe_height)
	return out
