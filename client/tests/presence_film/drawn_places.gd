# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Writes where a client draws everybody of a tape, for drawn_apart.py to compare two clients by. The tape has only a
## hash of the live client's places, so the client that recorded it writes one file, after replay_check.gd has passed
## with it, and a newer client the other. In client/:
##   godot --headless --path . --script res://tests/presence_film/drawn_places.gd -- --tape=PREFIX --out=FILE
## A line is: session, frame, player, then root, head, left and right hand, each as x,y,z in metres or "-".

const PresenceTape := preload("presence_tape.gd")
const ReplayedClient := preload("replayed_client.gd")


func _initialize() -> void:
	var prefix := ""
	var out := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--tape="):
			prefix = argument.trim_prefix("--tape=")
		elif argument.begins_with("--out="):
			out = argument.trim_prefix("--out=")
	var tape: RefCounted = PresenceTape.new()
	var file := FileAccess.open(out, FileAccess.WRITE)
	if not tape.load_from(prefix) or not tape.finished or file == null:
		print("DRAWN_PLACES_FAIL the tape is not whole, or nothing can be written")
		quit(1)
		return
	var written := 0
	for session: int in tape.frames:
		if tape.frames[session].is_empty() or tape.frames[session][0][2] == "?":
			continue # nobody drew it live
		written += _write(tape, session, file)
	file.close()
	print("DRAWN_PLACES %d places of people" % written)
	quit(int(written == 0))


func _write(p_tape: RefCounted, p_session: int, p_file: FileAccess) -> int:
	var client := ReplayedClient.new(p_tape.players[p_session])
	root.add_child(client.peers)
	var packets: Array = p_tape.packets[p_session]
	var next := 0
	var written := 0
	for index: int in p_tape.frames[p_session].size():
		var frame: Array = p_tape.frames[p_session][index]
		client.begin_frame(frame[1])
		while next < packets.size() and packets[next][0] <= frame[0]:
			client.receive(p_tape.bytes_at(packets[next][1]), packets[next][0])
			next += 1
		client.draw(frame[0], frame[1])
		var players: Array = client.peers.bodies.keys()
		players.sort()
		for player: int in players:
			var body: Node3D = client.peers.bodies[player]
			var words := PackedStringArray([str(p_session), str(index), str(player), _place(body.root_place)])
			for part: RefCounted in body.parts:
				words.append(_place(part.pose.origin) if part.valid else "-")
			p_file.store_line("\t".join(words))
			written += 1
	client.peers.free()
	return written


static func _place(p_place: Vector3) -> String:
	return "%.6f,%.6f,%.6f" % [p_place.x, p_place.y, p_place.z]
