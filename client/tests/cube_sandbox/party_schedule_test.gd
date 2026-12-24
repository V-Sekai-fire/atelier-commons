# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The party's seeded schedule (cube_sandbox/party_schedule.gd) against the shared party_vectors.json, which
## another program wrote from the same statement of the rule. No server:
##   godot --headless --path . --script res://tests/cube_sandbox/party_schedule_test.gd
## Every vector must agree to the micrometre; the generator must give splitmix64's published outputs; over many
## periods the point stays inside the bound and each unreflected jump is the jump's length. Planted, each of which
## must disagree with the vectors: another seed's stream, a jump that is not reflected, and a point that ignores
## the point before it.

const PartySchedule := preload("res://cube_sandbox/party_schedule.gd")
const EntityPacket := preload("res://cube_sandbox/entity_packet.gd")
## The one copy of the vectors, which the authority's side reads too. It is outside this project, beside the design
## pages; --vectors=DIR names another directory that holds it (a copy of the project alone has no ../layers).
const VECTORS_FILE := "party_vectors.json"
const VECTORS_DIRECTORY := "../layers/vsekaiCommons/design"


static func _vectors_path() -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--vectors="):
			return argument.trim_prefix("--vectors=").path_join(VECTORS_FILE)
	return ProjectSettings.globalize_path("res://").path_join(VECTORS_DIRECTORY).path_join(VECTORS_FILE)
const VECTORS_FEWEST := 8

enum Rule { HONEST, OTHER_STREAM, NOT_REFLECTED, FORGETS_PREVIOUS }

var _problems := PackedStringArray()


static func _packed(p_pair: Array) -> PackedInt64Array:
	return PackedInt64Array([int(p_pair[0]), int(p_pair[1])])


static func _step(p_rule: Rule, p_seed: int, p_vector: Dictionary) -> PackedInt64Array:
	var previous := _packed(p_vector.previous)
	var period := int(p_vector.period)
	var jump := int(p_vector.jump_micrometres)
	var bound := int(p_vector.bound_micrometres)
	match p_rule:
		Rule.OTHER_STREAM:
			return PartySchedule.step(p_seed ^ 1, period, previous, jump, bound)
		Rule.NOT_REFLECTED:
			if period == 0:
				return PartySchedule.step(p_seed, 0, previous, jump, bound)
			var by := PartySchedule.jump(p_seed, period, jump)
			return PackedInt64Array([previous[0] + by[0], previous[1] + by[1]])
		Rule.FORGETS_PREVIOUS:
			return PartySchedule.step(p_seed, period, PackedInt64Array([0, 0]), jump, bound)
	return PartySchedule.step(p_seed, period, previous, jump, bound)


## How many vectors a rule disagrees with, and how many of those are marked reflected.
func _disagreements(p_rule: Rule, p_vectors: Array) -> Array[int]:
	var wrong := 0
	var wrong_reflected := 0
	for vector: Dictionary in p_vectors:
		# The seed is 64 bits in decimal; to_int() wraps past the sign bit as the generator does.
		var seed_value := _seed(vector.seed)
		if _step(p_rule, seed_value, vector) != _packed(vector.point):
			wrong += 1
			if vector.reflected:
				wrong_reflected += 1
	return [wrong, wrong_reflected]


## An unsigned 64-bit decimal as the int with the same bits.
static func _seed(p_text: String) -> int:
	var value := 0
	for digit in p_text:
		value = value * 10 + int(digit)
	return value


func _initialize() -> void:
	if not FileAccess.file_exists(_vectors_path()):
		print("VECTORS_MISSING %s is not there; name the directory that holds %s with --vectors=DIR" % [_vectors_path(), VECTORS_FILE])
		quit(1)
		return
	var document: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_vectors_path()))
	var vectors: Array = document.vectors
	var reflected := 0
	for vector: Dictionary in vectors:
		if vector.reflected:
			reflected += 1
	if vectors.size() < VECTORS_FEWEST or reflected == 0:
		_problems.append("%d vectors, %d reflected" % [vectors.size(), reflected])

	for published: Dictionary in document.splitmix64:
		for index in published.outputs.size():
			var output := EntityPacket.unsigned_decimal(PartySchedule.splitmix64(_seed(published.seed), index))
			if output != published.outputs[index]:
				_problems.append("splitmix64 output %d from seed %s is %s" % [index, published.seed, output])

	var honest := _disagreements(Rule.HONEST, vectors)
	if honest[0] != 0:
		_problems.append("%d of %d vectors disagree" % [honest[0], vectors.size()])
	var other_stream := _disagreements(Rule.OTHER_STREAM, vectors)
	var not_reflected := _disagreements(Rule.NOT_REFLECTED, vectors)
	var forgets := _disagreements(Rule.FORGETS_PREVIOUS, vectors)
	if other_stream[0] < vectors.size() - 1:
		_problems.append("another seed's stream was not caught (%d of %d disagree)" % [other_stream[0], vectors.size()])
	if not_reflected[0] != reflected or not_reflected[1] != reflected:
		_problems.append("a jump that is not reflected was not caught on exactly the %d reflected vectors (%d)" % [reflected, not_reflected[0]])
	if forgets[0] == 0:
		_problems.append("a point that ignores the point before it was not caught")

	# Many periods with core.json's numbers: inside the bound, and each unreflected jump the jump's length.
	var bound := (PartySchedule.REGION_HALF_METRES - PartySchedule.MARGIN_METRES) * PartySchedule.MICROMETRES_PER_METRE
	var jump := PartySchedule.MAX_JUMP_METRES * PartySchedule.MICROMETRES_PER_METRE
	var worst_length_error := 0.0
	var periods := 0
	for seed_value: int in [0, 5, -3, 20261223]:
		var at := PartySchedule.step(seed_value, 0, PackedInt64Array([0, 0]), jump, bound)
		for period in range(1, 500):
			var by := PartySchedule.jump(seed_value, period, jump)
			worst_length_error = maxf(worst_length_error, absf(Vector2(by[0], by[1]).length() / jump - 1.0))
			at = PartySchedule.step(seed_value, period, at, jump, bound)
			periods += 1
			if absi(at[0]) > bound or absi(at[1]) > bound:
				_problems.append("seed %d period %d is outside the bound" % [seed_value, period])
		if at != PartySchedule.point(seed_value, 499):
			_problems.append("point() disagrees with stepping for seed %d" % seed_value)
	if worst_length_error > 0.001:
		_problems.append("a jump was %.4f of the jump's length off" % worst_length_error)
	if PartySchedule.period_of_tick(1919) != 0 or PartySchedule.period_of_tick(1920) != 1 or PartySchedule.ticks_to_next_move(1919) != 1 \
			or PartySchedule.ticks_to_next_move(1920) != 1920:
		_problems.append("the period of a tick is wrong at the move")

	if _problems.is_empty():
		print("PARTY_SCHEDULE_PASS %d vectors agree, %d of them reflected; %d periods inside the bound, jump length within %.5f; caught: another stream on %d, no reflection on %d, forgetting the point before on %d" % [
				vectors.size(), reflected, periods, worst_length_error, other_stream[0], not_reflected[0], forgets[0]])
	else:
		print("PARTY_SCHEDULE_FAIL %s" % "; ".join(_problems))
	quit(0 if _problems.is_empty() else 1)
