# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends "crowd_view.gd"
## For each kind of avatar: the one with a skeleton, and beside it the same one in each mesh level of the crowd, untinted and
## in the same light, at 3 m and at 12 m; and five who walk, seen from before and from behind, where what a leg pushes
## through its clothes would be seen:
##   godot --path . --script res://tests/crowd/crowd_beside.gd -- --out=DIR --baked=FILE,FILE,... --avatars=FILE,FILE,...
## --avatars are the .vrm files that those were baked of, in the same order.


func _run() -> void:
	_options.people = 1
	_options.seconds = 1.0
	if not build():
		quit(1)
		return
	for material: ShaderMaterial in crowd._materials:
		material.set_shader_parameter(&"dyes", false)
	var view := SubViewport.new()
	view.size = Vector2i(2800, 1100)
	view.msaa_3d = Viewport.MSAA_4X
	view.world_3d = root.find_world_3d()
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var camera := Camera3D.new()
	view.add_child(camera)
	var parts: Array = []
	for index in 3:
		parts.append(preload("res://cube_sandbox/peer_bodies.gd").Part.new())
		parts[index].valid = true
	var files: PackedStringArray = _options.avatars.split(",", false)
	var spots: Array[float] = [-2.75, -1.65, -0.55, 0.55, 1.65, 2.75, 3.85]
	for kind in files.size():
		var avatar: Node3D = Avatar.new()
		world.add_child(avatar)
		if not avatar.setup(files[kind], Avatar.HEAD_WHOLE, true):
			continue
		var skeleton: Skeleton3D = avatar.skeleton
		var head_height := skeleton.get_bone_global_rest(skeleton.find_bone("Head")).origin.y
		crowd.level_by_number = true
		for index in Crowd.LEVELS:
			crowd.dress(index + 1, kind)
			crowd.heard(index + 1, [roundi(spots[index + 1] * 1e6), 0, -3_000_000], [0, 0, 0], 0)
		for far: float in [3.0, 12.0]:
			camera.position = Vector3(0.55, 1.2, far - 3.0)
			camera.rotation = Vector3(-0.08, 0.0, 0.0)
			camera.fov = 62.0 if far < 4.0 else 17.0
			parts[0].pose = Transform3D(Basis(Vector3.UP, PI), Vector3(spots[0], head_height + 0.06, -3.0))
			parts[1].pose.origin = Vector3(spots[0] + 0.25, 0.75, -3.0)
			parts[2].pose.origin = Vector3(spots[0] - 0.25, 0.75, -3.0)
			for frame in 60:
				avatar.follow(parts, 0.0, FRAME_SECONDS)
				# Each in a level of their own.
				for index in Crowd.LEVELS:
					crowd.hold(index + 1, Vector3(spots[index + 1], 0.0, -3.0), PI)
				crowd.step(camera.global_position, { 0: 0.0 }, FRAME_SECONDS)
				await process_frame
			await _save(view, "beside_%d_%d" % [kind, int(far)])
		avatar.queue_free()
		crowd.level_by_number = false
		camera.fov = 50.0
		for behind: bool in [false, true]:
			for index in 5:
				crowd.heard(index + 1, [roundi((index - 2) * 1.0e6), 0, 0], preload("res://cube_sandbox/player_packets.gd").velocity_of(Vector2i(0, 9830)), 0)
			for frame in 200:
				var walked := frame * FRAME_SECONDS * 1.2
				camera.position = Vector3(1.2, 0.9, walked + (-2.6 if behind else 2.6))
				camera.look_at(Vector3(0.0, 0.8, walked))
				crowd.step(camera.position, { 0: frame * FRAME_SECONDS * 32.0 }, FRAME_SECONDS)
				await process_frame
			await _save(view, "walk_%d_%s" % [kind, "behind" if behind else "before"])
	quit()


func _save(p_view: SubViewport, p_name: String) -> void:
	await RenderingServer.frame_post_draw
	p_view.get_texture().get_image().save_png(_options.out.path_join(p_name + ".png"))
