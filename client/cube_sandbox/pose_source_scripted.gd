# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends "pose_source.gd"
## A person played from a pose file (pose_track.gd) or a generator (pose_generators.gd). It touches no XR
## interface: the view is a plain camera at the head.

const PoseTrack := preload("pose_track.gd")
const PoseGenerators := preload("pose_generators.gd")

var generator := ""
var track: RefCounted
var seconds := 0.0
var camera := Camera3D.new()


## p_what: "file:<path>" or "generator:<name>".
func setup(p_what: String) -> Node3D:
	if p_what.begins_with("generator:"):
		generator = p_what.trim_prefix("generator:")
	else:
		var loaded := PoseTrack.new()
		if loaded.load_file(p_what.trim_prefix("file:")) == OK:
			track = loaded
	return self


func begin() -> bool:
	if track == null and not PoseGenerators.NAMES.has(generator):
		print("cube sandbox: no such poses (a file, or a generator of %s)" % ", ".join(PoseGenerators.NAMES))
		return false
	name = "Person"
	add_child(camera)
	# Near enough to see the hands, far enough that the avatar's own head is not in the view.
	camera.near = 0.15
	camera.current = true
	return true


func eye_camera() -> Camera3D:
	return camera


func sample(p_delta: float, p_tick: int) -> void:
	super(p_delta, p_tick)
	seconds += p_delta
	var poses: Dictionary = track.sample(seconds) if track != null else PoseGenerators.sample(generator, seconds)
	for part in PART_NAMES.size():
		var pose: Variant = poses.get(PART_NAMES[part])
		_set_part(part, pose if pose != null else Transform3D.IDENTITY, pose != null)
	var held: Dictionary = poses.get("actions", {})
	for action: StringName in [ACTION_GRAB, ACTION_JOINT_STEP]:
		_set_action(action, held.get(action, false))
	if parts[HEAD].valid:
		camera.global_transform = parts[HEAD].pose
