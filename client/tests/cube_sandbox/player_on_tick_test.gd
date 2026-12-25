# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## A person who walks about by their own steps, against an authority that steps them out of their MOVEs
## (scripted_timeline.gd), over links made here. No clock runs: a frame is a 144th of a second. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/player_on_tick_test.gd [-- --seconds=120]
## From SETTLED_SECONDS on, WORDS_IN_TIME of the authority's steps know what the person did in that tick, the person's own
## root is never put right by more than CORRECTED_METRES, and the lead is not longer than the link needs. Controls: a lead
## that does not follow the link, and MOVEs that carry no earlier directions.

const PlayerOnTick := preload("res://cube_sandbox/player_on_tick.gd")
const Packets := preload("res://cube_sandbox/player_packets.gd")
const Timeline := preload("res://tests/cube_sandbox/scripted_timeline.gd")
const FRAME_USEC := 6944
const SETTLED_SECONDS := 20.0
const WORDS_IN_TIME := 0.97
const CORRECTED_METRES := 0.3
const EARLY_MOST := 3.5
const ZONE := 7777
const PLAYER := 201
## The authority's count when the person comes.
const BEGINS_AT := 90000


class Person extends Node3D:
	var walk := Vector2.ZERO
	var parts := []


## [name, one way in milliseconds, up to so much more, lost of 1, seconds of an outage each 15 s]
const LINKS: Array = [["the desk", 1.0, 1.0, 0.0, 0.0], ["80 ms there and back", 40.0, 8.0, 0.01, 0.0], ["200 ms and 5 lost in 100", 100.0, 20.0, 0.05, 0.0],
		["an ocean, 700 ms", 350.0, 10.0, 0.01, 0.0], ["silent for half a second", 40.0, 5.0, 0.0, 0.5]]
const CONTROLS: Array = [["control: the lead stays", 100.0, 20.0, 0.05, 0.0], ["control: no earlier ones", 40.0, 8.0, 0.05, 0.0]]

var _seconds := 120.0


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--seconds="):
			_seconds = argument.trim_prefix("--seconds=").to_float()
	var failed := false
	for link: Array in LINKS + CONTROLS:
		var is_control: bool = String(link[0]).begins_with("control")
		var ran := _walk(link)
		failed = failed or ran.problems.is_empty() == is_control
		print("PLAYER_ON_TICK %-26s %s; %s" % [link[0], ran.said, "ok" if ran.problems.is_empty() else ("caught: " if is_control else "") + ", ".join(ran.problems)])
	print("PLAYER_ON_TICK_FAIL" if failed else "PLAYER_ON_TICK_PASS")
	quit(1 if failed else 0)


func _walk(p_link: Array) -> Dictionary:
	var random := RandomNumberGenerator.new()
	random.seed = 7
	var sender := PlayerOnTick.new()
	var person := Person.new()
	var timeline: Timeline = null
	var going: Array = [] # [when, bytes]
	var coming: Array = []
	var world_tick := BEGINS_AT
	var steps := 0
	var known := 0
	var early := 0.0
	var worst := 0.0
	var told := {} # every tick that the authority heard of in time to step it
	var arrives := func(p_now: float) -> float:
		if random.randf() < p_link[3] or (p_link[4] > 0.0 and fposmod(p_now, 15.0) < p_link[4]):
			return -1.0
		return p_now + (p_link[1] + random.randf() * p_link[2]) / 1000.0
	for frame in int(_seconds * 1e6 / FRAME_USEC):
		var usec := frame * FRAME_USEC
		var now := usec / 1e6
		if random.randi() % 100 == 0:
			person.walk = Vector2.from_angle(random.randf() * TAU) * float(random.randi() % 3) / 2.0
		for index in range(coming.size() - 1, -1, -1):
			if coming[index][0] <= now:
				var avatar: Dictionary = Packets.decode_avatar(coming[index][1])
				coming.remove_at(index)
				if avatar.tick <= sender._confirmed_tick:
					continue
				var is_settled: bool = now > SETTLED_SECONDS and sender.up
				var before := sender.shown_root(usec)
				if p_link[0] == CONTROLS[0][0] and sender.up:
					sender.lead._first_heard = true
					sender.lead._newest_input = 0
					sender.lead._owed = 0.0
					avatar.input_tick = avatar.tick
				sender._correction = Vector3.ZERO
				before = sender.shown_root(usec)
				sender.confirm(avatar, usec)
				if is_settled:
					worst = maxf(worst, sender._correction.length())
				if before.distance_to(sender.shown_root(usec)) > 0.001 and is_settled:
					worst = maxf(worst, 9.0) # it jumped
		for bytes in sender.due(usec, ZONE, PLAYER, person, person.position):
			var arrival: float = arrives.call(now)
			if p_link[0] == CONTROLS[1][0]:
				bytes.encode_u8(Packets.MOVE_OFFSET_EARLIER_COUNT, 0)
				for offset in Packets.MOVE_OFFSETS_EARLIER:
					bytes.encode_u32(offset, 0)
			if arrival >= 0.0:
				going.append([arrival, bytes])
		for index in range(going.size() - 1, -1, -1):
			if going[index][0] <= now:
				var move: Dictionary = Packets.decode_move(going[index][1])
				going.remove_at(index)
				if move.is_empty():
					return { said = "", problems = ["a MOVE that is none"] }
				if timeline == null:
					timeline = Timeline.new()
					timeline.begin(world_tick, [0, 0, 0] as Array[int])
				timeline.tell(move)
		while BEGINS_AT + now * Packets.TICK_HZ >= world_tick + 1:
			world_tick += 1
			if timeline == null:
				continue
			timeline.step()
			if now > SETTLED_SECONDS:
				steps += 1
				known += int(timeline._words.has(timeline.now))
				early += timeline.newest - timeline.now
			var arrival: float = arrives.call(now)
			if arrival >= 0.0:
				coming.append([arrival, Packets.encode_avatar({ player = PLAYER, zone = ZONE, position_micrometres = timeline.root, velocity_codes = timeline.velocity,
						hlc = timeline.now, tick = timeline.now, parts = 0, input_tick = timeline.newest })])
	person.free()
	var problems := PackedStringArray()
	var share := float(known) / maxi(steps, 1)
	early /= maxi(steps, 1)
	if share < (WORDS_IN_TIME if p_link[4] == 0.0 else WORDS_IN_TIME - p_link[4] / 15.0 - 0.02):
		problems.append("too few words in time")
	if worst > (CORRECTED_METRES if p_link[4] == 0.0 else 4.0):
		problems.append("put right by %.2f m" % worst)
	if early > EARLY_MOST:
		problems.append("%.1f ticks early" % early)
	return { said = "%.1f%% of %d words in time, %.1f ticks early, put right by %.2f m at most" % [share * 100.0, steps, early, worst], problems = problems }
