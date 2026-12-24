# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Plays a pose file as the line protocol of XR Pilot (V-Sekai-fire/interactor-xr-pilot), which is the headset of
## the OXRSys OpenXR runtime: the stand-in for a person when the client runs in OpenXR with nobody wearing
## anything. The lines go to standard output, so pipe them into the pilot. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/pilot_poses.gd --
##     --poses=res://desk/poses/head_turn_and_hands.poses --seconds=40 [--frames=DIR] [--frame-seconds=1]
##     | xr-pilot --agent
## It writes head and hand lines at POSES_HERTZ and `state` once a second; with --frames it asks for the left eye
## as DIR/eye_NNN.png every --frame-seconds. The pilot answers each line with one line of JSON.

const PoseTrack := preload("res://cube_sandbox/pose_track.gd")
const POSES_HERTZ := 30.0
## The first frame is asked for once the client has had time to connect and draw.
const FIRST_FRAME_SECONDS := 3.0

var _track := PoseTrack.new()
var _seconds := 40.0
var _frames_directory := ""
var _frame_seconds := 1.0
var _started_ms := 0
var _next_pose_seconds := 0.0
var _next_frame_seconds := FIRST_FRAME_SECONDS
var _frame_index := 0
var _next_state_seconds := 1.0
var _failed := false


func _initialize() -> void:
	var poses := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--poses="):
			poses = argument.trim_prefix("--poses=")
		elif argument.begins_with("--seconds="):
			_seconds = argument.trim_prefix("--seconds=").to_float()
		elif argument.begins_with("--frames="):
			_frames_directory = argument.trim_prefix("--frames=")
		elif argument.begins_with("--frame-seconds="):
			_frame_seconds = argument.trim_prefix("--frame-seconds=").to_float()
	if _track.load_file(poses) != OK:
		printerr("pilot poses: cannot read the poses \"%s\"" % poses)
		_failed = true
		quit(1)
		return
	_started_ms = Time.get_ticks_msec()


static func _pose_text(p_pose: Transform3D) -> String:
	var numbers := PackedStringArray()
	for axis in 3:
		numbers.append("%.5f" % p_pose.origin[axis])
	# The rotation matrix row by row: a row holds one component of each of the basis's axes.
	for row in 3:
		for column in 3:
			numbers.append("%.6f" % p_pose.basis[column][row])
	return " ".join(numbers)


func _process(_delta: float) -> bool:
	if _failed:
		return true
	var seconds := (Time.get_ticks_msec() - _started_ms) / 1000.0
	if seconds >= _next_pose_seconds:
		_next_pose_seconds = seconds + 1.0 / POSES_HERTZ
		var poses := _track.sample(seconds)
		if poses.has("head"):
			print("head " + _pose_text(poses.head))
		for side: String in ["left", "right"]:
			if poses.has(side + "_hand"):
				print("hand %s %s" % [side, _pose_text(poses[side + "_hand"])])
	if seconds >= _next_state_seconds:
		_next_state_seconds = seconds + 1.0
		print("state")
	if not _frames_directory.is_empty() and seconds >= _next_frame_seconds:
		_next_frame_seconds = seconds + _frame_seconds
		print("screenshot %s/eye_%03d.png" % [_frames_directory, _frame_index])
		_frame_index += 1
	return seconds >= _seconds
