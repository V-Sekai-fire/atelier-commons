# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SkeletonModifier3D
## Reads a skeleton's bones as its modifiers leave them. What modifiers do (arms solved, springs swung) is in the
## bones only while the skeleton updates and is undone after, so the poses are taken by a modifier that changes
## nothing and runs last: keep it the skeleton's last child.

## Each bone's pose in the skeleton's space, as of the last update.
var poses: Array[Transform3D] = []
signal read


## A probe on p_skeleton, as its last modifier.
static func on(p_skeleton: Skeleton3D) -> SkeletonModifier3D:
	var probe: SkeletonModifier3D = (load("res://cube_sandbox/skeleton_probe.gd") as GDScript).new()
	probe.name = "Probe"
	p_skeleton.add_child(probe, false, Node.INTERNAL_MODE_BACK)
	return probe


func _process_modification() -> void:
	var skeleton := get_skeleton()
	if skeleton == null:
		return
	# A modifier added since (the VRM add-on makes its own again when its colliders change) would run after this
	# one and not be read: this one goes back to the end, and reads it from the next update on.
	if get_index(true) != skeleton.get_child_count(true) - 1:
		skeleton.move_child.call_deferred(self, -1)
	poses.resize(skeleton.get_bone_count())
	for bone in poses.size():
		poses[bone] = skeleton.get_bone_global_pose(bone)
	read.emit()
