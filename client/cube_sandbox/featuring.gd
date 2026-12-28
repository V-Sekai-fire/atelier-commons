# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## Where the party goes: a function of the committed rows and the seed, and of nothing else
## (layers/vsekaiCommons/design/party.md, Where the party goes). The rule is stated at the head of
## gates/scripts/featured_vectors.py. That program, the authority's featuring.h and this one agree on the cases in
## layers/vsekaiCommons/design/featured_vectors.json. Every number is a first guess, and no authority runs it yet.
##
## The rows: builds {key, circle, committed_period}; stays {build, person, circle, period, activity, invited}, one
## for each stay when it ends, its activity in eighths of a minute; hosted {period, build}, oldest first.

const PartySchedule := preload("party_schedule.gd")

const NUMBERS := {
	ONE = 1024, ACTIVITY_HALF = 80, HEAT_HALF = 60, INSIDER = 8, LIFT = 2048, KNOWN = 4, NEW_HALF = 1440,
	WORN_HALF = 240, REST = 30, HOLD = 8, GRACE = 32, GRACE_HALF = 10,
}
const ONE: int = NUMBERS.ONE
const STREAM := 0x6665617475726564
## Parts of the rule that a check takes away, to see that the cases catch it.
const PLANTED: Array[StringName] = [
	&"no_fading", &"no_saturation", &"returns_in_full", &"circle_in_full", &"invited_in_full", &"no_lift", &"no_wear",
	&"circle_not_worn", &"no_grace",
]


static func fade(p_age: int, p_half: int) -> int:
	if p_age / p_half >= 20:
		return 0
	var base := ONE >> (p_age / p_half)
	return base - base * (p_age % p_half) / (2 * p_half)


static func score(p_build: Dictionary, p_period: int, p_stays: Array, p_circle_of: Dictionary, p_hosted: Array, p_planted := &"") -> int:
	var worths_by_person := {}
	for stay: Dictionary in p_stays:
		if stay.build != p_build.key or int(stay.period) > p_period:
			continue
		var activity := int(stay.activity)
		var worth: int = ONE * activity / (NUMBERS.ACTIVITY_HALF + (0 if p_planted == &"no_saturation" else activity))
		if p_planted != &"no_fading":
			worth = worth * fade(p_period - int(stay.period), NUMBERS.HEAT_HALF) / ONE
		if (stay.circle == p_build.circle and p_planted != &"circle_in_full") or (stay.invited and p_planted != &"invited_in_full"):
			worth /= NUMBERS.INSIDER
		worths_by_person.get_or_add(stay.person, []).append(worth)
	var heat := 0
	for worths: Array in worths_by_person.values():
		worths.sort()
		worths.reverse()
		for turn in worths.size():
			heat += int(worths[turn]) if p_planted == &"returns_in_full" else int(worths[turn]) >> mini(turn, 40)
	var lift := 0
	if p_planted != &"no_lift":
		lift = (NUMBERS.LIFT * NUMBERS.KNOWN * maxi(fade(p_period - int(p_build.committed_period), NUMBERS.NEW_HALF), ONE / 8)
				/ ((NUMBERS.KNOWN + worths_by_person.size()) * ONE))
	var rest: int = NUMBERS.REST * ONE
	return 1 + (heat + lift) * rest / (rest + _worn(p_build, p_period, p_circle_of, p_hosted, p_planted))


static func _worn(p_build: Dictionary, p_period: int, p_circle_of: Dictionary, p_hosted: Array, p_planted: StringName) -> int:
	if p_planted == &"no_wear":
		return 0
	var total := 0
	for index in p_hosted.size():
		var start := int(p_hosted[index].period)
		if start >= p_period or p_circle_of.get(p_hosted[index].build) != p_build.circle:
			continue
		var end := int(p_hosted[index + 1].period) if index + 1 < p_hosted.size() else p_period
		var tired := (end - start) * fade(p_period - end, NUMBERS.WORN_HALF)
		if p_hosted[index].build != p_build.key:
			tired = 0 if p_planted == &"circle_not_worn" else tired / 2
		total += tired
	return total


## The key of the build that hosts the party in p_period, "" while there is none. p_hosted holds the hostings before
## it; whoever keeps them adds a row when the answer is another build than the last one's.
static func place(p_seed: int, p_period: int, p_builds: Array, p_stays: Array, p_hosted: Array, p_planted := &"") -> String:
	var current := "" if p_hosted.is_empty() else String(p_hosted[-1].build)
	var circle_of := {}
	var host := {}
	var others: Array = []
	for build: Dictionary in p_builds:
		circle_of[build.key] = build.circle
		if build.key == current:
			host = build
		elif int(build.committed_period) <= p_period:
			others.append(build)
	if others.is_empty():
		return current
	others.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a.key) < String(b.key))
	var scores: Array[int] = []
	for build: Dictionary in others:
		scores.append(score(build, p_period, p_stays, circle_of, p_hosted, p_planted))
	var best: int = scores.max()
	if not host.is_empty():
		var hold: int = NUMBERS.HOLD * score(host, p_period, p_stays, circle_of, p_hosted, p_planted)
		if p_planted != &"no_grace":
			hold += NUMBERS.GRACE * best * fade(p_period - int(p_hosted[-1].period), NUMBERS.GRACE_HALF) / ONE
		if PartySchedule.draw(p_seed ^ STREAM, 2 * p_period) % (best + hold) >= best:
			return current
	var sum := 0
	for value in scores:
		sum += value
	var at := PartySchedule.draw(p_seed ^ STREAM, 2 * p_period + 1) % sum
	var index := 0
	while at >= scores[index]:
		at -= scores[index]
		index += 1
	return others[index].key
