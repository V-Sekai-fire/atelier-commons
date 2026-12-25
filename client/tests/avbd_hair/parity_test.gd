# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The hair in this client goes where it goes in the page: the same recorded bones, times and pushes, to the solver
## the page runs (WebAssembly) and to the one here (native/), both made of one source.
##   node editor/tests/physics/hang_tape.mjs TAPE        (in the repository, writes the recording and the page's answer)
##   godot --headless --path . --script res://tests/avbd_hair/parity_test.gd -- TAPE
## Required, written down before the first run:
## - given the page's own numbers for the bones, every knot of every frame and all the memory at the end have the
##   page's bits;
## - given the poses as an avatar has them, through hanging_hair.gd and a skeleton, no knot is further than
##   AVATAR_METRES from the page's. The engine multiplies the matrices of the bones in its own order, so these are
##   not the same bits.
## Controls, each of which must break the first: one solver's drag made a millionth larger; one frame that takes one
## step fewer. Control for the second: the same, with the head turned a tenth of a degree more in the poses.

const ArrayFile := preload("res://avbd_hair/array_file.gd")
const HangingHair := preload("res://avbd_hair/hanging_hair.gd")
const AVATAR_METRES := 1e-6
## Where every solver's drag is among its reals (editor/src/physics/core/memory.slang).
const DRAG := 6

var _file: RefCounted
var _times: PackedFloat64Array
var _pushes: PackedFloat64Array
var _poses: PackedFloat64Array
var _moved: PackedByteArray
var _failed := false
var _worn: Array[Dictionary] = []
var _frame := 0


func _check(p_passed: bool, p_text: String) -> void:
	print("%s %s" % ["PASS" if p_passed else "FAIL", p_text])
	_failed = _failed or not p_passed


## [the first frame that is not the page's bits or -1, whether the memory at the end is the page's].
func _play(p_drag := 1.0, p_short_frame := -1) -> Array:
	var solvers: RefCounted = ClassDB.instantiate(&"AvbdSolvers")
	var sizes := (_file.bytes("solver_sizes") as PackedByteArray).to_int32_array()
	var integers: PackedByteArray = _file.bytes("solver_integers")
	var reals: PackedByteArray = _file.bytes("solver_reals")
	var at := Vector2i.ZERO
	for solver in sizes.size() / 2:
		var size := Vector2i(sizes[2 * solver] * 4, sizes[2 * solver + 1] * 8)
		var own := reals.slice(at.y, at.y + size.y)
		if solver == 0:
			own.encode_double(8 * DRAG, own.decode_double(8 * DRAG) * p_drag)
		solvers.add(integers.slice(at.x, at.x + size.x), own)
		at += size
	var motion: Dictionary = _file.settings.motion
	var bones: int = 12 * (motion.bones as Array).size()
	var row := _moved.size() / _times.size()
	var first := -1
	for frame in _times.size():
		var rate: float = motion.timing[0]
		if frame == p_short_frame:
			rate = (ceilf(_times[frame] * rate - 1e-6) - 1.0) / _times[frame]
		solvers.begin(_poses.slice(bones * frame, bones * (frame + 1)), PackedFloat64Array([_times[frame], rate, motion.timing[1],
				motion.timing[2], 0.0, -motion.gravity / motion.metre, 0.0, _pushes[3 * frame], _pushes[3 * frame + 1], _pushes[3 * frame + 2],
				motion.air, motion.air_most / motion.metre]))
		if first < 0 and solvers.moved() != _moved.slice(row * frame, row * (frame + 1)):
			first = frame
	var last := PackedByteArray()
	for solver in sizes.size() / 2:
		last.append_array(solvers.memory(solver))
	return [first, last == _file.bytes("last")]


## A skeleton that wears the hair, to be given the poses.
func _wear(p_more_turn: float) -> void:
	var motion: Dictionary = _file.settings.motion
	var skeleton := Skeleton3D.new()
	skeleton.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	for index in (motion.bones as Array).size():
		skeleton.add_bone(motion.bones[index])
		skeleton.set_bone_rest(index, _transform(PackedFloat64Array(motion.rests[index]), 0, motion.metre))
	root.add_child(skeleton)
	var hair: SkeletonModifier3D = HangingHair.new()
	skeleton.add_child(hair)
	if hair.setup(OS.get_cmdline_user_args()[0], skeleton):
		_worn.append({ skeleton = skeleton, hair = hair, more_turn = p_more_turn, worst = 0.0, compared = 0 })


func _pose(p_worn: Dictionary, p_frame: int) -> void:
	var metre: float = _file.settings.motion.metre
	var skeleton: Skeleton3D = p_worn.skeleton
	var bones := skeleton.get_bone_count()
	for index in bones:
		var pose := _transform(_poses, 12 * (bones * p_frame + index), metre)
		if index == 0:
			pose.basis = Basis(Vector3.UP, p_worn.more_turn) * pose.basis
		skeleton.set_bone_pose(index, pose)
	p_worn.hair.fixed_time = _times[p_frame]
	p_worn.hair.push = Vector3(_pushes[3 * p_frame], _pushes[3 * p_frame + 1], _pushes[3 * p_frame + 2]) * metre
	skeleton.advance(_times[p_frame])


## How far the hair that is drawn is from the page's of that frame.
func _compare(p_worn: Dictionary, p_frame: int) -> void:
	var row := _moved.size() / _times.size()
	var here: PackedFloat32Array = (p_worn.hair.strands.moved as PackedByteArray).to_float32_array()
	var there := _moved.slice(row * p_frame, row * (p_frame + 1)).to_float32_array()
	if here.size() != there.size():
		return
	p_worn.compared += 1
	for knot in here.size() / 4:
		p_worn.worst = maxf(p_worn.worst, _file.settings.motion.metre * Vector3(here[4 * knot] - there[4 * knot],
				here[4 * knot + 1] - there[4 * knot + 1], here[4 * knot + 2] - there[4 * knot + 2]).length())


static func _transform(p_v: PackedFloat64Array, p_at: int, p_metre: float) -> Transform3D:
	return Transform3D(Vector3(p_v[p_at], p_v[p_at + 4], p_v[p_at + 8]), Vector3(p_v[p_at + 1], p_v[p_at + 5], p_v[p_at + 9]),
			Vector3(p_v[p_at + 2], p_v[p_at + 6], p_v[p_at + 10]), Vector3(p_v[p_at + 3], p_v[p_at + 7], p_v[p_at + 11]) * p_metre)


func _initialize() -> void:
	var arguments := OS.get_cmdline_user_args()
	if not HangingHair.load_library():
		print("AVBD_HAIR_SKIPPED the solver's library is not built (avbd_hair/native)")
		quit(0)
		return
	_file = ArrayFile.open(arguments[0]) if arguments.size() == 1 else null
	if _file == null or not _file.has("moved"):
		print("FAIL give the recording of editor/tests/physics/hang_tape.mjs")
		quit(1)
		return
	_times = (_file.bytes("times") as PackedByteArray).to_float64_array()
	_pushes = (_file.bytes("pushes") as PackedByteArray).to_float64_array()
	_poses = (_file.bytes("poses") as PackedByteArray).to_float64_array()
	_moved = _file.bytes("moved")
	var same := _play()
	_check(same[0] == -1 and same[1], "%d frames and the memory after them have the page's bits (first other frame %d)" % [_times.size(), same[0]])
	var drag := _play(1.000001)
	_check(drag[0] >= 0 and not drag[1], "control: a drag a millionth larger is seen, at frame %d" % drag[0])
	var short := _play(1.0, 60)
	_check(short[0] == 60 and not short[1], "control: a step left out of frame 60 is seen, at frame %d" % short[0])


## The engine runs the modifiers of a skeleton once a drawn frame, after this; the hair that is drawn is the frame's
## before it.
func _process(_delta: float) -> bool:
	if _file == null:
		return true
	_frame += 1
	if _frame == 1:
		_wear(0.0)
		_wear(deg_to_rad(0.1))
	var playing := _frame - 10
	if playing < 0:
		return false
	for worn in _worn:
		if playing >= 2 and playing - 2 < _times.size():
			_compare(worn, playing - 2)
		_pose(worn, mini(playing, _times.size() - 1))
	if playing < _times.size() + 2:
		return false
	var all: bool = _worn.size() == 2 and _worn[0].compared == _times.size() and _worn[1].compared == _times.size()
	_check(all, "every frame of both skeletons was compared")
	if all:
		_check(_worn[0].worst <= AVATAR_METRES, "on a skeleton no knot is further than %s mm from the page's: %s mm" % [AVATAR_METRES * 1e3, _worn[0].worst * 1e3])
		_check(_worn[1].worst > AVATAR_METRES, "control: a head turned 0.1 degrees more is seen, %s mm" % (_worn[1].worst * 1e3))
	print("AVBD_HAIR %s" % ("FAIL" if _failed else "PASS"))
	quit(1 if _failed else 0)
	return true
