# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SkeletonModifier3D
## A hairstyle of the editor on an avatar: moved by the editor's solver (native/, one Slang source for both) and drawn
## as strands. The file holds the hairstyle and the solver's own memory, so nothing here is a number of the hair.
##
## The solver works in the space of the avatar at rest, in the file's own metre: `motion.metre` of the skeleton's. Each
## bone it knows is handed over as far as it has turned and gone from its rest. The solver steps when the skeleton's
## modifiers run, so put this after everything that poses the skeleton.
##
## No frame waits for the solver. It is given the bones of this frame and works on while the frame is drawn; what is
## drawn is the last result it finished, a frame old. A result is told on the head, and the head is where it is now, so
## the hair never comes off it: only its swing is late. When the solver is not done in time the hair keeps its shape
## for that frame and the next frame solves both.

const ArrayFile := preload("array_file.gd")
const Strands := preload("strands.gd")
## In a folder the editor does not look into, so that a checkout without the built library loads without an error.
const LIBRARY := "res://avbd_hair/native/avbd.gdextension"
const GRAVITY := Vector3(0.0, -9.81, 0.0)

## An acceleration in the world that swings the hair: wind, or the editor's shake.
var push := Vector3.ZERO
## A frame of this length whatever the clock says, for a run that must repeat: such a run does wait for the solver.
## 0 is the clock's.
var fixed_time := 0.0
var strands: MultiMeshInstance3D
## Milliseconds from when the solver was asked until its last thread was done; how long this node held up the frame;
## how many frames found the solver not done.
var solved_in := 0.0
var held_up := 0.0
var late := 0
var _solvers: RefCounted
var _bones := PackedInt32Array()
var _rests: Array[Transform3D] = []
var _hair_bone := 0
var _metre := 1.0
var _time := 0.0
var _asked := false
## Steps a second, the longest frame that is solved and how far a bone may go in one, before all is put at rest.
var _timing: Array = []


## False, with the reason printed, when the file has no motion, the skeleton lacks a bone or the library is not built.
func setup(p_path: String, p_skeleton: Skeleton3D) -> bool:
	var file: RefCounted = ArrayFile.open(p_path)
	if file == null or not file.settings.has("motion"):
		print("hair: %s holds no hair that moves" % p_path)
		return false
	if not load_library():
		print("hair: the solver's library is not built (avbd_hair/native)")
		return false
	var motion: Dictionary = file.settings.motion
	for index in (motion.bones as Array).size():
		var bone := p_skeleton.find_bone(motion.bones[index])
		if bone < 0:
			print("hair: the avatar has no bone %s" % motion.bones[index])
			return false
		_bones.append(bone)
		var v: Array = motion.rests[index]
		_rests.append(Transform3D(Vector3(v[0], v[4], v[8]), Vector3(v[1], v[5], v[9]), Vector3(v[2], v[6], v[10]), Vector3(v[3], v[7], v[11])))
	_hair_bone = int(motion.bone)
	_metre = motion.metre
	_timing = motion.timing
	_solvers = ClassDB.instantiate(&"AvbdSolvers")
	var sizes := (file.bytes("solver_sizes") as PackedByteArray).to_int32_array()
	var integers: PackedByteArray = file.bytes("solver_integers")
	var reals: PackedByteArray = file.bytes("solver_reals")
	var at := Vector2i.ZERO
	for solver in sizes.size() / 2:
		var size := Vector2i(sizes[2 * solver] * 4, sizes[2 * solver + 1] * 8)
		_solvers.add(integers.slice(at.x, at.x + size.x), reals.slice(at.y, at.y + size.y))
		at += size
	strands = Strands.new()
	strands.setup(file)
	strands.top_level = true
	add_child(strands)
	return true


static func load_library() -> bool:
	if ClassDB.class_exists(&"AvbdSolvers"):
		return true
	var name_of := "avbd.windows.x86_64.dll" if OS.has_feature("windows") else "avbd.linux.x86_64.so"
	if not FileAccess.file_exists(LIBRARY.get_base_dir().path_join(name_of)):
		return false
	return GDExtensionManager.load_extension(LIBRARY) == GDExtensionManager.LOAD_STATUS_OK


func _process_modification_with_delta(p_delta: float) -> void:
	if _solvers == null:
		return
	var began := Time.get_ticks_usec()
	if p_delta > 0.0:
		_time += fixed_time if fixed_time > 0.0 else p_delta
	var skeleton := get_skeleton()
	var size := skeleton.global_basis.get_scale().x * _metre
	var bones := PackedFloat64Array()
	var hair := Transform3D.IDENTITY
	for index in _bones.size():
		var bone := _bones[index]
		var gone := skeleton.global_transform * skeleton.get_bone_global_pose(bone) * skeleton.get_bone_global_rest(bone).affine_inverse()
		var place := Transform3D(gone.basis.orthonormalized(), gone.origin / size) * _rests[index]
		for row in 3:
			bones.append_array([place.basis.x[row], place.basis.y[row], place.basis.z[row], place.origin[row]])
		if index == _hair_bone:
			hair = place
	if p_delta <= 0.0:
		# The engine runs the modifiers once more in a frame in which a bone was set: only where the head is counts then.
		pass
	elif fixed_time > 0.0 or _solvers.finished():
		if _asked:
			strands.move(_solvers.moved())
			solved_in = _solvers.milliseconds()
		var down := GRAVITY / size
		var sideways := push / size
		_solvers.begin(bones, PackedFloat64Array([_time, _timing[0], _timing[1], _timing[2],
				down.x, down.y, down.z, sideways.x, sideways.y, sideways.z]))
		_asked = true
		_time = 0.0
	else:
		late += 1
	strands.global_transform = Transform3D(hair.basis * size, hair.origin * size)
	held_up = (Time.get_ticks_usec() - began) / 1000.0
