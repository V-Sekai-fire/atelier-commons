# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Avatars put strand hair on (hanging_hair.gd `wear`). TAPE is made as for parity_test.gd:
##   godot --headless --path . --script res://tests/avbd_hair/wear_test.gd -- TAPE
## Required: the avatar's own hair surface and hair springs go, and only those; of six other people as many
## as fit in the solver's time have moving hair, the nearest, and the rest have it at rest; hair begins to move when its wearer comes near;
## one's own hair is only for others to see. Controls: an avatar is left as it was, hair
## and springs, when the hairstyle beside its file is missing, of an older version, or only half there.

const HangingHair := preload("res://avbd_hair/hanging_hair.gd")
const PATH := "user://avbd_hair_wear_test.vrm"


class Spring:
	extends RefCounted
	var joint_nodes := PackedStringArray()


class Springs:
	extends Node
	var spring_bones: Array = []


class Person:
	extends Node3D
	const THIRD_PERSON_LAYERS := 1 << 10
	var skeleton := Skeleton3D.new()
	var secondary := Springs.new()
	var mesh := MeshInstance3D.new()
	var viewer_metres := 0.0

	static var shared: ArrayMesh

	func _init(p_metres: float) -> void:
		viewer_metres = p_metres
		for bone: Array in [["head", 1.5], ["chest", 1.3]]:
			skeleton.set_bone_rest(skeleton.add_bone(bone[0]), Transform3D(Basis.IDENTITY, Vector3(0.0, bone[1], 0.0)))
		skeleton.reset_bone_poses()
		for chain in ["Hair.Root", "Tail"]:
			var spring := Spring.new()
			spring.joint_nodes = [chain, chain + ".001"]
			secondary.spring_bones.append(spring)
		if shared == null:
			shared = _two_surfaces()
		mesh.mesh = shared
		add_child(skeleton)
		add_child(secondary)
		add_child(mesh)

	static func _two_surfaces() -> ArrayMesh:
		var surfaces := ArrayMesh.new()
		for material_name in ["Hair", "Horns"]:
			surfaces.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, QuadMesh.new().get_mesh_arrays())
			var material := StandardMaterial3D.new()
			material.resource_name = material_name
			surfaces.surface_set_material(surfaces.get_surface_count() - 1, material)
		return surfaces

	func hair() -> SkeletonModifier3D:
		return skeleton.get_node_or_null("HangingHair")


var _frame := 0
var _own: Person
## By what is wrong with the hairstyle.
var _bare := {}
var _others: Array[Person] = []
var _failed := false


func _check(p_passed: bool, p_text: String) -> void:
	print("%s %s" % ["PASS" if p_passed else "FAIL", p_text])
	_failed = _failed or not p_passed


static func _find(p_in: PackedByteArray, p_what: PackedByteArray) -> int:
	var at := p_in.find(p_what[0])
	while at >= 0 and p_in.slice(at, at + p_what.size()) != p_what:
		at = p_in.find(p_what[0], at + 1)
	return at


func _is_moving(p_person: Person) -> bool:
	return p_person.hair()._share == 1.0 and p_person.hair().solved_in > 0.0


func _process(_delta: float) -> bool:
	if not HangingHair.load_library():
		print("AVBD_HAIR_SKIPPED the solver's library is not built (avbd_hair/native)")
		return true
	_frame += 1
	# Four of them fit.
	HangingHair._typical = 1.0
	if _frame == 1:
		ProjectSettings.set_setting(HangingHair.BUDGET_SETTING, 4.5)
		Engine.max_fps = 90
		if OS.get_cmdline_user_args().size() != 1 or DirAccess.copy_absolute(OS.get_cmdline_user_args()[0],
				ProjectSettings.globalize_path(PATH.get_basename() + ".strands")) != OK:
			print("FAIL give the recording of editor/tests/physics/hang_tape.mjs")
			quit(1)
			return true
		_own = Person.new(0.0)
		var whole := FileAccess.get_file_as_bytes(PATH.get_basename() + ".strands")
		var older := whole.duplicate()
		var at := _find(whole, '"version":2'.to_ascii_buffer())
		older[at + 10] = "0".unicode_at(0)
		FileAccess.open("user://older.strands", FileAccess.WRITE).store_buffer(older)
		FileAccess.open("user://half.strands", FileAccess.WRITE).store_buffer(whole.slice(0, whole.size() / 2))
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://missing.strands"))
		for problem in ["missing", "older", "half"]:
			_bare[problem] = Person.new(0.0)
		for metres in [3.0, 1.0, 2.0, 9.0, 2.5, 3.5]:
			_others.append(Person.new(metres))
		for person: Person in [_own] + _others:
			root.add_child(person)
			HangingHair.wear(person, PATH, person == _own)
		for problem: String in _bare:
			root.add_child(_bare[problem])
			HangingHair.wear(_bare[problem], "user://%s.vrm" % problem, true)
		_check(_own.mesh.mesh.get_surface_count() == 2, "the avatar keeps its own hair until the new is ready")
	for person: Person in [_own] + _others:
		if person.hair() != null and person != _own:
			# So that a busy machine does not change how many fit.
			person.hair().fixed_time = 1.0 / 90.0
		person.skeleton.set_bone_pose_rotation(0, Quaternion(Vector3.UP, sin(_frame * 0.1)))
	if _frame == 180:
		_check(_own.mesh.mesh.get_surface_count() == 1 and _own.mesh.mesh.surface_get_material(0).resource_name == "Horns"
				and _own.secondary.spring_bones.size() == 1 and _own.secondary.spring_bones[0].joint_nodes[0] == "Tail",
				"the hair and its springs are gone, the horns and the tail's are not")
		_check(_others.all(func(person: Person) -> bool: return person.mesh.mesh.get_surface_count() == 1) and Person.shared.get_surface_count() == 2,
				"all bodies made from one shared mesh lose their hair, and the shared mesh is not changed")
		for problem: String in _bare:
			var person: Person = _bare[problem]
			_check(person.mesh.mesh.get_surface_count() == 2 and person.secondary.spring_bones.size() == 2 and person.hair() == null
					and HangingHair._said.has("user://%s.strands" % problem), "control: with a hairstyle that is %s an avatar is left as it was, and the log says so" % problem)
		_check(_own.hair().strands.layers == Person.THIRD_PERSON_LAYERS and _others[0].hair().strands.layers == 1,
				"one's own hair is only for others to see")
		_check(_is_moving(_own), "one's own hair moves")
		_check(_others.map(_is_moving) == [true, true, true, false, true, false], "the four nearest of the others move: %s" % [_others.map(_is_moving)])
		_others[3].viewer_metres = 0.5
	if _frame < 300:
		return false
	_check(_others.map(_is_moving) == [false, true, true, true, true, false], "who comes near moves, and the fifth rests: %s" % [_others.map(_is_moving)])
	for person: Person in [_own] + _bare.values() + _others:
		person.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH.get_basename() + ".strands"))
	print("AVBD_HAIR %s" % ("FAIL" if _failed else "PASS"))
	quit(1 if _failed else 0)
	return true
