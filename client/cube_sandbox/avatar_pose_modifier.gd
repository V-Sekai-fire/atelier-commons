# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SkeletonModifier3D
## Poses the avatar's head and arms as the first modifier of its skeleton, so that it is done when the skeleton
## updates, before the springs are stepped, and nothing that writes bone poses between frames undoes it.

## Called with no argument when the skeleton is to be posed.
var pose: Callable


func _process_modification() -> void:
	if pose.is_valid():
		pose.call()
