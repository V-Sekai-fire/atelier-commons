# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends Node3D
## One VRM on the person, loaded from a file when the client runs (V-Sekai-fire/godot-vrm, addons/vrm, with its
## MToon shaders at addons/Godot-MToon-Shader, whose path the materials name). The avatar is sized to the person,
## stands under their head and turns its head with theirs, and the model's spring bones are stepped by the addon.
## The arms stay in the model's rest pose for now. It is local: other participants do not see it.

const VRM_EXTENSION := "res://addons/vrm/vrm_extension.gd"
const HEAD_BONE := "Head"
const HAND_BONES: Array[String] = ["LeftHand", "RightHand"]
## A VRM faces +Z and a person faces -Z.
const FACING := Basis(Vector3.UP, PI)
## The engine setting that blends overlapping alpha-blended surfaces (hair cards) whatever their order. A later
## engine build has it; the client turns it on where it exists.
const TRANSPARENCY_SETTING := "rendering/oit/enabled"

var model: Node3D
var skeleton: Skeleton3D
## The addon's spring bone node (vrm_secondary.gd), or null for a model with no springs.
var secondary: Node3D
var _head_rest := Vector3.ZERO
var _size := 0.0
var _head_turn := Basis.IDENTITY
var _head_seen := false


## The scene of a .vrm or .glb file, or null.
static func load_model(p_path: String) -> Node3D:
	var document := GLTFDocument.new()
	var extension: GLTFDocumentExtension = (load(VRM_EXTENSION) as GDScript).new()
	document.register_gltf_document_extension(extension, true)
	var state := GLTFState.new()
	# 8: generate tangents, which meshes with blend shapes need.
	var scene: Node3D = null
	if document.append_from_file(p_path, state, 8) == OK:
		scene = document.generate_scene(state) as Node3D
	document.unregister_gltf_document_extension(extension)
	return scene


## Turns order-independent transparency on where the engine has it. False where it has not.
static func use_order_independent_transparency() -> bool:
	if not ProjectSettings.has_setting(TRANSPARENCY_SETTING):
		return false
	ProjectSettings.set_setting(TRANSPARENCY_SETTING, true)
	return true


## Loads the avatar and rigs it to follow a person. False, with the reason printed, when the file is no humanoid.
func setup(p_path: String) -> bool:
	model = load_model(p_path)
	if model == null:
		print("cube sandbox: cannot load the avatar %s" % p_path)
		return false
	name = "Avatar"
	use_order_independent_transparency()
	add_child(model)
	skeleton = model.find_child("GeneralSkeleton", true, false) as Skeleton3D
	secondary = model.find_child("secondary", true, false) as Node3D
	if skeleton == null or skeleton.find_bone(HEAD_BONE) < 0 or skeleton.find_bone(HAND_BONES[0]) < 0 \
			or skeleton.find_bone(HAND_BONES[1]) < 0:
		print("cube sandbox: the avatar %s has no humanoid head and hands" % p_path)
		model.queue_free()
		model = null
		return false
	_head_rest = skeleton.get_bone_global_rest(skeleton.find_bone(HEAD_BONE)).origin
	# The head is posed by the skeleton's first modifier: before the springs are stepped, and when bone poses hold.
	var poser: SkeletonModifier3D = (load("res://cube_sandbox/avatar_pose_modifier.gd") as GDScript).new()
	poser.name = "PersonPose"
	poser.set("pose", _pose_skeleton)
	skeleton.add_child(poser)
	skeleton.move_child(poser, 0)
	return true


## The head bone takes the head's turn: run by the skeleton's first modifier.
func _pose_skeleton() -> void:
	if not _head_seen:
		return
	var bone := skeleton.find_bone(HEAD_BONE)
	var parent_turn := (skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.get_bone_parent(bone))).basis.orthonormalized()
	skeleton.set_bone_pose_rotation(bone, (parent_turn.inverse() * _head_turn).get_rotation_quaternion())


## Steps the model's spring bones, or leaves them where they are.
func set_springs_enabled(p_enabled: bool) -> void:
	var stepper: Node = secondary.get("internal_modifier_node") if secondary != null else null
	if stepper != null:
		stepper.set("active", p_enabled)


## Puts the avatar on the person: p_parts are the head, the left hand and the right hand (pose_source.gd Part), and
## p_floor_height is where the person's floor is.
func follow(p_parts: Array, p_floor_height := 0.0) -> void:
	if model == null:
		return
	var head: RefCounted = p_parts[0]
	if not head.valid:
		return
	# The avatar is sized once, to the person: its head at rest is as high as theirs when first seen.
	if _size == 0.0:
		_size = clampf((head.pose.origin.y - p_floor_height) / _head_rest.y, 0.25, 4.0)
	# The body stands under the head, turned the way the head faces; the head bone takes the head's whole turn.
	var facing: Vector3 = -head.pose.basis.z
	var turn := Basis(Vector3.UP, atan2(-facing.x, -facing.z)) * FACING
	model.global_transform = Transform3D(turn.scaled(Vector3.ONE * _size), head.pose.origin - turn * (_head_rest * _size))
	_head_turn = head.pose.basis.orthonormalized() * FACING
	_head_seen = true


## The avatar's materials and how each is blended: "mix" materials are the ones order-independent transparency
## takes; "scissor" and "opaque" ones are not blended at all. As [name, kind].
func material_blends() -> Array:
	var blends: Array = []
	if model == null:
		return blends
	for instance: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for surface in instance.mesh.get_surface_count():
			var material := instance.get_active_material(surface)
			var kind := "opaque"
			if material is ShaderMaterial and (material as ShaderMaterial).shader != null:
				var shader := (material as ShaderMaterial).shader.resource_path.get_file()
				kind = "scissor" if shader.contains("cutout") else ("mix" if shader.contains("trans") else "opaque")
			elif material is BaseMaterial3D:
				var base := material as BaseMaterial3D
				if base.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA:
					kind = "mix" if base.blend_mode == BaseMaterial3D.BLEND_MODE_MIX else "other blend"
				elif base.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
					kind = "scissor"
			blends.append([material.resource_name if material != null else "", kind])
	return blends
