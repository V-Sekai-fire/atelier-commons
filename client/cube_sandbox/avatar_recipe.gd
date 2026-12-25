# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## What the client adds to Mire's own VRM when it loads it, in memory only: the file is never changed and no
## changed copy is written. The file has a humanoid skeleton and bone chains for the hair, ears, tail and skirt,
## but no spring bones, and its hair is drawn opaque though its texture has soft alpha. So the client puts a spring
## on each chain and sets the hair to alpha blending, when, and only when, the texture has soft alpha.
##
## Why not a derived file: the addon's exporter writes VRM 1.0, and the addon's VRM 1.0 reader does not load such a
## file outside the editor's importer on the engine the client runs on (it looks for the skeleton before the scene
## has one by that name). The addon reads VRM 0.x, which the source is, at run time.

const Skirt := preload("skirt.gd")
## A chain is every bone from a child of one of these down to its leaf.
## The chains of the skirt are left out: no vertex of the file hangs on them, the skirt goes with hips and thighs.
const CHAIN_PARENTS: Array[String] = ["Hair.Root", "Hair.Front", "Ear.Root"]
## A chain also starts at each of these.
const CHAIN_ROOTS: Array[String] = ["Tail.001"]
## Bones that only hold other chains: not chains themselves.
const NOT_CHAINS: Array[String] = ["Hair.Front"]
## The springs' settings, the same for every joint of a chain, by how the chain's name begins; HAIR for the others.
## How far a chain leans while its wearer goes on at one speed is drag times that speed over stiffness.
const HAIR := { stiffness = 1.0, drag = 0.4, gravity = 0.05 }
const CALM := { Ear = { stiffness = 16.0, drag = 0.8, gravity = 0.0 }, Tail = { stiffness = 16.0, drag = 0.8, gravity = 0.0 } }
const HIT_RADIUS_METRES := 0.02
## The skirt is the lowest piece of this surface (skirt.gd).
const DRESS_MATERIAL := "Mire.Mt.Fleure.Dress"
## The hair is alpha-blended when at least this share of its texture is neither clear nor solid.
const SOFT_ALPHA_SHARE := 0.005
const HAIR_MATERIAL := "Mire.Mt.Hair"


## Applies the recipe to a loaded model that is not in the tree yet. Returns what it did:
## { springs: the chains' first bones, skirt: its vertices, hair_soft_alpha: the share, hair_blended: bool }.
static func apply(p_model: Node3D, p_skeleton: Skeleton3D, p_secondary: Node3D) -> Dictionary:
	var done := { springs = PackedStringArray(), skirt = 0, hair_soft_alpha = 0.0, hair_blended = false }
	if p_secondary != null and p_secondary.get("spring_bones") == null:
		var springs: Array[VRMSpringBone] = []
		for bone in p_skeleton.get_bone_count():
			var parent := p_skeleton.get_bone_parent(bone)
			var bone_name := p_skeleton.get_bone_name(bone)
			var starts: bool = CHAIN_ROOTS.has(bone_name) or (parent >= 0 and CHAIN_PARENTS.has(p_skeleton.get_bone_name(parent)))
			if not starts or NOT_CHAINS.has(bone_name):
				continue
			var spring := VRMSpringBone.new()
			spring.comment = bone_name
			spring.resource_name = bone_name
			var joint := bone
			while joint >= 0:
				spring.joint_nodes.append(p_skeleton.get_bone_name(joint))
				spring.stiffness_force.append(1.0)
				spring.drag_force.append(1.0)
				spring.gravity_power.append(1.0)
				spring.hit_radius.append(1.0)
				var children := p_skeleton.get_bone_children(joint)
				joint = children[0] if children.size() == 1 else -1
			var settings: Dictionary = CALM.get(bone_name.get_slice(".", 0), HAIR)
			spring.stiffness_scale = settings.stiffness
			spring.drag_force_scale = settings.drag
			spring.gravity_scale = settings.gravity
			spring.hit_radius_scale = HIT_RADIUS_METRES
			if spring.joint_nodes.size() >= 2:
				springs.append(spring)
				done.springs.append(bone_name)
		if not springs.is_empty():
			p_secondary.set_script(load("res://addons/vrm/vrm_secondary.gd"))
			p_secondary.set("skeleton", p_secondary.get_path_to(p_skeleton))
			p_secondary.set("spring_bones", springs)
			p_model.set("spring_bones", springs)
	var skirt: SkeletonModifier3D = Skirt.new()
	skirt.name = "Skirt"
	done.skirt = skirt.wear(p_model, p_skeleton, DRESS_MATERIAL)
	if done.skirt > 0:
		# After whatever poses the legs.
		p_skeleton.add_child(skirt, false, Node.INTERNAL_MODE_BACK)
	else:
		skirt.free()
	for instance: MeshInstance3D in p_model.find_children("*", "MeshInstance3D", true, false):
		for surface in instance.mesh.get_surface_count():
			var material := instance.get_active_material(surface) as BaseMaterial3D
			if material == null or material.resource_name != HAIR_MATERIAL or material.albedo_texture == null:
				continue
			done.hair_soft_alpha = soft_alpha_share(material.albedo_texture.get_image())
			if done.hair_soft_alpha >= SOFT_ALPHA_SHARE:
				material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				material.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
				done.hair_blended = true
	return done


## The share of an image's texels that are neither clear nor solid, sampled every fourth texel each way.
static func soft_alpha_share(p_image: Image) -> float:
	if p_image == null or p_image.is_empty():
		return 0.0
	if p_image.is_compressed():
		p_image.decompress()
	var soft := 0
	var seen := 0
	for y in range(0, p_image.get_height(), 4):
		for x in range(0, p_image.get_width(), 4):
			var alpha := p_image.get_pixel(x, y).a
			seen += 1
			if alpha > 0.02 and alpha < 0.98:
				soft += 1
	return float(soft) / float(maxi(seen, 1))
