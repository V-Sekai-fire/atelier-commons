# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends XROrigin3D
## Two eyes as a headset has them and no headset: the engine's multiview, from one transform, through the built-in
## MobileVRInterface. OpenXR is not touched. Everything is drawn once into a target of two layers, one for each eye, at
## the size a headset asks for; the window can be small and off the screen. For tests and measurements only.
## The engine has the shaders for it only with tests/two_eyes.cfg as client/override.cfg, and without --xr-mode.
##
##   var eyes := TwoEyes.new()
##   root.add_child(eyes)
##   if not eyes.start(): ...                  the root viewport is now two eyes
##   eyes.look(place, turn)                    where the head is, and its turn
##   await RenderingServer.frame_post_draw
##   eyes.pictures()                           [left, right], Image; slow
##   eyes.milliseconds()                       the graphics card's time for both, without the lens distortion
## With start(false) one viewport draws the left eye alone, at the same size.

const EYE_PIXELS := Vector2i(2064, 2208)
const EYES_APART_METRES := 0.063
const FIELD_DEGREES := 96.0
const FAR := 2000.0
## The window is so much smaller than the target.
const WINDOW_SHARE := 4

var head := XRCamera3D.new()
var both := true
var _one := Camera3D.new()
var _view: Viewport
var _interface: MobileVRInterface


func _init() -> void:
	name = "TwoEyes"
	add_child(head)
	head.far = FAR


## Turns the viewport this is in to two eyes, or to one. False, with the reason printed, when it cannot be done.
func start(p_both := true) -> bool:
	both = p_both
	# The interface is there in every run; one that has a runtime knows its system.
	var openxr := XRServer.find_interface("OpenXR")
	if openxr != null and (openxr.is_initialized() or not openxr.get_system_info().is_empty() or ProjectSettings.get_setting("xr/openxr/enabled", false)):
		print("two eyes: the engine was started with OpenXR, and this must not be drawn there")
		return false
	if both and not ProjectSettings.get_setting("xr/shaders/enabled", false):
		print("two eyes: no shaders for two eyes; copy tests/two_eyes.cfg to override.cfg")
		return false
	if not both:
		var one := SubViewport.new()
		one.size = EYE_PIXELS
		one.world_3d = get_viewport().find_world_3d()
		one.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(one)
		one.add_child(_one)
		get_viewport().disable_3d = true
		_one.fov = FIELD_DEGREES
		_one.far = FAR
		_begin(one)
		look(global_position, global_basis)
		return true
	get_window().size = Vector2i(EYE_PIXELS.x * 2, EYE_PIXELS.y) / WINDOW_SHARE
	_interface = XRServer.find_interface("Native mobile")
	if _interface == null:
		print("two eyes: this engine has no MobileVRInterface")
		return false
	_interface.oversample = WINDOW_SHARE
	_interface.eye_height = 0.0
	_interface.k1 = 0.0
	_interface.k2 = 0.0
	_interface.iod = EYES_APART_METRES * 100.0
	# A display twice as wide as the eyes are apart has each eye before the middle of its half.
	_interface.display_width = EYES_APART_METRES * 200.0
	_interface.display_to_lens = _interface.display_width * WINDOW_SHARE / 4.0 / (tan(deg_to_rad(FIELD_DEGREES / 2.0)) * EYE_PIXELS.x / EYE_PIXELS.y)
	if not _interface.initialize():
		print("two eyes: the interface does not start")
		return false
	XRServer.primary_interface = _interface
	get_viewport().disable_3d = false
	get_viewport().use_xr = true
	head.current = true
	_begin(get_viewport())
	return true


func _begin(p_view: Viewport) -> void:
	_view = p_view
	_view.msaa_3d = Viewport.MSAA_4X
	RenderingServer.viewport_set_measure_render_time(_view.get_viewport_rid(), true)


func stop() -> void:
	get_viewport().use_xr = false
	if _interface != null:
		_interface.uninitialize()


## Puts the head at p_place. The interface has no sensors here, so the head is where its origin is.
func look(p_place: Vector3, p_turn := Basis.IDENTITY) -> void:
	global_transform = Transform3D(p_turn, p_place)
	if _one.is_inside_tree():
		_one.global_transform = global_transform.translated_local(Vector3.LEFT * EYES_APART_METRES / 2.0)


func head_transform() -> Transform3D:
	return global_transform


## What each eye sees: [Transform3D of the eye, Projection] for the left and the right, or for the one; nothing
## before start.
func eyes(p_near := 0.05, p_far := FAR) -> Array:
	if _view == null:
		return []
	var ratio := EYE_PIXELS.x / float(EYE_PIXELS.y)
	if not both:
		return [[_one.global_transform, Projection.create_perspective(FIELD_DEGREES, ratio, p_near, p_far)]]
	var found: Array = []
	for eye in 2:
		found.append([_interface.get_transform_for_view(eye, global_transform), _interface.get_projection_for_view(eye, ratio, p_near, p_far)])
	return found


## Where a place is in an eye's picture, in pixels, or Vector2.INF when it is behind.
func pixel_of(p_eye: int, p_place: Vector3) -> Vector2:
	var seen: Array = eyes()[p_eye]
	var at := (seen[1] as Projection) * _with_one((seen[0] as Transform3D).affine_inverse() * p_place)
	if at.w <= 0.0:
		return Vector2.INF
	return Vector2(at.x / at.w * 0.5 + 0.5, 0.5 - at.y / at.w * 0.5) * Vector2(EYE_PIXELS)


static func _with_one(p_place: Vector3) -> Vector4:
	return Vector4(p_place.x, p_place.y, p_place.z, 1.0)


## The pictures of the frame that was drawn last, one for each layer of the target. Call it after frame_post_draw.
func pictures() -> Array[Image]:
	var found: Array[Image] = []
	var texture := RenderingServer.texture_get_rd_texture(RenderingServer.viewport_get_texture(_view.get_viewport_rid()))
	var device := RenderingServer.get_rendering_device()
	if not texture.is_valid():
		return found
	var format := device.texture_get_format(texture)
	for layer in format.array_layers:
		var bytes := device.texture_get_data(texture, layer)
		var kind := Image.FORMAT_RGBA8 if bytes.size() == format.width * format.height * 4 else Image.FORMAT_RGBAH
		found.append(Image.create_from_data(format.width, format.height, false, kind, bytes))
	return found


func milliseconds() -> float:
	return RenderingServer.viewport_get_measured_render_time_gpu(_view.get_viewport_rid())
