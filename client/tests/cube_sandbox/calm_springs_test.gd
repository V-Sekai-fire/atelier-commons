# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Mire's ears and tail stay calm on a person who walks, stops and turns: no server, no window. Run, in client/:
##   godot --headless --path . --fixed-fps 60 --script res://tests/cube_sandbox/calm_springs_test.gd [-- --avatar=PATH]
## The end of each chain is watched against where the bone that carries the chain would hold it. The control is the
## same person with the hair's settings on those chains, as they once had, which must break the limits.

const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const Recipe := preload("res://cube_sandbox/avatar_recipe.gd")
## The last bone of a chain, and the bone that carries the chain.
const ENDS := { "Ear.L.002": "Ear.Root", "Ear.R.002": "Ear.Root", "Tail.002": "Tail" }
## Walking and after the stop, no end is further than this from its place.
const AWAY_METRES := 0.015
## After the stop an end goes past its place once at most, and from then on is this near to it.
const SETTLED_SECONDS := 0.3
const NEAR_METRES := 0.002
const WALKS_AT := 1.0
const STOPS_AT := 4.0
const TURNS_AT := 5.5
const SECONDS := 7.0
const SPEED := 1.3


class Part extends RefCounted:
	var pose := Transform3D.IDENTITY
	var valid := true


class Probe extends SkeletonModifier3D:
	var away := {}

	func _process_modification_with_delta(_delta: float) -> void:
		var skeleton := get_skeleton()
		for end: String in ENDS:
			var bone := skeleton.find_bone(end)
			var carrier := skeleton.find_bone(ENDS[end])
			# As far again as the bone is from its parent: the tip of what hangs on it.
			var tip := skeleton.get_bone_rest(bone).origin
			var place := skeleton.get_bone_global_rest(carrier).affine_inverse() * skeleton.get_bone_global_rest(bone) * tip
			away[end] = skeleton.get_bone_global_pose(carrier).affine_inverse() * skeleton.get_bone_global_pose(bone) * tip - place


var _path := ""
var _failed := false
var _runs: Array[Dictionary] = []


func _initialize() -> void:
	_path = AvatarCache.mire_path()
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--avatar="):
			_path = argument.get_slice("=", 1)


func _process(p_delta: float) -> bool:
	if _runs.is_empty():
		for former: bool in [false, true]:
			if not _begin(former):
				print("AVATAR_SKIPPED Mire has not been fetched (tools/fetch_mire_avatar.gd), and only her springs are the client's")
				quit(0)
				return true
		return false
	for run in _runs:
		_step(run, p_delta)
	if _runs[0].now < SECONDS:
		return false
	for end: String in ENDS:
		var calm := _judge(_runs[0], end)
		_check(calm.good, "%s: %s" % [end, calm.said])
		var former := _judge(_runs[1], end)
		_check(not former.good, "control: with the hair's settings %s is not calm: %s" % [end, former.said])
	print("CALM_SPRINGS_%s" % ("FAIL" if _failed else "PASS"))
	quit(1 if _failed else 0)
	return true


func _begin(p_former: bool) -> bool:
	var avatar := Avatar.new()
	root.add_child(avatar)
	if not avatar.setup(_path, Avatar.HEAD_WHOLE) or avatar.recipe.is_empty():
		return false
	if p_former:
		for spring: Resource in avatar.secondary.get("spring_bones"):
			spring.set("stiffness_scale", Recipe.HAIR.stiffness)
			spring.set("drag_force_scale", Recipe.HAIR.drag)
			spring.set("gravity_scale", Recipe.HAIR.gravity)
		avatar.springs_changed()
	_runs.append({ avatar = avatar, probe = null, now = 0.0, place = 0.0, speed = 0.0, seen = {}, parts = [Part.new(), Part.new(), Part.new()] })
	return true


func _step(p_run: Dictionary, p_delta: float) -> void:
	if p_run.probe == null and p_run.now > 0.2:
		# Behind the add-on's stepper, which is itself an internal child.
		p_run.probe = Probe.new()
		p_run.avatar.skeleton.add_child(p_run.probe, false, Node.INTERNAL_MODE_BACK)
	elif p_run.probe != null:
		for end: String in p_run.probe.away:
			p_run.seen.get_or_add(end, []).append([p_run.now, p_run.probe.away[end]])
	p_run.now += p_delta
	var walking: bool = p_run.now >= WALKS_AT and p_run.now < STOPS_AT
	p_run.speed = move_toward(p_run.speed, SPEED if walking else 0.0, SPEED / 0.3 * p_delta)
	p_run.place += p_run.speed * p_delta
	var head := Vector3(0.0, 1.5 - 0.012 * p_run.speed / SPEED * (1.0 - cos(p_run.place / 0.7 * TAU)), -p_run.place)
	var turn := PI * smoothstep(TURNS_AT, SECONDS - 0.5, p_run.now)
	p_run.parts[0].pose = Transform3D(Basis(Vector3.UP, turn), head)
	for side in 2:
		var hand := Vector3(-0.24 if side == 0 else 0.24, -0.66, -0.06)
		p_run.parts[side + 1].pose = p_run.parts[0].pose * Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), hand)
	p_run.avatar.follow(p_run.parts, 0.0, p_delta)


func _judge(p_run: Dictionary, p_end: String) -> Dictionary:
	var stands := STOPS_AT + 0.3
	var farthest := 0.0
	var out := Vector3.ZERO
	var last: Vector3 = Vector3.ZERO
	for seen: Array in p_run.seen.get(p_end, []):
		if seen[0] < TURNS_AT:
			farthest = maxf(farthest, seen[1].length())
			last = seen[1]
	for seen: Array in p_run.seen.get(p_end, []):
		if seen[0] >= stands and out == Vector3.ZERO:
			out = seen[1] - last
	var passes := 0
	var side := 1.0
	var settled := 0.0
	for seen: Array in p_run.seen.get(p_end, []):
		if seen[0] < stands or seen[0] >= TURNS_AT:
			continue
		var from: Vector3 = seen[1] - last
		if from.length() > NEAR_METRES:
			settled = seen[0] - stands
			if signf(from.dot(out)) != side:
				side = -side
				passes += 1
	var good: bool = p_run.seen.has(p_end) and farthest <= AWAY_METRES and passes <= 1 and settled <= SETTLED_SECONDS
	return { good = good, said = "%.1f mm from its place, past it %d times, settled %.2f s after the stop" % [farthest * 1e3, passes, settled] }


func _check(p_good: bool, p_what: String) -> void:
	print("%s %s" % ["PASS" if p_good else "FAIL", p_what])
	_failed = _failed or not p_good
