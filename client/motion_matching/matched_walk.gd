# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## What the motion matcher has chosen for one person in this frame: a clip of the database and a time in it, played
## alone and at its full weight, and where that puts the clip in the world. avatar_legs.gd fills it; a body that
## follows the clip in its own way (BodyPose) reads it.

## Its place in the database, and the name the clip has in interactor-motion-matching-guest.
var clip := -1
var clip_name := ""
var clip_seconds := 0.0
## The clip is another one than in the frame before, or was gone back in.
var switched := false
## Takes the clip's own space, in its own metres, to the world: a turn about +Y, `size` and a place.
var clip_place := Transform3D.IDENTITY
## The person's metres to a metre of the clips: their legs over the clips' legs.
var size := 1.0
## The point on the floor the body stands over, and the way it faces: about +Y, 0 is +Z.
var origin := Vector3.ZERO
var yaw := 0.0
## 0 stands, 1 crouches: the guest's modes.
var mode := 0
var moving := false
## Written in every drawn frame: the legs are drawn this far, 0 to 1, from the step before the last to the last one. What
## stands above changes with a step, 64 times a second.
var step_share := 1.0
