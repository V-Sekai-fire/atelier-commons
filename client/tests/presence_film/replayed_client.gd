# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## One client of a tape: the client's own receiving code (cube_feed.gd, player_feed.gd) and drawing code
## (peer_bodies.gd), given what a session was sent, frame by frame. The live run (tape_walkers.gd) and every replay
## go through this one file, so that the two differ in nothing but where the packets come from.

const CubeFeed := preload("res://cube_sandbox/cube_feed.gd")
const PeerBodies := preload("res://cube_sandbox/peer_bodies.gd")

var feed := CubeFeed.new()
var peers := PeerBodies.new()
var player := 0


func _init(p_player: int, p_avatar := "none") -> void:
	player = p_player
	peers.avatar_path = p_avatar


func begin_frame(p_delta: float) -> void:
	feed.buffer.advance(p_delta)
	feed.players.advance(feed, p_delta)


func receive(p_bytes: PackedByteArray, p_at_usec: int) -> void:
	feed.receive_datagram(p_bytes, p_at_usec)


func draw(p_now_usec: int, p_delta: float, p_eyes: Camera3D = null) -> void:
	peers.draw(feed, player, p_now_usec, p_eyes, p_delta)


## Who is drawn, as "player:newest tick" for each, in the order of their numbers.
func who() -> String:
	var drawn := PackedStringArray()
	var players: Array = peers.bodies.keys()
	players.sort()
	for other: int in players:
		drawn.append("%d:%d" % [other, feed.players.players[other].tick if feed.players.players.has(other) else -1])
	return "-" if drawn.is_empty() else ",".join(drawn)


## Where each of them is drawn, to the last bit.
func places() -> int:
	var all: Array = []
	var players: Array = peers.bodies.keys()
	players.sort()
	for other: int in players:
		var body: Node3D = peers.bodies[other]
		all.append(body.root_place)
		for part: RefCounted in body.parts:
			all.append(part.pose if part.valid else null)
	return hash(all)
