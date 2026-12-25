# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Whether a tape replayed shows whom the live run showed: every frame of every watched client, who is drawn, how new
## what is known of them is, and where each is drawn to the last bit. Then the control: the same replay with one
## packet left out, some times over, each of which must be noticed. In client/:
##   godot --headless --path . --script res://tests/presence_film/replay_check.gd -- --tape=PREFIX [--controls=20]

const PresenceTape := preload("presence_tape.gd")
const ReplayedClient := preload("replayed_client.gd")


func _initialize() -> void:
	var prefix := ""
	var controls := 20
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--tape="):
			prefix = argument.trim_prefix("--tape=")
		elif argument.begins_with("--controls="):
			controls = int(argument.get_slice("=", 1))
	var tape := PresenceTape.new()
	if not tape.load_from(prefix) or not tape.finished or tape.frames.is_empty():
		print("REPLAY_CHECK_FAIL the tape is not whole")
		quit(1)
		return
	var failed := false
	var checked := 0
	var chosen := RandomNumberGenerator.new()
	chosen.seed = 1
	for session: int in tape.frames:
		var player: int = tape.players[session]
		if tape.frames[session].is_empty() or tape.frames[session][0][2] == "?":
			continue # nobody drew it live
		checked += 1
		var frame := _first_difference(tape, session, -1)
		var ticks := {}
		for entry: Array in tape.frames[session]:
			ticks[entry[2]] = true
		print("client %d: %d frames, %d different lists of who is drawn and how new; %s" % [player, tape.frames[session].size(), ticks.size(),
				"the replay is the same in all" if frame < 0 else "the replay DIFFERS from frame %d" % frame])
		failed = failed or frame >= 0
		var of_people: Array = []
		for index: int in tape.packets[session].size():
			var bytes: PackedByteArray = tape.bytes_at(tape.packets[session][index][1])
			if bytes[51] == 1 and bytes.decode_u32(0) != player:
				of_people.append(index)
		if of_people.is_empty():
			print("control: this client was sent nobody, so there is no packet to leave out")
			continue
		var noticed := 0
		var overtaken := 0
		for turn in controls:
			var left_out: int = of_people[chosen.randi() % of_people.size()]
			if _first_difference(tape, session, left_out) >= 0:
				noticed += 1
			elif _is_overtaken(tape, session, left_out):
				overtaken += 1
		print("control: one packet of a person left out, %d times: noticed %d times, and %d times a newer one had come before the client drew" % [controls, noticed, overtaken])
		failed = failed or noticed + overtaken < controls or noticed * 2 < controls
	failed = failed or checked == 0
	print("REPLAY_CHECK_FAIL" if failed else "REPLAY_CHECK_PASS")
	quit(int(failed))


## Whether a newer packet of the same person came before the next frame, so that the one left out was never on the screen.
func _is_overtaken(p_tape: RefCounted, p_session: int, p_left_out: int) -> bool:
	var packets: Array = p_tape.packets[p_session]
	var left_out: PackedByteArray = p_tape.bytes_at(packets[p_left_out][1])
	var drawn_at := -1
	for frame: Array in p_tape.frames[p_session]:
		if frame[0] >= packets[p_left_out][0]:
			drawn_at = frame[0]
			break
	for index in packets.size():
		var bytes: PackedByteArray = p_tape.bytes_at(packets[index][1])
		if packets[index][0] <= drawn_at and bytes[51] == 1 and bytes.decode_u32(0) == left_out.decode_u32(0) and bytes.decode_u64(68) > left_out.decode_u64(68):
			return true
	return false


## The first frame of which the replay without packet p_left_out shows something else, or -1.
func _first_difference(p_tape: RefCounted, p_session: int, p_left_out: int) -> int:
	var client := ReplayedClient.new(p_tape.players[p_session])
	root.add_child(client.peers)
	var packets: Array = p_tape.packets[p_session]
	var next := 0
	var found := -1
	for index: int in p_tape.frames[p_session].size():
		var frame: Array = p_tape.frames[p_session][index]
		client.begin_frame(frame[1])
		while next < packets.size() and packets[next][0] <= frame[0]:
			if next != p_left_out:
				client.receive(p_tape.bytes_at(packets[next][1]), packets[next][0])
			next += 1
		client.draw(frame[0], frame[1])
		if client.who() != frame[2] or client.places() != frame[3]:
			found = index
			break
	client.peers.free()
	return found
