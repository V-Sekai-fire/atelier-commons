# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends XROrigin3D
## The OpenXR nodes of a person in a headset: the tracking space's origin, the headset's camera and a node on each
## hand's tracker. Only pose_source_openxr.gd makes one.

const PART_TRACKERS: Array[StringName] = [&"head", &"left_hand", &"right_hand"]
const HAND_POSE := &"grip"

var head := XRCamera3D.new()
var hands: Array[XRController3D] = [XRController3D.new(), XRController3D.new()]


func _init() -> void:
	name = "Rig"
	head.name = "Head"
	add_child(head)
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
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	get_viewport().use_xr = true
	head.current = true
	print("cube sandbox: OpenXR is up on %s" % XRServer.primary_interface.get_name())
	return true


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
