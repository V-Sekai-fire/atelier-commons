# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends Node3D
## The other people the authority sends, each drawn as a body: a VRM whose head and hands are where the packets put
## them (player_feed.gd), with the arms solved and the springs stepped here (avatar.gd), its feet on the floor
## (foot_planting.gd) and a name over it (nameplate.gd). Which avatar a person wears is not on the wire yet, so every
## peer wears the one this client is given; neither is a name. A peer with no avatar file, or whose head was never
## tracked, is a marker at each tracked part.
##
## A part that loses tracking stays with the body: the head as high as it was over the root, a hand going down to the
## person's side. A person who comes fades in, and one who has left fades out where they stood.

const Avatar := preload("avatar.gd")
const Nameplate := preload("nameplate.gd")
const PlayerFeed := preload("player_feed.gd")
const Packets := preload("player_packets.gd")
const MARKER_SIZE_METRES := 0.18
const MARKED_PARTS := 3
## Where a hand hangs, from the head, over the head's height from the floor: the left one, turned as the head faces.
const HAND_AT_SIDE := Vector3(-0.15, -0.52, -0.03)
const HAND_DOWN_SECONDS := 0.6
const STANDING_HEAD_METRES := 1.5
const HAND_BACK_SECONDS := 0.2
const COMES_SECONDS := 0.3
## Avatars made before anybody comes, and kept when somebody leaves: making one takes many frames.
const SPARE_AVATARS := 4
const LEAVES_SECONDS := 0.3


class Part extends RefCounted:
	var pose := Transform3D.IDENTITY
	var valid := false


class Body extends Node3D:
	var player := 0
	var avatar: Node3D
	var nameplate: Label3D
	## Where the person stands, as drawn.
	var root_place := Vector3.ZERO
	## The head, the left hand and the right hand as the packets have them now.
	var parts: Array[Part] = [Part.new(), Part.new(), Part.new()]
	## The same as they are drawn: a lost one stays with the body.
	var shown: Array[Part] = [Part.new(), Part.new(), Part.new()]
	var markers: Array[MeshInstance3D] = []
	var share := 0.0 # how much of the person is faded in
	var _head_over_root := Transform3D.IDENTITY
	var _head_seen := false
	## For each hand: where it was about the body when it was lost or found, and how long ago that was.
	var _hand_from: Array[Transform3D] = [Transform3D.IDENTITY, Transform3D.IDENTITY]
	var _hand_seconds: Array[float] = [HAND_DOWN_SECONDS, HAND_DOWN_SECONDS]
	var _hand_was_tracked: Array[bool] = [false, false]
	var _meshes: Array = []

	func foot_places() -> Array:
		return [] if avatar == null or avatar.legs == null else avatar.legs.feet.map(func(p_foot: Variant) -> Vector3: return p_foot.place)

	func is_coming_back(p_arm: int) -> bool:
		return _hand_was_tracked[p_arm] and _hand_seconds[p_arm] < HAND_BACK_SECONDS

	## The place of the body that its hands are kept about: under the head's own place, turned as it faces.
	func _about() -> Transform3D:
		return Transform3D(Basis(Vector3.UP, shown[0].pose.basis.get_euler().y), shown[0].pose.origin)

	func settle(p_delta: float) -> void:
		if parts[0].valid:
			shown[0].pose = parts[0].pose
			_head_over_root = Transform3D(parts[0].pose.basis, parts[0].pose.origin - root_place)
			_head_seen = true
		else:
			shown[0].pose = Transform3D(_head_over_root.basis, _head_over_root.origin + root_place)
		shown[0].valid = _head_seen
		if not _head_seen:
			return
		var about := _about()
		var height := maxf(shown[0].pose.origin.y - root_place.y, 0.3)
		for arm in 2:
			var tracked := parts[arm + 1].valid
			if tracked != _hand_was_tracked[arm]:
				_hand_was_tracked[arm] = tracked
				_hand_seconds[arm] = 0.0 if shown[arm + 1].valid else HAND_DOWN_SECONDS
			_hand_seconds[arm] += p_delta
			var side := Vector3(-1.0 if arm == 1 else 1.0, 1.0, 1.0)
			var down := Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), HAND_AT_SIDE * side * height)
			var toward := parts[arm + 1].pose if tracked else about * down
			var along := smoothstep(0.0, 1.0, _hand_seconds[arm] / (HAND_BACK_SECONDS if tracked else HAND_DOWN_SECONDS))
			if along >= 1.0 or not shown[arm + 1].valid:
				shown[arm + 1].pose = toward
			else:
				if _hand_seconds[arm] <= p_delta:
					_hand_from[arm] = _last_about.affine_inverse() * shown[arm + 1].pose
				shown[arm + 1].pose = (about * _hand_from[arm]).orthonormalized().interpolate_with(toward.orthonormalized(), along)
			shown[arm + 1].valid = true
		_last_about = about

	var _last_about := Transform3D.IDENTITY

	func fade(p_share: float) -> void:
		share = clampf(p_share, 0.0, 1.0)
		if avatar == null:
			return
		if _meshes.is_empty():
			_meshes = avatar.find_children("*", "GeometryInstance3D", true, false)
		for mesh: GeometryInstance3D in _meshes:
			mesh.transparency = 1.0 - share


## The .vrm every peer wears, or "none".
var avatar_path := "none"
## player -> Body
var bodies := {}
## Those who have left and are still fading.
var leaving: Array[Body] = []
## A control: a player that is not drawn.
var left_out := 0
var _spare: Array[Node3D] = []
var _marker_mesh := BoxMesh.new()


func _init() -> void:
	name = "Peers"
	_marker_mesh.size = Vector3.ONE * MARKER_SIZE_METRES


## What is shown for a player's name. The wire carries none, so it is a guest with a short number, the same for
## everybody who sees them. The number is drawn from the player's and is not the player's: an id is nobody's to read.
static func name_of(p_player: int) -> String:
	return "Guest %d" % (100 + ((p_player * 2654435761) & 0xffffffff) / 65536 % 900)


## Reads the avatar's file, and makes the first few bodies, before anybody comes.
func prepare() -> void:
	if avatar_path == "none":
		return
	Avatar.keep_model(avatar_path)
	while _spare.size() < SPARE_AVATARS:
		var avatar := _new_avatar()
		if avatar == null:
			return
		_spare.append(avatar)


func _new_avatar() -> Node3D:
	var avatar := Avatar.new()
	add_child(avatar)
	if not avatar.setup(avatar_path, Avatar.HEAD_WHOLE, true):
		avatar.queue_free()
		return null
	# A peer's hand is drawn where it is, so that it meets what it touches: it is not carried over to the length of the
	# avatar's own arm.
	avatar.calibrate_arms = false
	# Stood up once, so that what is made at first sight of a person is made already.
	var standing: Array[Part] = [Part.new(), Part.new(), Part.new()]
	for index in MARKED_PARTS:
		standing[index].valid = true
		standing[index].pose.origin = [Vector3(0.0, 1.5, 0.0), Vector3(-0.3, 0.9, 0.0), Vector3(0.3, 0.9, 0.0)][index]
	avatar.follow(standing, 0.0, 0.0)
	avatar.renew()
	_set_drawn(avatar, false)
	return avatar


## An avatar nobody wears is not posed either.
static func _set_drawn(p_avatar: Node3D, p_drawn: bool) -> void:
	p_avatar.visible = p_drawn
	p_avatar.process_mode = Node.PROCESS_MODE_INHERIT if p_drawn else Node.PROCESS_MODE_DISABLED


func _put_away(p_body: Body) -> void:
	if p_body.avatar != null:
		p_body.fade(1.0)
		_set_drawn(p_body.avatar, false)
		p_body.avatar.renew()
		_spare.append(p_body.avatar)
		p_body.avatar = null
	p_body.queue_free()


## Draws everybody in p_feed but p_self at p_now_usec, as p_viewer sees them.
func draw(p_feed: RefCounted, p_self: int, p_now_usec: int, p_viewer: Camera3D = null, p_delta := 0.0) -> void:
	var people: RefCounted = p_feed.players
	var eyes := p_viewer.global_position if p_viewer != null and p_viewer.is_inside_tree() else Vector3.ZERO
	for player: int in bodies.keys():
		if not people.players.has(player) or player == p_self:
			leaving.append(bodies[player])
			bodies.erase(player)
	for body: Body in leaving.duplicate():
		body.fade(body.share - p_delta / LEAVES_SECONDS)
		body.nameplate.place(body.shown[0].pose.origin, eyes, body.share)
		if body.share <= 0.0 or p_delta <= 0.0:
			leaving.erase(body)
			_put_away(body)
	for player: int in people.players:
		if player == p_self or player == left_out:
			continue
		var root: Variant = people.drawn(p_feed, player, PlayerFeed.ROOT, p_now_usec)
		if root == null:
			continue
		if not bodies.has(player):
			bodies[player] = _returned(player)
		var body: Body = bodies[player]
		body.root_place = (root as Transform3D).origin
		for index in MARKED_PARTS:
			var pose: Variant = people.drawn(p_feed, player, index + 1, p_now_usec)
			body.parts[index].valid = pose != null
			if pose != null:
				body.parts[index].pose = pose
		body.settle(p_delta)
		var worn := body.avatar != null and body.shown[0].valid
		if body.avatar != null:
			if worn != body.avatar.visible:
				_set_drawn(body.avatar, worn)
		if worn:
			body.avatar.viewer_metres = eyes.distance_to(body.shown[0].pose.origin)
			body.avatar.follow(body.shown, body.root_place.y, p_delta)
		var share := minf(1.0 if p_delta <= 0.0 else body.share + p_delta / COMES_SECONDS, people.presence(player))
		if body.share != share:
			body.fade(share)
		for index in MARKED_PARTS:
			body.markers[index].visible = body.parts[index].valid and not worn
			body.markers[index].transform = body.parts[index].pose
		# Of somebody at a flat screen there is no part to draw, and still a name where they stand.
		body.nameplate.place(body.shown[0].pose.origin if body.shown[0].valid else body.root_place + Vector3.UP * STANDING_HEAD_METRES, eyes, body.share)


## Somebody who comes back while they still fade out is that body, and nobody is drawn twice.
func _returned(p_player: int) -> Body:
	for body: Body in leaving:
		if body.player == p_player:
			leaving.erase(body)
			return body
	return _new_body(p_player)


func _new_body(p_player: int) -> Body:
	var body := Body.new()
	body.name = "Peer_%d" % p_player
	body.player = p_player
	add_child(body)
	body.nameplate = Nameplate.new()
	body.nameplate.text = name_of(p_player)
	body.add_child(body.nameplate)
	for index in MARKED_PARTS:
		var marker := MeshInstance3D.new()
		marker.mesh = _marker_mesh
		marker.visible = false
		body.add_child(marker)
		body.markers.append(marker)
	if avatar_path != "none":
		var avatar: Node3D = _new_avatar() if _spare.is_empty() else _spare.pop_back()
		if avatar != null:
			body.avatar = avatar
	return body
