extends SceneTree
# Order-independent transparency check for the hair-card case. Modelled on misc/oit_scenes/oit_layers.gd of
# dev/order-independent-transparency (Godot's MIT licence): the reference is the exact depth-ordered over-blend
# of the quads a pixel's ray meets, computed here per marked pixel and per camera direction.
#   godot --path <project> --rendering-method forward_plus --script res://oit_hair_check.gd -- --out=DIR [--size=WxH]
# Prints one line per measurement and a final OIT_CHECK_PASS or OIT_CHECK_FAIL.

const BACKGROUND := Color(1, 1, 1)
const TOLERANCE_ON := 8.0  # of 255, worst channel, feature on
const MISS_OFF := 30.0  # of 255: with the feature off at least one marked pixel must miss by this much
const COLOURS := [Color(1, 0, 0, 0.5), Color(0, 0.8, 0, 0.5), Color(0, 0, 1, 0.5), Color(0.9, 0.7, 0, 0.5), Color(0.8, 0, 0.8, 0.5), Color(0, 0.7, 0.8, 0.5)]

var viewport: SubViewport
var camera: Camera3D
var scene_root: Node3D
var out_directory := ""
var size := Vector2i(640, 480)
var failures: Array[String] = []


func argument(prefix: String, fallback: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(prefix):
			return a.substr(prefix.length())
	return fallback


func material(colour: Color, priority: int = 0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = colour
	m.render_priority = priority
	return m


func quad(position: Vector3, yaw_degrees: float, quad_size: Vector2, colour: Color, priority: int = 0) -> MeshInstance3D:
	var mesh := QuadMesh.new()
	mesh.size = quad_size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material(colour, priority)
	instance.position = position
	instance.rotation.y = deg_to_rad(yaw_degrees)
	return instance


## The quads a pixel's ray meets, nearest first: [distance, colour]. `clean` is false when the pixel is near a
## quad's edge or two hits are nearly at the same depth, where a one-pixel difference would decide the colour.
func hits_of(pixel: Vector2, layers: Array, minimum_gap: float) -> Dictionary:
	var origin := camera.project_ray_origin(pixel)
	var direction := camera.project_ray_normal(pixel)
	var hits := []
	var clean := true
	for instance: MeshInstance3D in layers:
		var normal: Vector3 = instance.global_transform.basis.z.normalized()
		var hit: Variant = Plane(normal, normal.dot(instance.global_position)).intersects_ray(origin, direction)
		if hit == null:
			# The ray may point away from the plane's front; try the other face.
			hit = Plane(-normal, -normal.dot(instance.global_position)).intersects_ray(origin, direction)
		if hit == null:
			continue
		var local: Vector3 = instance.global_transform.affine_inverse() * (hit as Vector3)
		var half: Vector2 = (instance.mesh as QuadMesh).size * 0.5
		var margin := Vector2(absf(local.x) / half.x, absf(local.y) / half.y)
		if margin.x > 1.0 or margin.y > 1.0:
			if margin.x < 1.08 and margin.y < 1.08:
				clean = false
			continue
		if margin.x > 0.92 or margin.y > 0.92:
			clean = false
		hits.append([origin.distance_to(hit), (instance.material_override as StandardMaterial3D).albedo_color])
	hits.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for i in range(1, hits.size()):
		if hits[i][0] - hits[i - 1][0] < minimum_gap:
			clean = false
	return {"hits": hits, "clean": clean}


func expected(hits: Array) -> Color:
	var sum := Color(0, 0, 0, 0)
	var transmittance := 1.0
	for h in hits:
		var c: Color = (h[1] as Color).srgb_to_linear()  # albedo is given in sRGB; alpha is unchanged
		sum.r += c.r * c.a * transmittance
		sum.g += c.g * c.a * transmittance
		sum.b += c.b * c.a * transmittance
		transmittance *= 1.0 - c.a
	return Color(sum.r + BACKGROUND.r * transmittance, sum.g + BACKGROUND.g * transmittance, sum.b + BACKGROUND.b * transmittance).linear_to_srgb()


func error_255(a: Color, b: Color) -> float:
	return maxf(maxf(absf(a.r - b.r), absf(a.g - b.g)), absf(a.b - b.b)) * 255.0


func set_layers(layers: Array) -> void:
	for child in scene_root.get_children():
		scene_root.remove_child(child)
		child.queue_free()
	for l in layers:
		scene_root.add_child(l)


func set_feature(on: bool, slice_count: int = 128) -> void:
	ProjectSettings.set_setting("rendering/oit/enabled", on)
	ProjectSettings.set_setting("rendering/oit/slice_count", slice_count)


func frames(count: int) -> void:
	for i in count:
		await process_frame


func capture(file_name: String) -> Image:
	await frames(10)
	var image := viewport.get_texture().get_image()
	if not out_directory.is_empty() and not file_name.is_empty():
		image.save_png(out_directory.path_join(file_name))
	return image


func look(from_front: bool, distance: float) -> void:
	camera.position = Vector3(0, 0, distance if from_front else -distance)
	camera.rotation = Vector3(0, 0.0 if from_front else PI, 0)


## Marked pixels: a grid over the middle of the picture, kept where the reference is unambiguous.
func marked(layers: Array, minimum_gap: float) -> Array:
	var points := []
	for row in 5:
		for column in 11:
			var pixel := Vector2(size.x * (0.2 + 0.06 * column), size.y * (0.3 + 0.1 * row)).floor()
			var found := hits_of(pixel, layers, minimum_gap)
			if found["clean"] and found["hits"].size() >= 2:
				points.append([Vector2i(pixel), expected(found["hits"]), found["hits"].size()])
	return points


## Worst error over the marked pixels of the current view against the exact reference.
func worst_error(image: Image, points: Array) -> Array:
	var worst := 0.0
	var over_tolerance := 0
	for p in points:
		var e := error_255(image.get_pixelv(p[0]), p[1])
		worst = maxf(worst, e)
		if e > TOLERANCE_ON:
			over_tolerance += 1
	return [worst, over_tolerance]


func gpu_milliseconds() -> float:
	var total := 0.0
	var samples := 60
	await frames(20)
	for i in samples:
		await process_frame
		total += RenderingServer.viewport_get_measured_render_time_gpu(viewport.get_viewport_rid())
	return total / samples


func video_megabytes() -> float:
	return RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0


func hair_cards() -> Array:
	# Six cards about a head's width, crossing one another like hair cards: alternate yaw, 8 cm apart in depth.
	var layers := []
	for i in 6:
		layers.append(quad(Vector3(0.04 * (i - 2.5), 0, 0.08 * (i - 2.5)), 22.0 if i % 2 == 0 else -22.0, Vector2(1.3, 1.5), COLOURS[i]))
	return layers


func thin_layers(separation: float) -> Array:
	# Four flat layers `separation` apart, facing the camera, each a little smaller so every count of layers is seen.
	var layers := []
	for i in 4:
		layers.append(quad(Vector3(0, 0, -separation * i), 0.0, Vector2(1.5 - 0.1 * i, 1.5), COLOURS[i]))
	return layers


func _init() -> void:
	out_directory = argument("--out=", "")
	var size_text := argument("--size=", "640x480").split("x")
	size = Vector2i(int(size_text[0]), int(size_text[1]))
	if not out_directory.is_empty():
		DirAccess.make_dir_recursive_absolute(out_directory)
	viewport = SubViewport.new()
	viewport.size = size
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.msaa_3d = Viewport.MSAA_DISABLED
	root.add_child(viewport)
	RenderingServer.viewport_set_measure_render_time(viewport.get_viewport_rid(), true)
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = BACKGROUND
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	camera = Camera3D.new()
	camera.environment = environment
	camera.fov = 40.0
	camera.near = 0.05
	camera.far = 50.0
	viewport.add_child(camera)
	scene_root = Node3D.new()
	viewport.add_child(scene_root)
	camera.current = true
	await process_frame
	print("OIT_CHECK renderer=%s size=%s setting_known=%s adapter=%s" % [RenderingServer.get_current_rendering_method(), size, ProjectSettings.has_setting("rendering/oit/enabled"), RenderingServer.get_video_adapter_name()])

	# 1. Hair cards against the exact reference, from the front and from behind, feature off and on.
	var cards := hair_cards()
	set_layers(cards)
	var images := {}
	for on in [false, true]:
		set_feature(on)
		for from_front in [true, false]:
			look(from_front, 3.0)
			await frames(2)
			var points := marked(cards, 0.01)
			var name := "cards_%s_oit_%s" % ["front" if from_front else "back", "on" if on else "off"]
			var image: Image = await capture(name + ".png")
			images[name] = image
			var result := worst_error(image, points)
			print("OIT_CHECK %s marked=%d worst=%.1f/255 over_tolerance=%d" % [name, points.size(), result[0], result[1]])
			if points.size() < 10:
				failures.append(name + ": fewer than 10 marked pixels")
			if on and result[0] > TOLERANCE_ON:
				failures.append(name + ": feature on misses the reference")
			images[name + "_worst"] = result[0]
	if maxf(images["cards_front_oit_off_worst"], images["cards_back_oit_off_worst"]) < MISS_OFF:
		failures.append("control: feature off matches the reference, so the scene cannot tell")
	# Information only: the same pixel seen from the two directions (mirrored in x). Correct blending is
	# depth-ordered per view, so these legitimately differ with the feature on or off.
	for on_text in ["off", "on"]:
		var front: Image = images["cards_front_oit_" + on_text]
		var back: Image = images["cards_back_oit_" + on_text]
		var worst := 0.0
		for row in 5:
			for column in 11:
				var pixel := Vector2i(int(size.x * (0.2 + 0.06 * column)), int(size.y * (0.3 + 0.1 * row)))
				worst = maxf(worst, error_255(front.get_pixelv(pixel), back.get_pixel(size.x - 1 - pixel.x, pixel.y)))
		print("OIT_CHECK information front_versus_back oit_%s worst=%.1f/255" % [on_text, worst])

	# 2. Forced draw order: three overlapping layers, drawn back first then front first by render_priority.
	look(true, 3.0)
	var centre := Vector2i(size.x / 2, size.y / 2)
	for on in [false, true]:
		set_feature(on)
		var shots := []
		for back_first in [true, false]:
			var layers := []
			for i in 3:
				layers.append(quad(Vector3(0, 0, -0.3 * i), 0.0, Vector2(1.5, 1.5), COLOURS[i], ((2 - i) if back_first else i) - 1))
			set_layers(layers)
			var image: Image = await capture("")
			shots.append(image.get_pixelv(centre))
		var difference := error_255(shots[0], shots[1])
		print("OIT_CHECK forced_order oit_%s back_first=%s front_first=%s difference=%.1f/255" % ["on" if on else "off", shots[0], shots[1], difference])
		if on and difference > TOLERANCE_ON:
			failures.append("forced order: feature on depends on draw order")
		if not on and difference < MISS_OFF:
			failures.append("control: forced order makes no difference with the feature off")

	# 3. Thin layers 2 mm apart at 2 m (the hair case), 128 and 512 slices, with time and memory.
	look(true, 2.0)
	var thin := thin_layers(0.002)
	set_layers(thin)
	set_feature(false)
	await frames(30)
	var off_time: float = await gpu_milliseconds()
	var off_memory := video_megabytes()
	var off_image: Image = await capture("thin_oit_off.png")
	var thin_points := marked(thin, 0.001)
	print("OIT_CHECK thin oit_off marked=%d worst=%.1f/255 gpu=%.3f ms video_memory=%.1f MiB" % [thin_points.size(), worst_error(off_image, thin_points)[0], off_time, off_memory])
	for slice_count in [128, 512]:
		set_feature(true, slice_count)
		await frames(30)
		var on_time: float = await gpu_milliseconds()
		var on_memory := video_memory_megabytes_after()
		var image: Image = await capture("thin_oit_on_%d.png" % slice_count)
		var result := worst_error(image, thin_points)
		print("OIT_CHECK thin oit_on slices=%d marked=%d worst=%.1f/255 over_tolerance=%d gpu=%.3f ms (+%.3f) video_memory=%.1f MiB (+%.1f)" % [slice_count, thin_points.size(), result[0], result[1], on_time, on_time - off_time, on_memory, on_memory - off_memory])
		if slice_count == 512 and result[0] > TOLERANCE_ON:
			failures.append("thin layers: 512 slices miss the reference")
	# The hair cards again for time, where layers cross and cover most of the picture.
	look(true, 3.0)
	set_layers(hair_cards())
	for setting in [[false, 128], [true, 128], [true, 512]]:
		set_feature(setting[0], setting[1])
		await frames(30)
		var time: float = await gpu_milliseconds()
		print("OIT_CHECK cards_time oit=%s slices=%d gpu=%.3f ms video_memory=%.1f MiB" % [setting[0], setting[1], time, video_megabytes()])

	for f in failures:
		print("OIT_CHECK problem: ", f)
	print("OIT_CHECK_PASS" if failures.is_empty() else "OIT_CHECK_FAIL")
	quit(0 if failures.is_empty() else 1)


func video_memory_megabytes_after() -> float:
	return video_megabytes()
