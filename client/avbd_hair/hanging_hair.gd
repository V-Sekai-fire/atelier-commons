# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SkeletonModifier3D
## A hairstyle on an avatar, moved by the editor's solver (native/, one Slang source for both) and drawn as strands
## (strands.gd) or as the avatar's own hair mesh (shell.gd), as the file has it. The file holds the hairstyle and the solver's own memory, so nothing here is a number of the hair.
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
const Shell := preload("shell.gd")
## In a folder the editor does not look into, so that a checkout without the built library loads without an error.
const LIBRARY := "res://avbd_hair/native/avbd.gdextension"
## Other people's hair is solved with fewer knots and one step a frame (the file's `far` memory). Nearest first, it moves
## for as many as fit in this many milliseconds of solving a frame, by what theirs has taken; the rest have it at rest.
## Going to rest and back takes FADE_SECONDS.
const BUDGET_SETTING := "hidama/hair_solver_milliseconds"
const BUDGET_MILLISECONDS := 3.0
const FADE_SECONDS := 0.3
## Somebody whose hair moves counts as this much nearer, so that two people at one distance do not take turns.
const KEEP_METRES := 0.5
## The memory of a solver that this library reads (editor/src/physics/strands/hang.js).
const VERSION := 2
## A head that turns more than this from one frame to the next was turned by the program, and its hair begins from rest.
const TURNED_AT_ONCE := 0.5

## An acceleration in the world that swings the hair: wind, or the editor's shake.
var push := Vector3.ZERO
## A frame of this length whatever the clock says, for a run that must repeat: such a run does wait for the solver.
## 0 is the clock's.
var fixed_time := 0.0
## What draws it: strands.gd or shell.gd.
var strands: GeometryInstance3D
## Milliseconds from when the solver was asked until its last thread was done; how long this node held up the frame;
## how many frames found the solver not done.
var solved_in := 0.0
var held_up := 0.0
var late := 0
## Whether the viewer wears it. Otherwise `avatar.viewer_metres` says how far the viewer is, where the avatar has that.
var own_body := true
var avatar: Node
var _solvers: RefCounted
var _share := 1.0
static var _others: Array[SkeletonModifier3D] = []
## What one of them takes, in milliseconds, slowly following what is measured.
static var _typical := 0.3
## By path: { file, look }, and the tasks that are making one.
static var _styles := {}
static var _tasks := {}
## By mesh: the same without its hair.
static var _shorn := {}
static var _said := {}
var _bones := PackedInt32Array()
var _rests: Array[Transform3D] = []
var _unrests: Array[Transform3D] = []
var _places := PackedFloat64Array()
var _hair_bone := 0
var _metre := 1.0
var _time := 0.0
var _faced := Basis.IDENTITY
var _asked := false
## Steps a second, the longest frame that is solved and how far a bone may go in one, before all is put at rest.
var _timing: Array = []
## Gravity, what the still air takes of the head's speed a second, and the most that may be: the file's numbers.
var _gravity := 0.0
var _air := 0.0
var _air_most := 0.0


## Gives an avatar that has just been set up the moving hair made for it, if there is any: the file beside the avatar's
## own with the ending .strands. Whatever is missing, the avatar keeps the hair and the springs it has. The file is read
## on another thread, once however many wear it, and the hair changes over when that is done.
static func wear(p_avatar: Node3D, p_path: String, p_own_body: bool) -> void:
	var path := p_path.get_basename() + ".strands"
	if p_avatar.get("skeleton") == null:
		return
	if not FileAccess.file_exists(path):
		_say(path, "is not there")
		return
	if not load_library():
		_say(path, "needs the solver's library, which is not built (avbd_hair/native)")
		return
	var hair: SkeletonModifier3D = (load("res://avbd_hair/hanging_hair.gd") as GDScript).new()
	hair.name = "HangingHair"
	hair.own_body = p_own_body
	hair.avatar = p_avatar
	(p_avatar.get("skeleton") as Skeleton3D).add_child(hair)
	if not _styles.has(path) and not _tasks.has(path):
		_tasks[path] = WorkerThreadPool.add_task(_read.bind(path), false, "Reading a hairstyle")
	hair._put_on(path)


## Why somebody keeps the hair and the springs they have: a line for each file, however many wear it.
static func _say(p_path: String, p_why: String) -> void:
	if not _said.has(p_path):
		_said[p_path] = true
		print("hair: %s %s; the avatar keeps its own springs" % [p_path.get_file(), p_why])


static func _read(p_path: String) -> void:
	var file: RefCounted = ArrayFile.open(p_path)
	var style := _style_of(file)
	(func() -> void: _styles[p_path] = style).call_deferred()


static func _style_of(p_file: RefCounted) -> Dictionary:
	return { file = p_file, look = Strands.look_of(p_file) if p_file != null and p_file.has("fibers") else {} }


func _put_on(p_path: String) -> void:
	while not _styles.has(p_path):
		await get_tree().process_frame
		if not is_inside_tree():
			return
	if _tasks.has(p_path):
		WorkerThreadPool.wait_for_task_completion(_tasks[p_path])
		_tasks.erase(p_path)
	if not setup(p_path, get_skeleton()):
		queue_free()
		return
	var replaces: Dictionary = _styles[p_path].file.settings.get("replaces", {})
	for instance: MeshInstance3D in avatar.find_children("*", "MeshInstance3D", true, false):
		if instance != strands and instance.mesh is ArrayMesh:
			_take_off(instance, replaces)
	var secondary: Node = avatar.get("secondary")
	if secondary != null and secondary.get("spring_bones") != null:
		# The add-on starts afresh when it finds another list than its own.
		var kept: Array = secondary.spring_bones.duplicate()
		for index in range(kept.size() - 1, -1, -1):
			if kept[index].joint_nodes.size() > 0 and kept[index].joint_nodes[0] in replaces.get("chains", []):
				kept.remove_at(index)
		secondary.spring_bones = kept
		if avatar.has_method("springs_changed"):
			avatar.springs_changed()
	if own_body and strands is Strands:
		# Not in front of the wearer's own eyes, as the rest of the head.
		strands.layers = avatar.THIRD_PERSON_LAYERS


## Takes the surfaces of p_replaces.materials off. Bodies share their meshes, so the mesh without hair is another one,
## made once for each.
static func _take_off(p_instance: MeshInstance3D, p_replaces: Dictionary) -> void:
	var from: ArrayMesh = p_instance.mesh
	if not _shorn.has(from):
		_shorn[from] = _without(from, p_replaces)
	var mesh: ArrayMesh = _shorn[from]
	if mesh == from:
		return
	var overrides := {}
	for surface in from.get_surface_count():
		overrides[from.surface_get_name(surface)] = p_instance.get_surface_override_material(surface)
	p_instance.mesh = mesh
	for surface in mesh.get_surface_count():
		p_instance.set_surface_override_material(surface, overrides.get(mesh.surface_get_name(surface)))


static func _without(p_mesh: ArrayMesh, p_replaces: Dictionary) -> ArrayMesh:
	var without := ArrayMesh.new()
	var changed := false
	for surface in p_mesh.get_surface_count():
		var material := p_mesh.surface_get_material(surface)
		if material != null and material.resource_name in p_replaces.get("materials", []):
			changed = true
			continue
		var arrays := p_mesh.surface_get_arrays(surface)
		without.add_surface_from_arrays(p_mesh.surface_get_primitive_type(surface), arrays, [], {}, p_mesh.surface_get_format(surface) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
		var index := without.get_surface_count() - 1
		without.surface_set_name(index, p_mesh.surface_get_name(surface))
		without.surface_set_material(index, material)
	return without if changed and p_mesh.get_blend_shape_count() == 0 else p_mesh


func _enter_tree() -> void:
	if not own_body:
		_others.append(self)


func _exit_tree() -> void:
	_others.erase(self)


func _metres() -> float:
	var metres: Variant = avatar.get("viewer_metres") if avatar != null else null
	return metres if metres != null else 0.0


## Whether this is among the hair that is moved, by how far the viewer is.
func _is_near() -> bool:
	if own_body:
		return true
	var here := _metres() - (KEEP_METRES if _share > 0.0 else 0.0)
	var with_nearer := _typical
	for other in _others:
		var there: float = other._metres() - (KEEP_METRES if other._share > 0.0 else 0.0)
		if other != self and (there < here or (there == here and other.get_instance_id() < get_instance_id())):
			with_nearer += _typical
	return with_nearer <= ProjectSettings.get_setting(BUDGET_SETTING, BUDGET_MILLISECONDS)


## False, with the reason printed, when the file has no motion, the skeleton lacks a bone or the library is not built.
func setup(p_path: String, p_skeleton: Skeleton3D) -> bool:
	if not _styles.has(p_path):
		var read: RefCounted = ArrayFile.open(p_path)
		_styles[p_path] = _style_of(read)
	var file: RefCounted = _styles[p_path].file
	if file == null or not file.settings.has("motion"):
		_say(p_path, "holds no hair that moves")
		return false
	if int(file.settings.motion.get("version", 0)) != VERSION:
		_say(p_path, "is of version %d and this client reads %d" % [file.settings.motion.get("version", 0), VERSION])
		return false
	if not load_library():
		_say(p_path, "needs the solver's library, which is not built (avbd_hair/native)")
		return false
	var motion: Dictionary = file.settings.motion
	for index in (motion.bones as Array).size():
		var bone := p_skeleton.find_bone(motion.bones[index])
		if bone < 0:
			_say(p_path, "moves with the bone %s, which the avatar has not" % motion.bones[index])
			return false
		_bones.append(bone)
		_unrests.append(p_skeleton.get_bone_global_rest(bone).affine_inverse())
		var v: Array = motion.rests[index]
		_rests.append(Transform3D(Vector3(v[0], v[4], v[8]), Vector3(v[1], v[5], v[9]), Vector3(v[2], v[6], v[10]), Vector3(v[3], v[7], v[11])))
	_hair_bone = int(motion.bone)
	_places.resize(12 * _bones.size())
	_metre = motion.metre
	_gravity = motion.gravity
	_air = motion.air
	_air_most = motion.air_most
	var which := "solver" if own_body or not file.has("far_sizes") else "far"
	_timing = motion.timing if which == "solver" else motion.far_timing
	var solvers: RefCounted = ClassDB.instantiate(&"AvbdSolvers")
	var sizes := (file.bytes(which + "_sizes") as PackedByteArray).to_int32_array()
	var integers: PackedByteArray = file.bytes(which + "_integers")
	var reals: PackedByteArray = file.bytes(which + "_reals")
	var at := Vector2i.ZERO
	for solver in sizes.size() / 2:
		var size := Vector2i(sizes[2 * solver] * 4, sizes[2 * solver + 1] * 8)
		solvers.add(integers.slice(at.x, at.x + size.x), reals.slice(at.y, at.y + size.y))
		at += size
	if file.has("fibers"):
		strands = Strands.new()
		strands.setup(_styles[p_path].look)
	else:
		strands = Shell.new()
		if not _dress(file, solvers):
			_say(p_path, "was made for another mesh")
			strands.free()
			return false
	strands.top_level = true
	add_child(strands)
	_solvers = solvers
	return true


func _dress(p_file: RefCounted, p_solvers: RefCounted) -> bool:
	var worn := false
	for instance: MeshInstance3D in avatar.find_children("*", "MeshInstance3D", true, false):
		for surface in instance.mesh.get_surface_count():
			var material := instance.mesh.surface_get_material(surface)
			if material != null and material.resource_name in p_file.settings.replaces.materials:
				if not worn:
					worn = strands.setup(p_file, instance, surface, p_solvers)
				else:
					# The wearer's own avatar has its hair twice: for others to see, and for its shadow alone.
					strands.add_copy(instance)
	return worn


static func load_library() -> bool:
	return has_library(&"AvbdSolvers")


## Whether the built library is here and has p_class: one built earlier may lack the newer.
static func has_library(p_class: StringName) -> bool:
	if ClassDB.class_exists(p_class):
		return true
	if GDExtensionManager.is_extension_loaded(LIBRARY):
		return false
	var name_of := "avbd.windows.x86_64.dll" if OS.has_feature("windows") else "avbd.linux.x86_64.so"
	if not FileAccess.file_exists(LIBRARY.get_base_dir().path_join(name_of)):
		return false
	return GDExtensionManager.load_extension(LIBRARY) == GDExtensionManager.LOAD_STATUS_OK and ClassDB.class_exists(p_class)


func _process_modification_with_delta(p_delta: float) -> void:
	if _solvers == null:
		return
	var began := Time.get_ticks_usec()
	if p_delta > 0.0:
		_time += fixed_time if fixed_time > 0.0 else p_delta
	var skeleton := get_skeleton()
	var size := skeleton.global_basis.get_scale().x * _metre
	var world := skeleton.global_transform
	var gone := world * skeleton.get_bone_global_pose(_bones[_hair_bone]) * _unrests[_hair_bone]
	var hair := Transform3D(gone.basis.orthonormalized(), gone.origin / size) * _rests[_hair_bone]
	if p_delta > 0.0:
		if (_faced.inverse() * hair.basis).get_rotation_quaternion().get_angle() > TURNED_AT_ONCE:
			_time = INF
		_faced = hair.basis
	if p_delta <= 0.0:
		# The engine runs the modifiers once more in a frame in which a bone was set: only where the head is counts then.
		pass
	elif not _is_near():
		# Its time is not counted, and after so long a time the solver begins from rest.
		_share = maxf(_share - p_delta / FADE_SECONDS, 0.0)
		_time = INF
		if _solvers.finished():
			strands.show_motion(_share)
	elif fixed_time > 0.0 or _solvers.finished():
		_share = 1.0 if own_body else minf(_share + p_delta / FADE_SECONDS, 1.0)
		if _asked:
			strands.take(_solvers)
			strands.show_motion(_share)
			solved_in = _solvers.milliseconds()
			if not own_body and fixed_time <= 0.0:
				_typical = lerpf(_typical, solved_in, 0.02)
		for index in _bones.size():
			gone = world * skeleton.get_bone_global_pose(_bones[index]) * _unrests[index]
			var place := Transform3D(gone.basis.orthonormalized(), gone.origin / size) * _rests[index]
			var x := place.basis.x
			var y := place.basis.y
			var z := place.basis.z
			var at := 12 * index
			_places[at] = x.x
			_places[at + 1] = y.x
			_places[at + 2] = z.x
			_places[at + 3] = place.origin.x
			_places[at + 4] = x.y
			_places[at + 5] = y.y
			_places[at + 6] = z.y
			_places[at + 7] = place.origin.y
			_places[at + 8] = x.z
			_places[at + 9] = y.z
			_places[at + 10] = z.z
			_places[at + 11] = place.origin.z
		var sideways := push / size
		_solvers.begin(_places, PackedFloat64Array([_time, _timing[0], _timing[1], _timing[2],
				0.0, -_gravity / size, 0.0, sideways.x, sideways.y, sideways.z, _air, _air_most / size]))
		_asked = true
		_time = 0.0
	else:
		late += 1
	strands.global_transform = Transform3D(hair.basis * size, hair.origin * size)
	held_up = (Time.get_ticks_usec() - began) / 1000.0

