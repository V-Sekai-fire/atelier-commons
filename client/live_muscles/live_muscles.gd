# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends Node3D
## The wearer's own body on 700 muscles: between the clip that the motion matcher plays and the avatar's bones
## (motion_matching/avatar_legs.gd `body`). The avatar has the clip's own pose; what the muscles of MS-Human-700 would
## need for it is computed a hundred times a second on a thread (native/live_body.h) and drawn beside it. Nothing runs
## while the diagram is off.
##
## An experiment, off: with `simulate` those muscles move a skeleton, and the avatar takes the clip's pose with what
## that skeleton is off by. It is not calm enough for an avatar that stands (native/live_body_test.cpp has the limits).
## says() tells which of the two is shown. The head and the hands stay where they are tracked.
##
## `nix run .#client_live_muscles_write` builds the library; the skeleton and its motions are put beside it.

const LIBRARY := "res://live_muscles/built/live_muscles.gdextension"
const MODEL := "res://live_muscles/built/body.mjb"
const MOTIONS := "res://live_muscles/built/muscle_motions.bin"
const CLIPS := "res://motion_matching/built/walk.clips"
const MuscleView := preload("muscle_view.gd")

enum Shown { NOTHING, COMPUTED_ONLY, SIMULATED }
## The places in status().
enum { SHOWN, TICK_MEAN, TICK_MOST, TICKS, LATE, GIVEN_UP, ROOT_FORCE, ROOT_SHARE, ROOT_TORQUE, WANTED_TORQUE, MISSING_TORQUE,
		ERROR_MEAN, ERROR_MOST, ACTIVATION, FLOOR_SHARE, SATURATED, SET_DOWN }


class Parts extends RefCounted:
	## As body_pose.gd gives it.
	var given := PackedFloat64Array()

	func numbers() -> PackedFloat64Array:
		return given


## A film or a test has a clock of its own, which it moves on; below 0 it is the machine's, and the muscles a thread's.
var clock := -1.0
var simulate := false:
	set(p_simulate):
		simulate = p_simulate
		native.setting("simulate", float(simulate))
var view: Node3D
## How long the last frame's part of this took on the main thread.
var microseconds := 0
var native: RefCounted
var _legs: Node3D
var _parts := Parts.new()
var _played := PackedFloat64Array()
var _plain := true


## The muscles of p_avatar, or null when they are not built or its legs hang.
static func on(p_avatar: Node3D) -> Node3D:
	if p_avatar.legs == null:
		return null
	var muscles: Node3D = (load("res://live_muscles/live_muscles.gd") as GDScript).new()
	muscles.name = "LiveMuscles"
	var problem: String = muscles._open()
	if not problem.is_empty():
		print("cube sandbox: no live muscles: %s" % problem)
		muscles.free()
		return null
	muscles._legs = p_avatar.legs
	p_avatar.legs.body = muscles._body
	p_avatar.add_child(muscles)
	return muscles


func _open() -> String:
	for path: String in [LIBRARY, MODEL, MOTIONS, CLIPS]:
		if not FileAccess.file_exists(path):
			return "%s is not there" % path
	if not ClassDB.class_exists(&"LiveMuscles"):
		var loaded := GDExtensionManager.load_extension(LIBRARY)
		if loaded != GDExtensionManager.LOAD_STATUS_OK and loaded != GDExtensionManager.LOAD_STATUS_ALREADY_LOADED:
			return "%s does not load" % LIBRARY
	native = ClassDB.instantiate(&"LiveMuscles")
	_played.resize(17)
	return native.open(FileAccess.get_file_as_bytes(MODEL), FileAccess.get_file_as_bytes(MOTIONS), FileAccess.get_file_as_bytes(CLIPS))


## avatar_legs.gd calls it each drawn frame. While the legs stand or step plainly the avatar does not have the matched
## pose, and nothing is known of the muscles.
func _body(p_matched: RefCounted, p_frame: RefCounted) -> RefCounted:
	var started := Time.get_ticks_usec()
	var was_plain := _plain
	_plain = _legs.plain
	var runs: bool = (view != null or simulate) and not _plain
	_played[0] = p_matched.clip if runs else -1
	if runs:
		var space: Basis = p_matched.clip_place.basis * (1.0 / p_matched.size)
		var origin: Vector3 = p_matched.clip_place.origin
		_played[1] = p_matched.clip_seconds
		_played[2] = float(p_matched.switched or was_plain)
		for row in 3:
			for column in 3:
				_played[3 + row * 3 + column] = space[column][row]
			_played[13 + row] = origin[row]
		_played[12] = p_matched.size
		_played[16] = clock
	_parts.given = native.follow(_played)
	if view != null:
		view.text = says()
		view.draw_new(Transform3D(Basis(Vector3.UP, p_frame.facing + PI) * p_matched.size, p_matched.origin), clock, p_frame.delta, runs)
	microseconds = Time.get_ticks_usec() - started
	return _parts if simulate and not _parts.given.is_empty() else null


## Shows the diagram of the muscles, or takes it away.
func show_view(p_shown: bool) -> void:
	native.setting("show_points", float(p_shown))
	if p_shown and view == null:
		view = MuscleView.new()
		view.name = "MuscleView"
		view.top_level = true
		add_child(view)
		view.prepare(native)
	elif not p_shown and view != null:
		view.queue_free()
		view = null


func status() -> PackedFloat64Array:
	return native.status()


## What runs, for a line on the screen.
func says() -> String:
	if not native.stopped().is_empty():
		return "Muscles off: %s" % native.stopped()
	if _plain:
		return "Muscles at rest: not known for a plain step"
	var now := status()
	if int(now[SHOWN]) == Shown.SIMULATED:
		return "Muscles simulated, an experiment: the pelvis is helped with %.0f%% of the weight" % (now[ROOT_SHARE] * 100.0)
	return "Muscles computed from the motion: they do not move the body"
