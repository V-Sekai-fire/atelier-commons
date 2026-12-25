# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SkeletonModifier3D
## Runs the constraints of an avatar's file (VRMC_node_constraint) in place of the add-on's own modifier, since the order
## matters: the arms and legs are posed, the twists follow them, and the springs hang on all of them.

var applier: Node


## The add-on makes its own modifier when the avatar comes into the tree, and again when something changes.
static func silence(p_node: Node) -> void:
	if p_node != null and p_node.get("internal_modifier_node") != null:
		p_node.get("internal_modifier_node").set("active", false)


func _process(_delta: float) -> void:
	silence(applier)


func _process_modification_with_delta(_delta: float) -> void:
	silence(applier)
	applier.set_process(false)
	applier.call("do_process")
