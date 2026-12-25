# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends Node3D
## Keeps an avatar's feet on the floor. Nothing tracks feet, and avatar.gd hangs the body from the head, so without
## this the feet slide with it and go through the floor when the person bends.
##
## Ported, all under MIT and by the holder above:
## - The rule that plants a foot, and the pelvis that drops until a planted leg reaches it: V-Sekai-fire/
##   interactor-xr-pilot a6e92014, core/src/Body.cpp composeBody (Apache-2.0 OR MIT); a foot too far to reach is let
##   go, as V-Sekai-fire/interactor-garment-proxy 7f5a5e39, prototype/plant_feet.py marks it.
## - The walk whose feet are planted: the analytic one of that repository's core/tests/main.cpp syntheticG1. There a
##   motion model walks the legs; here no model runs, so that walk is driven by how far the body has gone.
## - The knee drawn toward where the toes point, its least angle, and the pitch of a foot leaving and landing:
##   editor/src/posing/legs.js and ik.js of this repository.
## Unfinished: it is the pelvis and the legs until a motion matcher walks them, no test holds it yet, and
## plant_feet.py's own answers have not been compared with it.
## What is new: speeds are a second's and not a frame's, a foot let go is eased and not dropped, and the pelvis goes
## down with a landing foot and not at its touch.

const PoseModifier := preload("avatar_pose_modifier.gd")
const LEG_BONES: Array = [["LeftUpperLeg", "LeftLowerLeg", "LeftFoot"], ["RightUpperLeg", "RightLowerLeg", "RightFoot"]]

## Body.cpp: planted while the ankle is under 0.06 over its rest and moves under 0.01 a frame, at 30 frames a second,
## on a body whose legs are 0.8 m; a leg reaches 0.999 of its length.
const PLANT_HEIGHT := 0.06
const PLANT_SPEED := 0.01 * 30.0
const PLANT_LEG_METRES := 0.8
const LEG_REACH := 0.999
## A foot farther along the floor than this share of the leg cannot be reached without sitting down for it.
const LEG_SPREAD_MOST := 0.55
const LET_GO_SECONDS := 0.12
## syntheticG1: a stride of 0.8 m at 0.8 m/s on legs of 0.8 m, each foot down for 0.6 of it, lifted 0.15 m.
const STRIDE_LEGS := 1.0
const STRIDE_SPEED := 0.8
const STANCE_SHARE := 0.6
const LIFT_LEGS := 0.15 / 0.8
## A faster walk is of longer strides, and a foot is down for no more of one than this, in legs.
const STANCE_LEGS_MOST := 0.72
## A body slower than this stands. It takes a step when a foot is this far from under it, or turned this far from it.
const STAND_SPEED := 0.12
const STEP_FROM_LEGS := 0.14
const STEP_FROM_RADIANS := 0.6
const STANDING_STRIDES_A_SECOND := 1.2
## legs.js, "stride": the foot that leaves is pitched 26 degrees, heel up, and the one that lands -4.
const LEAVING_PITCH := deg_to_rad(26.0)
const LANDING_PITCH := deg_to_rad(4.0)
## ik.js: a knee bends no farther.
const KNEE_BEND_MOST := deg_to_rad(148.0)


## One foot. Places are the ankle's, in the world, their height counted from where the ankle rests.
class Foot extends RefCounted:
	# The walk's own foot.
	var raw := Vector3.ZERO
	var raw_turn := 0.0
	var pitch := 0.0
	var from := Vector3.ZERO
	var from_turn := 0.0
	var swinging := false
	var landing := 0.0 # how near a swinging foot is to its landing, 0 to 1
	# The foot as it is planted.
	var planted := false
	var place := Vector3.ZERO
	var turn := 0.0
	var weight := 0.0 # how much the pelvis drops for it
	var _last_raw := Vector3.ZERO
	var _eased := Vector3.ZERO
	var _eased_turn := 0.0
	var _let_go := LET_GO_SECONDS

	## Body.cpp's rule. p_hip: the hip's place; p_reach: how far along the floor the leg may go.
	func plant(p_hip: Vector3, p_reach: float, p_scale: float, p_delta: float) -> void:
		var speed := 0.0 if p_delta <= 0.0 else raw.distance_to(_last_raw) / p_delta
		_last_raw = raw
		var reached := Vector2(place.x - p_hip.x, place.z - p_hip.z).length() < p_reach if planted else true
		var rests := raw.y < PLANT_HEIGHT * p_scale and speed < PLANT_SPEED * p_scale and reached
		_let_go += p_delta
		if planted and not rests:
			_eased = place - raw
			_eased_turn = angle_difference(raw_turn, turn)
			_let_go = 0.0
		var left := 1.0 - smoothstep(0.0, 1.0, _let_go / LET_GO_SECONDS)
		if rests and not planted:
			place = Vector3(raw.x + _eased.x * left, 0.0, raw.z + _eased.z * left)
			turn = raw_turn + _eased_turn * left
			_let_go = LET_GO_SECONDS
			_eased = Vector3.ZERO
			_eased_turn = 0.0
		elif not rests:
			place = raw + _eased * left
			place.y = maxf(place.y, 0.0)
			turn = raw_turn + _eased_turn * left
		planted = rests
		weight = 1.0 if planted else maxf(left, smoothstep(0.5, 1.0, landing) if swinging else 0.0)

	func carry(p_motion: Transform3D, p_turn: float) -> void:
		raw = p_motion * raw
		from = p_motion * from
		place = p_motion * place
		_last_raw = p_motion * _last_raw
		_eased = p_motion.basis * _eased
		raw_turn += p_turn
		from_turn += p_turn
		turn += p_turn


## Off, the feet are the walk's own and go with the body: a control.
var planting := true
var feet: Array[Foot] = [Foot.new(), Foot.new()]
## How far the pelvis is let down, or up when it is less than 0.
var pelvis_drop := 0.0
var _avatar: Node3D
var _targets: Array[Node3D] = []
var _poles: Array[Node3D] = []
var _bones: Array = []
var _spine := PackedInt32Array()
var _phase := 0.0 # of the left foot's stride; the right foot's is half a stride on
var _velocity := Vector3.ZERO
var _last_body := Transform3D.IDENTITY
var _last_turn := 0.0
var _started := false


## Feet for p_avatar, or null when its model has no legs or the engine no solver.
static func on(p_avatar: Node3D) -> Node3D:
	var skeleton: Skeleton3D = p_avatar.skeleton
	if not ClassDB.class_exists(&"TwoBoneIK3D") or skeleton.find_bone("Hips") < 0:
		return null
	for leg: Array in LEG_BONES:
		for bone: String in leg:
			if skeleton.find_bone(bone) < 0:
				return null
	var planter: Node3D = (load("res://cube_sandbox/foot_planting.gd") as GDScript).new()
	planter.name = "Feet"
	p_avatar.add_child(planter)
	planter._rig(p_avatar)
	return planter


func _rig(p_avatar: Node3D) -> void:
	_avatar = p_avatar
	var skeleton: Skeleton3D = p_avatar.skeleton
	for bone: String in ["Spine", "Chest", "Neck"]:
		if skeleton.find_bone(bone) >= 0 and _spine.size() < 2:
			_spine.append(skeleton.find_bone(bone))
	var solver: SkeletonModifier3D = ClassDB.instantiate(&"TwoBoneIK3D")
	solver.name = "Legs"
	skeleton.add_child(solver)
	solver.call("set_setting_count", 2)
	for leg in 2:
		var names: Array = LEG_BONES[leg]
		_bones.append(names.map(func(p_name: String) -> int: return skeleton.find_bone(p_name)))
		for nodes: Array[Node3D] in [_targets, _poles]:
			var node := Node3D.new()
			node.top_level = true
			add_child(node)
			nodes.append(node)
		solver.call("set_root_bone_name", leg, names[0])
		solver.call("set_middle_bone_name", leg, names[1])
		solver.call("set_end_bone_name", leg, names[2])
		solver.call("set_target_node", leg, solver.get_path_to(_targets[leg]))
		solver.call("set_pole_node", leg, solver.get_path_to(_poles[leg]))
		# The front of the shin in its own frame, squared to the bone, as avatar.gd has the back of the forearm.
		var shin := skeleton.get_bone_global_rest(_bones[leg][1])
		var into_shin := shin.basis.orthonormalized().inverse()
		var along := (into_shin * (_rest(leg, 2) - shin.origin)).normalized()
		var front := into_shin * Vector3.BACK
		solver.call("set_pole_direction", leg, _avatar.SECONDARY_DIRECTION_CUSTOM)
		solver.call("set_pole_direction_vector", leg, (front - along * front.dot(along)).normalized())
	var pelvis: SkeletonModifier3D = PoseModifier.new()
	pelvis.name = "Pelvis"
	pelvis.set("pose", _lower_pelvis)
	skeleton.add_child(pelvis)
	var soles: SkeletonModifier3D = PoseModifier.new()
	soles.name = "Soles"
	soles.set("pose", _turn_soles)
	skeleton.add_child(soles)
	# After the head and before the springs; the arms are solved between the pelvis and the legs or beside them.
	skeleton.move_child(pelvis, 1)
	skeleton.move_child(solver, 3)
	skeleton.move_child(soles, 4)


func _rest(p_leg: int, p_joint: int) -> Vector3:
	return (_avatar.skeleton as Skeleton3D).get_bone_global_rest(_bones[p_leg][p_joint]).origin


static func _turn_of(p_basis: Basis) -> float:
	var ahead := p_basis * Vector3.BACK
	return atan2(ahead.x, ahead.z)


## After avatar.gd follow() has put the body in its place: moves the feet on by the frame.
func step(p_frame: RefCounted) -> void:
	var p_delta: float = p_frame.delta
	var p_floor: float = p_frame.floor_height
	_velocity = p_frame.velocity
	var skeleton: Skeleton3D = _avatar.skeleton
	var body := skeleton.global_transform
	var size := body.basis.get_scale().y
	var turn := _turn_of(body.basis)
	var leg_metres := (_rest(0, 0).distance_to(_rest(0, 1)) + _rest(0, 1).distance_to(_rest(0, 2))) * size
	var scale_of_legs := leg_metres / PLANT_LEG_METRES
	var homes: Array[Vector3] = []
	var hips: Array[Vector3] = []
	for leg in 2:
		var home := body * _rest(leg, 2)
		homes.append(Vector3(home.x, 0.0, home.z))
		var hip := body * _rest(leg, 0)
		hips.append(Vector3(hip.x, hip.y - p_floor - _rest(leg, 2).y * size, hip.z))
	if not _started:
		_started = true
		for leg in 2:
			feet[leg].raw = homes[leg]
			feet[leg]._last_raw = homes[leg]
			feet[leg].raw_turn = turn
	elif p_frame.jumped:
		var spun := angle_difference(_last_turn, turn)
		var motion := Transform3D(Basis(Vector3.UP, spun), Vector3.ZERO)
		motion.origin = Vector3(body.origin.x, 0.0, body.origin.z) - motion.basis * Vector3(_last_body.origin.x, 0.0, _last_body.origin.z)
		for foot in feet:
			foot.carry(motion, spun)
	_last_body = body
	_last_turn = turn
	_stride(p_delta, homes, turn, leg_metres)
	pelvis_drop = 0.0
	var lift_most := 0.0
	var bent := _bent_least(size)
	for leg in 2:
		var foot := feet[leg]
		if not planting:
			foot.raw = homes[leg]
			foot.raw_turn = turn
			foot.pitch = 0.0
			foot.place = foot.raw
			foot.turn = turn
			continue
		var was := foot.planted
		foot.plant(hips[leg], LEG_SPREAD_MOST * leg_metres, scale_of_legs, p_delta)
		if was and not foot.planted and not foot.swinging:
			# Let go because it cannot be reached: the walk goes on from under the body.
			foot._eased += foot.raw - homes[leg]
			foot.raw = homes[leg]
			foot._last_raw = homes[leg]
		pelvis_drop = maxf(pelvis_drop, foot.weight * drop_for(hips[leg], foot.place, LEG_REACH * leg_metres))
		lift_most = maxf(lift_most, foot.weight * -drop_for(hips[leg], foot.place, bent))
	# A knee that would bend too far holds the pelvis up.
	if lift_most > 0.0:
		pelvis_drop = -lift_most
	for leg in 2:
		_aim(leg, hips[leg] + Vector3.DOWN * pelvis_drop, leg_metres, bent, p_floor + _rest(leg, 2).y * size)


## How far a hip comes down to be p_length from an ankle, or, less than 0, goes up; 0 when it cannot be.
static func drop_for(p_hip: Vector3, p_ankle: Vector3, p_length: float) -> float:
	var flat := Vector2(p_hip.x - p_ankle.x, p_hip.z - p_ankle.z).length_squared()
	return p_hip.y - (p_ankle.y + sqrt(p_length * p_length - flat)) if flat < p_length * p_length else 0.0


## The hip to the ankle when the knee is bent as far as it goes.
func _bent_least(p_size: float) -> float:
	var thigh := _rest(0, 0).distance_to(_rest(0, 1)) * p_size
	var shin := _rest(0, 1).distance_to(_rest(0, 2)) * p_size
	return sqrt(thigh * thigh + shin * shin + 2.0 * thigh * shin * cos(KNEE_BEND_MOST))


## syntheticG1's walk, one stride for each stride's length the body has gone.
func _stride(p_delta: float, p_homes: Array[Vector3], p_turn: float, p_leg_metres: float) -> void:
	var speed := _velocity.length()
	var walks := speed > STAND_SPEED
	var stride := STRIDE_LEGS * p_leg_metres * clampf(sqrt(speed / STRIDE_SPEED), 0.4, 3.0)
	var stance := minf(STANCE_SHARE, STANCE_LEGS_MOST * p_leg_metres / stride)
	var rate := speed / stride if walks else 0.0
	var due := false
	for leg in 2:
		var foot := feet[leg]
		due = due or foot.swinging or foot.raw.distance_to(p_homes[leg]) > STEP_FROM_LEGS * p_leg_metres \
				or absf(angle_difference(foot.raw_turn, p_turn)) > STEP_FROM_RADIANS
	if due:
		rate = maxf(rate, STANDING_STRIDES_A_SECOND)
	if rate <= 0.0:
		return
	_phase = fposmod(_phase + rate * p_delta, 1.0)
	for leg in 2:
		var foot := feet[leg]
		var phase := fposmod(_phase + 0.5 * leg, 1.0)
		if phase < stance:
			if foot.swinging:
				foot.swinging = false
				foot.raw = _landing(p_homes[leg], 0.0, stance * stride if walks else 0.0)
				foot.raw_turn = p_turn
				foot.pitch = 0.0
			continue
		if not foot.swinging:
			foot.swinging = true
			foot.from = foot.raw
			foot.from_turn = foot.raw_turn
		var along := (phase - stance) / (1.0 - stance)
		foot.landing = along
		foot.raw = foot.from.lerp(_landing(p_homes[leg], (1.0 - phase) / rate, stance * stride if walks else 0.0), along)
		foot.raw.y = LIFT_LEGS * p_leg_metres * sin(along * PI)
		foot.raw_turn = lerp_angle(foot.from_turn, p_turn, along)
		var tilt := sin(along * TAU)
		foot.pitch = tilt * (LEAVING_PITCH if tilt > 0.0 else LANDING_PITCH)


## Where a foot comes down p_seconds from now: half of what it will be down for ahead of the body.
func _landing(p_home: Vector3, p_seconds: float, p_stance_metres: float) -> Vector3:
	return p_home + _velocity * p_seconds + _velocity.normalized() * p_stance_metres * 0.5


func _aim(p_leg: int, p_hip: Vector3, p_leg_metres: float, p_bent: float, p_rest_height: float) -> void:
	var foot := feet[p_leg]
	var span := foot.place - p_hip
	var length := span.length()
	if length > 1e-4:
		span *= clampf(length, p_bent, LEG_REACH * p_leg_metres) / length
	_targets[p_leg].global_position = p_hip + span + Vector3.UP * p_rest_height
	_poles[p_leg].global_position = p_hip + span * 0.5 + Vector3.UP * p_rest_height \
			+ Basis(Vector3.UP, foot.turn) * Vector3.BACK * p_leg_metres


## The hips go down and the chest stays, with the head and the shoulders: the spine takes it up.
func _lower_pelvis() -> void:
	var skeleton: Skeleton3D = _avatar.skeleton
	var down := skeleton.global_basis.inverse() * (Vector3.DOWN * pelvis_drop)
	if down.is_zero_approx() or _spine.is_empty():
		return
	var poses: Array = Array(_spine).map(func(p_bone: int) -> Transform3D: return skeleton.get_bone_global_pose(p_bone))
	var hips := skeleton.find_bone("Hips")
	skeleton.set_bone_global_pose(hips, skeleton.get_bone_global_pose(hips).translated(down))
	for index in _spine.size():
		skeleton.set_bone_global_pose(_spine[index], (poses[index] as Transform3D).translated(down * (1.0 - float(index + 1) / _spine.size())))


## The soles are as flat as at rest, but for the pitch of a step, and point where the foot was put.
func _turn_soles() -> void:
	var skeleton: Skeleton3D = _avatar.skeleton
	var turn := _turn_of(skeleton.global_basis)
	for leg in 2:
		var pose := skeleton.get_bone_global_pose(_bones[leg][2])
		var own := Basis(Vector3.UP, angle_difference(turn, feet[leg].turn)) * Basis(Vector3.RIGHT, 0.0 if feet[leg].planted else feet[leg].pitch)
		pose.basis = own * skeleton.get_bone_global_rest(_bones[leg][2]).basis
		skeleton.set_bone_global_pose(_bones[leg][2], pose)
