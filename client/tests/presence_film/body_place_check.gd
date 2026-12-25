# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Is a person's head drawn over the place that their newest packet gives, at every distance? Plays a tape through the
## client's own code and prints, for each ring of the design, how far the two are apart at most, along the floor. A
## walking person is drawn a little behind their packets, so MOST_METRES is allowed. Headless, in client/:
##   godot --headless --path . --script res://tests/presence_film/body_place_check.gd -- PREFIX VIEWER PERSON

const PresenceTape := preload("presence_tape.gd")
const ReplayedClient := preload("replayed_client.gd")
const EntityPacket := preload("res://cube_sandbox/entity_packet.gd")
const PlayerPackets := preload("res://cube_sandbox/player_packets.gd")
const RINGS: Array = [[52.0, "to 52 m"], [208.0, "to 208 m"], [INF, "beyond"]]
const MOST_METRES := 3.0
const FRAME_USEC := 16667


func _initialize() -> void:
	var arguments := OS.get_cmdline_user_args()
	var tape := PresenceTape.new()
	if arguments.size() != 3 or not tape.load_from(arguments[0]):
		push_error("body_place_check: PREFIX VIEWER PERSON, and a tape with packets")
		quit(1)
		return
	var viewer := int(arguments[1])
	var person := int(arguments[2])
	var packets: Array = tape.packets[tape.session_of(viewer)]
	var client := ReplayedClient.new(viewer)
	var here := Vector3.ZERO
	var there: Variant = null
	var worst := [0.0, 0.0, 0.0]
	var frames := [0, 0, 0]
	var undrawn := [0, 0, 0]
	var next := 0
	for now in range(packets[0][0], packets[-1][0], FRAME_USEC):
		client.begin_frame(FRAME_USEC / 1e6)
		while next < packets.size() and packets[next][0] <= now:
			var bytes: PackedByteArray = tape.bytes_at(packets[next][1])
			var avatar := PlayerPackets.decode_avatar(bytes)
			if not avatar.is_empty():
				var place := Vector3(bytes.decode_s64(4), 0, bytes.decode_s64(20)) / 1e6
				if avatar.player == viewer:
					here = place
				elif avatar.player == person:
					there = place
			client.receive(bytes, packets[next][0])
			next += 1
		client.draw(now, FRAME_USEC / 1e6)
		if there == null:
			continue
		var ring := 0
		while here.distance_to(there) > RINGS[ring][0]:
			ring += 1
		frames[ring] += 1
		var body: Variant = client.peers.bodies.get(person)
		if body == null:
			undrawn[ring] += 1
			continue
		var head: Vector3 = body.shown[0].pose.origin if body.shown[0].valid else body.root_place
		worst[ring] = maxf(worst[ring], Vector2(head.x, head.z).distance_to(Vector2(there.x, there.z)))
	var passed := true
	for ring in RINGS.size():
		var right: bool = worst[ring] <= MOST_METRES and undrawn[ring] <= 60
		passed = passed and right and frames[ring] > 0
		print("%s: %d frames, not drawn in %d, the head at most %.2f m from the packet's place: %s" % [RINGS[ring][1], frames[ring], undrawn[ring], worst[ring], "ok" if right else "WRONG"])
	print("BODY_PLACE_PASS" if passed else "BODY_PLACE_FAIL")
	client.peers.free()
	quit(0 if passed else 1)
