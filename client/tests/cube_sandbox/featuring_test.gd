# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## What the party features (cube_sandbox/featuring.gd), with no server:
##   godot --headless --path . --script res://tests/cube_sandbox/featuring_test.gd
## Against the shared featured_vectors.json, which another program wrote from the same statement of the rule, and
## against the rule's own gates (layers/vsekaiCommons/design/party.md) on a world of many builds in three tiers:
##   the same seed over the same rows features the same builds
##   every period features a build never featured before, while there is one    without the kept slot: some period has none
##   no circle holds two slots, no build returns inside its sit-out             without either rule: it happens
##   every tier with eligible work is featured within TIER_WAIT_MOST periods      on one scale for all: the lowest waits
##   more recent Likes, featured more often, and never every time               Likes ignored: no more often; the strict
##                                                                              top of the list: the leader every time
## Each control on the right must fail its gate.

const Featuring := preload("res://cube_sandbox/featuring.gd")
## The one copy of the vectors, which the authority's side reads too. It is outside this project, beside the design
## pages; --vectors=DIR names another directory that holds it (a copy of the project alone has no ../layers).
const VECTORS_FILE := "featured_vectors.json"
const VECTORS_DIRECTORY := "../layers/vsekaiCommons/design"


static func _vectors_path() -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--vectors="):
			return argument.trim_prefix("--vectors=").path_join(VECTORS_FILE)
	return ProjectSettings.globalize_path("res://").path_join(VECTORS_DIRECTORY).path_join(VECTORS_FILE)
const PERIODS := 240
const TIER_WAIT_MOST := 2
const PLAIN := 200
const LIKED_PERIODS := 60
## The Liked build is featured at least this many times as often as a plain one, and not at every chance it has.
const LIKED_TIMES := 3.0

var _problems := PackedStringArray()


## A world: one great circle with many well-Liked builds, some middle circles, and new work arriving every period
## from circles with no Likes.
static func _world() -> Array:
	var builds: Array = []
	var likes: Array = []
	for index in 8:
		builds.append({ key = "great%02d" % index, circle = "great", committed_period = 0 })
		for like in 40:
			likes.append({ build = "great%02d" % index, period = 0 })
	for index in 12:
		builds.append({ key = "middle%02d" % index, circle = "middle%d" % (index % 6), committed_period = 0 })
		for like in 6:
			likes.append({ build = "middle%02d" % index, period = 0 })
	for period in PERIODS:
		builds.append({ key = "new%03d" % period, circle = "first%03d" % period, committed_period = period })
	return [builds, likes]


## A world for the Likes alone: PLAIN builds of as many circles, alike, and one more with nine Likes; all one tier.
static func _liked_world() -> Array:
	var builds: Array = [{ key = "liked", circle = "liked", committed_period = 0 }]
	var likes: Array = []
	for like in 9:
		likes.append({ build = "liked", period = 0 })
	for index in PLAIN:
		builds.append({ key = "plain%03d" % index, circle = "plain%03d" % index, committed_period = 0 })
	return [builds, likes]


## [how often the Liked build was featured in LIKED_PERIODS, how often a plain one was on average].
static func _liked_counts(p_rules: int) -> Array[float]:
	var world := _liked_world()
	var liked := 0
	var plain := 0
	for entry: Dictionary in Featuring.run(5, 0, LIKED_PERIODS - 1, world[0], world[1], p_rules):
		if entry.build == "liked":
			liked += 1
		else:
			plain += 1
	return [float(liked), float(plain) / PLAIN]


## What a run shows: {fresh_missing, circle_twice, sit_out_broken, tier_wait_most, liked, plain_most, leader_share}.
static func _measure(p_featured: Array, p_builds: Array, p_likes: Array) -> Dictionary:
	var circle_of := {}
	var committed := {}
	for build: Dictionary in p_builds:
		circle_of[build.key] = build.circle
		committed[build.key] = build.committed_period
	var by_period := {}
	for entry: Dictionary in p_featured:
		if not by_period.has(entry.period):
			by_period[entry.period] = []
		by_period[entry.period].append(entry.build)
	var last_featured := {}
	var ever := {}
	var measured := { fresh_missing = 0, circle_twice = 0, sit_out_broken = 0, tier_wait_most = 0, leader_share = 0.0 }
	var tier_last: Array[int] = [-1, -1, -1]
	var counts := {}
	var top_count := 0
	for period in PERIODS:
		var keys: Array = by_period.get(period, [])
		# The circles' Likes so far give their tiers; the rows here are all given at fixed periods.
		var circle_likes := {}
		for like: Dictionary in p_likes:
			if like.period <= period:
				circle_likes[circle_of[like.build]] = int(circle_likes.get(circle_of[like.build], 0)) + 1
		var fresh_here := false
		var circles := {}
		for key: String in keys:
			if not ever.has(key):
				fresh_here = true
			if circles.has(circle_of[key]):
				measured.circle_twice += 1
			circles[circle_of[key]] = true
			if last_featured.has(key) and period - int(last_featured[key]) <= Featuring.SIT_OUT_PERIODS:
				measured.sit_out_broken += 1
			tier_last[Featuring.tier_of_likes(int(circle_likes.get(circle_of[key], 0)))] = period
			counts[key] = int(counts.get(key, 0)) + 1
		# New work arrives every period, so there is always a build never featured.
		if not fresh_here:
			measured.fresh_missing += 1
		for key: String in keys:
			ever[key] = true
			last_featured[key] = period
		# Every tier has eligible work throughout: the great circle's eight builds, the middle twelve, the new ones.
		for tier in Featuring.TIERS:
			measured.tier_wait_most = maxi(measured.tier_wait_most, period - tier_last[tier])
		if keys.has("great00"):
			top_count += 1
	measured.leader_share = float(top_count) / PERIODS
	return measured


func _initialize() -> void:
	if not FileAccess.file_exists(_vectors_path()):
		print("VECTORS_MISSING %s is not there; name the directory that holds %s with --vectors=DIR" % [_vectors_path(), VECTORS_FILE])
		quit(1)
		return
	var document: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_vectors_path()))
	var periods_checked := 0
	for scenario: Dictionary in document.scenarios:
		var seed_value := String(scenario.seed).to_int()
		var featured: Array = []
		for expected: Dictionary in scenario.periods:
			var keys := Featuring.select(seed_value, int(expected.period), scenario.builds, scenario.likes, featured)
			periods_checked += 1
			if Array(keys) != expected.featured:
				_problems.append("%s, period %d: featured %s, the vectors say %s" % [scenario.name, expected.period, keys, expected.featured])
			for key in keys:
				featured.append({ period = int(expected.period), build = key })

	var world := _world()
	var honest_run := Featuring.run(5, 0, PERIODS - 1, world[0], world[1])
	if honest_run != Featuring.run(5, 0, PERIODS - 1, world[0], world[1]) or honest_run == Featuring.run(6, 0, PERIODS - 1, world[0], world[1]):
		_problems.append("the same seed did not feature the same builds, or another seed did")
	var honest := _measure(honest_run, world[0], world[1])
	if honest.fresh_missing > 0:
		_problems.append("%d periods featured nothing new" % honest.fresh_missing)
	if honest.circle_twice > 0 or honest.sit_out_broken > 0:
		_problems.append("a circle held two slots %d times; a build came back inside its sit-out %d times" % [honest.circle_twice, honest.sit_out_broken])
	if honest.tier_wait_most > TIER_WAIT_MOST:
		_problems.append("a tier waited %d periods" % honest.tier_wait_most)
	var liked := _liked_counts(Featuring.ALL_RULES)
	if liked[0] < LIKED_TIMES * liked[1] or liked[0] >= LIKED_PERIODS / (Featuring.SIT_OUT_PERIODS + 1):
		_problems.append("the Liked build was featured %.0f times, a plain one %.2f" % [liked[0], liked[1]])

	var caught := PackedStringArray()
	var no_slot := _measure(Featuring.run(5, 0, PERIODS - 1, world[0], world[1], Featuring.ALL_RULES & ~Featuring.RESERVED_SLOT), world[0], world[1])
	var no_sit_out := _measure(Featuring.run(5, 0, PERIODS - 1, world[0], world[1], Featuring.ALL_RULES & ~Featuring.SIT_OUT), world[0], world[1])
	var no_limit := _measure(Featuring.run(5, 0, PERIODS - 1, world[0], world[1], Featuring.ALL_RULES & ~Featuring.CIRCLE_LIMIT), world[0], world[1])
	var one_scale := _measure(Featuring.run(5, 0, PERIODS - 1, world[0], world[1], Featuring.ALL_RULES & ~Featuring.BY_TIER), world[0], world[1])
	var likes_ignored := _liked_counts(Featuring.ALL_RULES & ~Featuring.WEIGHT_BY_LIKES)
	var strict_top := _measure(Featuring.run(5, 0, PERIODS - 1, world[0], world[1], Featuring.STRICT_TOP), world[0], world[1])
	for control: Array in [
			["without the kept slot, %d periods featured nothing new" % no_slot.fresh_missing, no_slot.fresh_missing > 0],
			["without the sit-out, a build came straight back %d times" % no_sit_out.sit_out_broken, no_sit_out.sit_out_broken > 0],
			["without the circle limit, a circle held two slots %d times" % no_limit.circle_twice, no_limit.circle_twice > 0],
			["on one scale, a tier waited %d periods" % one_scale.tier_wait_most, one_scale.tier_wait_most > TIER_WAIT_MOST],
			["with Likes ignored, the Liked build was featured %.0f times against %.2f" % [likes_ignored[0], likes_ignored[1]], likes_ignored[0] < LIKED_TIMES * likes_ignored[1]],
			["the strict top featured the leader in %.0f%% of periods and nothing new in %d" % [strict_top.leader_share * 100.0, strict_top.fresh_missing], strict_top.leader_share > 0.99 and strict_top.fresh_missing > PERIODS / 2]]:
		if control[1]:
			caught.append(control[0])
		else:
			_problems.append("NOT CAUGHT: %s" % control[0])

	if _problems.is_empty():
		print("FEATURING_PASS %d periods of the vectors agree; over %d periods: something new every period, no circle twice, no early return, a tier waits at most %d, the Liked build %.0f times in %d periods against %.2f for one alike without Likes, the leader in %.0f%% of periods. Caught: %s" % [
				periods_checked, PERIODS, honest.tier_wait_most, liked[0], LIKED_PERIODS, liked[1], honest.leader_share * 100.0, "; ".join(caught)])
	else:
		print("FEATURING_FAIL %s" % "; ".join(_problems))
	quit(0 if _problems.is_empty() else 1)
