# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends Node3D
## The other people the authority sends, each drawn as a body: a VRM whose head and hands are where the packets put
## them (player_feed.gd), with the arms solved and the springs stepped here (avatar.gd). Which avatar a person wears is
## not on the wire yet, so every peer wears the one this client is given. A peer with no avatar file, or whose head
## is not tracked, is a marker at each tracked part.

const Avatar := preload("avatar.gd")
const PlayerFeed := preload("player_feed.gd")
const Packets := preload("player_packets.gd")
const MARKER_SIZE_METRES := 0.18
const MARKED_PARTS := 3


class Part extends RefCounted:
	var pose := Transform3D.IDENTITY
	var valid := false


class Body extends Node3D:
	var player := 0
	var avatar: Node3D
	## The head, the left hand and the right hand as last drawn.
	var parts: Array[Part] = [Part.new(), Part.new(), Part.new()]
	var markers: Array[MeshInstance3D] = []


## The .vrm every peer wears, or "none".
var avatar_path := "none"
## player -> Body
var bodies := {}
## A control: a player that is not drawn.
var left_out := 0
var _marker_mesh := BoxMesh.new()


func _init() -> void:
	name = "Peers"
	_marker_mesh.size = Vector3.ONE * MARKER_SIZE_METRES


## Draws everybody in p_feed but p_self at p_now_usec, and takes away whoever has gone.
func draw(p_feed: RefCounted, p_self: int, p_now_usec: int) -> void:
	var people: RefCounted = p_feed.players
	for player: int in bodies.keys():
		if not people.players.has(player) or player == p_self:
			(bodies[player] as Node).queue_free()
			bodies.erase(player)
	for player: int in people.players:
		if player == p_self or player == left_out:
			continue
		if not bodies.has(player):
			bodies[player] = _new_body(player)
		var body: Body = bodies[player]
		for index in MARKED_PARTS:
			var pose: Variant = people.drawn(p_feed, player, index + 1, p_now_usec)
			body.parts[index].valid = pose != null
			if pose != null:
				body.parts[index].pose = pose
		var root: Variant = people.drawn(p_feed, player, PlayerFeed.ROOT, p_now_usec)
		var worn := body.avatar != null and body.parts[0].valid
		if body.avatar != null:
			body.avatar.visible = worn
		if worn:
			body.avatar.follow(body.parts, (root as Transform3D).origin.y if root != null else 0.0)
		for index in MARKED_PARTS:
			body.markers[index].visible = body.parts[index].valid and not worn
			body.markers[index].transform = body.parts[index].pose


func _new_body(p_player: int) -> Body:
	var body := Body.new()
	body.name = "Peer_%d" % p_player
	body.player = p_player
	add_child(body)
	for index in MARKED_PARTS:
		var marker := MeshInstance3D.new()
		marker.mesh = _marker_mesh
		marker.visible = false
		body.add_child(marker)
		body.markers.append(marker)
	if avatar_path != "none":
		var avatar := Avatar.new()
		body.add_child(avatar)
		if avatar.setup(avatar_path, Avatar.HEAD_WHOLE):
			# A peer's hand is drawn where it is, so that it meets what it touches: it is not carried over to the
			# length of the avatar's own arm.
			avatar.calibrate_arms = false
			body.avatar = avatar
		else:
			avatar.queue_free()
	return body
