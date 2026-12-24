# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends XROrigin3D
## The person in the scene: the tracking space's origin, with a camera on the "head" tracker and a node on each
## hand's. The trackers are the XR server's, so it makes no difference to this rig whether OpenXR fills them from a
## headset or play_poses() fills them from a file.

const PoseTrack := preload("pose_track.gd")
const PART_TRACKERS: Array[StringName] = [&"head", &"left_hand", &"right_hand"]
const HAND_POSE := &"grip"

## The head: the headset's camera, or, for played poses, a node on the "head" tracker that carries a plain camera
## (an XRCamera3D asks its interface for the eyes' projections, and played poses have no interface).
var head: Node3D
var hands: Array[XRController3D] = [XRController3D.new(), XRController3D.new()]
var _track: RefCounted
var _track_seconds := 0.0
var _played: Array[XRPositionalTracker] = []


func _init() -> void:
	name = "Person"
	for index in 2:
		hands[index].name = ["LeftHand", "RightHand"][index]
		hands[index].tracker = PART_TRACKERS[index + 1]
		hands[index].pose = HAND_POSE
		add_child(hands[index])


## Starts OpenXR on the viewport this rig is in. False, with the reason printed, when there is no runtime.
func start_openxr() -> bool:
	var interface := XRServer.find_interface("OpenXR")
	if interface == null:
		print("cube sandbox: this engine has no OpenXR")
		return false
	if not interface.is_initialized() and not interface.initialize():
		print("cube sandbox: OpenXR did not start (is the engine run with --xr-mode on, and a runtime up?)")
		return false
	var camera := XRCamera3D.new()
	_set_head(camera)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	get_viewport().use_xr = true
	camera.current = true
	print("cube sandbox: OpenXR is up on %s" % XRServer.primary_interface.get_name())
	return true


## Fills the trackers from a pose file instead of a headset.
func play_poses(p_path: String) -> bool:
	var track := PoseTrack.new()
	if track.load_file(p_path) != OK:
		print("cube sandbox: cannot read the poses %s" % p_path)
		return false
	_track = track
	for index in PART_TRACKERS.size():
		var tracker := XRPositionalTracker.new()
		tracker.type = XRServer.TRACKER_HEAD if index == 0 else XRServer.TRACKER_CONTROLLER
		tracker.name = PART_TRACKERS[index]
		XRServer.add_tracker(tracker)
		_played.append(tracker)
	var node := XRNode3D.new()
	node.tracker = PART_TRACKERS[0]
	node.pose = &"default"
	var camera := Camera3D.new()
	node.add_child(camera)
	_set_head(node)
	camera.current = true
	return true


func _set_head(p_head: Node3D) -> void:
	head = p_head
	head.name = "Head"
	add_child(head)


func _process(p_delta: float) -> void:
	if _track == null:
		return
	_track_seconds += p_delta
	var poses: Dictionary = _track.sample(_track_seconds)
	for index in PART_TRACKERS.size():
		var pose: Variant = poses.get(String(PART_TRACKERS[index]))
		if pose == null:
			_played[index].invalidate_pose(&"default" if index == 0 else HAND_POSE)
			continue
		_played[index].set_pose(&"default" if index == 0 else HAND_POSE, pose, Vector3.ZERO, Vector3.ZERO,
				XRPose.XR_TRACKING_CONFIDENCE_HIGH)


## Whether a part (0 head, 1 left hand, 2 right hand) has a pose now.
func is_tracked(p_part: int) -> bool:
	var tracker := XRServer.get_tracker(PART_TRACKERS[p_part]) as XRPositionalTracker
	if tracker == null:
		return false
	var pose := tracker.get_pose(&"default" if p_part == 0 else HAND_POSE)
	return pose != null and pose.has_tracking_data


## A part's pose in the world.
func part_transform(p_part: int) -> Transform3D:
	return head.global_transform if p_part == 0 else hands[p_part - 1].global_transform
