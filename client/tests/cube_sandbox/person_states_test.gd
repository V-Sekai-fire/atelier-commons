# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The states of somebody else and of their parts (person_states.gd). Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/person_states_test.gd
## Every state is met with every event, the forbidden ones too, and the outcome is held to a list written here by hand.
## Then WALKS random runs of events go through the table, and after each event the state must be what the facts alone
## say: a person is there when the newest word of them is an avatar; a part is drawn by its packets when it is named, one
## has come since, and none of the root's turns is later. In a frame in which all that was sent has come, no part may be
## behind. Controls, each of which must fail: a table in which silence is leaving; one in which a part goes on after the
## root turned; one in which a part of nobody's naming is drawn; states asked for between an avatar and its parts.

const States := preload("res://cube_sandbox/person_states.gd")
const WALKS := 200
const STEPS := 60
## By rows of states in their order; each has the events in their order, "-" for a forbidden one.
const PERSON_EXPECTED := ["PRESENT - LEFT UNKNOWN", "PRESENT PRESENT LEFT PRESENT", "PRESENT LEFT LEFT LEFT"]
const PART_EXPECTED := ["WAITING UNNAMED - - UNNAMED UNNAMED", "WAITING UNNAMED TRACKED BEHIND WAITING WAITING",
		"TRACKED UNNAMED TRACKED TRACKED BEHIND TRACKED", "BEHIND UNNAMED TRACKED BEHIND BEHIND BEHIND"]


func _initialize() -> void:
	var problems := PackedStringArray()
	problems.append_array(_held(States.PERSON, States.Person, States.PersonEvent, PERSON_EXPECTED))
	problems.append_array(_held(States.PART, States.Part, States.PartEvent, PART_EXPECTED))
	problems.append_array(_people(States.PERSON))
	problems.append_array(_parts(States.PART, true))
	var leaves := States.PERSON.duplicate(true)
	leaves[States.Person.PRESENT][States.PersonEvent.SILENCE] = States.Person.LEFT
	var goes_on := States.PART.duplicate(true)
	goes_on[States.Part.TRACKED][States.PartEvent.ROOT_TURNED] = States.Part.TRACKED
	var unnamed := States.PART.duplicate(true)
	unnamed[States.Part.UNNAMED][States.PartEvent.PACKET] = States.Part.TRACKED
	for control: Array in [["silence is leaving", _people(leaves)], ["a part goes on", _parts(goes_on, true)],
			["an unnamed part is drawn", _parts(unnamed, true)], ["asked between two packets", _parts(States.PART, false)]]:
		print("PERSON_STATES control: %-28s %s" % [control[0], "caught: " + control[1][0] if not control[1].is_empty() else "NOT CAUGHT"])
		if control[1].is_empty():
			problems.append("the control '%s' was not caught" % control[0])
	print("PERSON_STATES_PASS" if problems.is_empty() else "PERSON_STATES_FAIL " + "; ".join(problems))
	quit(0 if problems.is_empty() else 1)


static func _held(p_table: Dictionary, p_states: Dictionary, p_events: Dictionary, p_expected: Array) -> PackedStringArray:
	var wrong := PackedStringArray()
	if p_table.size() != p_states.size() or p_expected.size() != p_states.size():
		wrong.append("the table has %d of %d states" % [p_table.size(), p_states.size()])
		return wrong
	for state: String in p_states:
		var row: PackedStringArray = p_expected[p_states[state]].split(" ")
		for event: String in p_events:
			var expected := row[p_events[event]]
			var allowed := States.is_allowed(p_table, p_states[state], p_events[event])
			var after: String = p_states.find_key(States.after(p_table, p_states[state], p_events[event]))
			if allowed != (expected != "-") or after != (state if expected == "-" else expected):
				wrong.append("%s at %s goes to %s, and not %s" % [event, state, after if allowed else "-", expected])
	return wrong


## People who come and leave, whose packets are lost or come late.
static func _people(p_table: Dictionary) -> PackedStringArray:
	var random := RandomNumberGenerator.new()
	for walk in WALKS:
		random.seed = walk
		var state: int = States.Person.UNKNOWN
		var newest := -1
		var is_there := false
		for step in STEPS:
			var tick := random.randi_range(maxi(step - 6, 0), step)
			var word := random.randf() < 0.2
			if random.randf() < 0.4:
				state = States.after(p_table, state, States.PersonEvent.SILENCE)
			elif tick > newest:
				newest = tick
				is_there = not word
				state = States.after(p_table, state, States.PersonEvent.WORD_OF_LEAVING if word else States.PersonEvent.AVATAR)
			elif not word:
				state = States.after(p_table, state, States.PersonEvent.OLD_AVATAR)
			if (state == States.Person.PRESENT) != is_there or (state == States.Person.UNKNOWN) != (newest < 0):
				return ["in run %d, step %d, they are %s" % [walk, step, States.Person.find_key(state)]]
	return []


## A person whose root turns now and then, with a part that is named or not. A turn's avatar and part come together, and
## each frame loses all of it or one of the two or nothing. p_whole_frames: the state is asked for once a frame.
static func _parts(p_table: Dictionary, p_whole_frames: bool) -> PackedStringArray:
	var random := RandomNumberGenerator.new()
	for walk in WALKS:
		random.seed = walk
		var state: int = States.Part.UNNAMED
		var named := false
		var turned := -1
		var part := -1 # the newest packet since it is named
		for tick in STEPS:
			var turns := random.randf() < 0.2
			var avatar_comes := random.randf() < 0.8
			var part_comes := random.randf() < 0.8
			var in_the_packet := random.randf() < 0.9 if turns or tick % 8 == 0 else named
			if avatar_comes:
				state = States.after(p_table, state, States.PartEvent.NAMED if in_the_packet else States.PartEvent.NOT_NAMED)
				named = in_the_packet
				turned = tick if turns else turned
				if not named:
					part = -1
				if not p_whole_frames and part >= 0 and part < turned:
					state = States.after(p_table, state, States.PartEvent.ROOT_TURNED)
					if state == States.Part.BEHIND and part_comes:
						return ["in run %d, tick %d, a part is behind though nothing was lost" % [walk, tick]]
			if part_comes:
				var sent := tick if random.randf() < 0.8 else random.randi_range(0, tick)
				var is_new := sent > part and sent >= turned
				state = States.after(p_table, state, States.PartEvent.PACKET if is_new else States.PartEvent.OLD_PACKET)
				part = maxi(part, sent) if named else -1
			if not avatar_comes and not part_comes:
				state = States.after(p_table, state, States.PartEvent.SILENCE)
			if part >= 0 and part < turned:
				state = States.after(p_table, state, States.PartEvent.ROOT_TURNED)
			var expected: int = States.Part.UNNAMED if not named else States.Part.WAITING if part < 0 \
					else States.Part.TRACKED if part >= turned else States.Part.BEHIND
			if state != expected:
				return ["in run %d, tick %d, a part is %s, and not %s" % [walk, tick, States.Part.find_key(state), States.Part.find_key(expected)]]
	return []
