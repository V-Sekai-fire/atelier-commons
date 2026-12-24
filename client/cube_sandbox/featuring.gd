# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## What the party features in a period: a function of the committed rows and the seed, and of nothing else
## (layers/vsekaiCommons/design/party.md, What the party features). Proposed there, not decided; every number is
## provisional. No authority selects anything yet: this is the client's reading of the rule, and
## layers/vsekaiCommons/design/featured_vectors.json, outside this project, is what another program has to agree with.
##
## The rows: builds {key, circle, committed_period}; Likes {build, period}; what was featured before {period,
## build}. For period p:
##   eligible     a build committed by p that was not featured in the SIT_OUT_PERIODS before p
##   recent       a build's Likes given in the WINDOW_PERIODS up to and including p
##   tier         of a circle: 0, 1 or 2 by the Likes all its builds have received up to p, against TIER_LIKES
##   draws        draw(seed ^ FEATURE_STREAM, p * 16 + n) for the n-th draw of the period, n from 0
##                (party_schedule.gd); candidates in the order of their keys; a weighted draw takes
##                draw % (the sum of the weights) and walks the candidates
##   slot 1       kept for work never featured: one build, each weighing 1, among the eligible ones never
##                featured and committed inside the window. With none, the slot is drawn like the others.
##   the others   the tiers take turns, starting with tier p % 3, a tier that already holds a slot waiting until
##                every other tier that can fill one has as many; a turn draws one build of that tier, weighing
##                1 + its recent Likes, among the eligible ones whose circle holds no slot this period. A tier
##                with none passes its turn. It ends at SLOTS, or when no tier can fill a turn.
## A circle is what "owner" and "creator" mean in the rule: one circle, one slot in a period.

const PartySchedule := preload("party_schedule.gd")

const SLOTS := 4
const WINDOW_PERIODS := 60
const SIT_OUT_PERIODS := 4
const TIERS := 3
## A circle with fewer Likes than the first is in tier 0, fewer than the second in tier 1, else in tier 2.
const TIER_LIKES: Array[int] = [10, 100]
const FEATURE_STREAM := 0x6665617475726564

## The rules, each of which a check takes away to see that it is caught.
const RESERVED_SLOT := 1
const SIT_OUT := 2
const CIRCLE_LIMIT := 4
const BY_TIER := 8
const WEIGHT_BY_LIKES := 16
const ALL_RULES := 31
## Not a rule with one taken away but the thing the rule replaces: the most recent Likes, in order.
const STRICT_TOP := 32


static func tier_of_likes(p_likes: int) -> int:
	var tier := 0
	for threshold in TIER_LIKES:
		if p_likes >= threshold:
			tier += 1
	return tier


## The keys of the builds featured in p_period, in slot order.
static func select(p_seed: int, p_period: int, p_builds: Array, p_likes: Array, p_featured: Array, p_rules := ALL_RULES) -> Array[String]:
	var recent := {}
	var circle_likes := {}
	var circle_of := {}
	for build: Dictionary in p_builds:
		circle_of[build.key] = build.circle
	for like: Dictionary in p_likes:
		if int(like.period) > p_period or not circle_of.has(like.build):
			continue
		circle_likes[circle_of[like.build]] = int(circle_likes.get(circle_of[like.build], 0)) + 1
		if int(like.period) > p_period - WINDOW_PERIODS:
			recent[like.build] = int(recent.get(like.build, 0)) + 1
	var ever := {}
	var sitting_out := {}
	for entry: Dictionary in p_featured:
		if int(entry.period) >= p_period:
			continue
		ever[entry.build] = true
		if int(entry.period) >= p_period - SIT_OUT_PERIODS:
			sitting_out[entry.build] = true
	var eligible: Array[Dictionary] = []
	for build: Dictionary in p_builds:
		if int(build.committed_period) <= p_period and not ((p_rules & SIT_OUT) and sitting_out.has(build.key)):
			eligible.append(build)
	eligible.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a.key) < String(b.key))

	var chosen: Array[String] = []
	if p_rules & STRICT_TOP:
		eligible.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var likes_a := int(recent.get(a.key, 0))
			var likes_b := int(recent.get(b.key, 0))
			return likes_a > likes_b or (likes_a == likes_b and String(a.key) < String(b.key)))
		for build in eligible:
			if chosen.size() < SLOTS:
				chosen.append(build.key)
		return chosen

	var stream := p_seed ^ FEATURE_STREAM
	# In a dictionary because a lambda takes a copy of a number.
	var count := { draws = 0 }
	var circles_used := {}
	var held_by_tier: Array[int] = [0, 0, 0]
	var tier_of := func(p_build: Dictionary) -> int:
		return tier_of_likes(int(circle_likes.get(p_build.circle, 0))) if p_rules & BY_TIER else 0
	var take := func(p_candidates: Array[Dictionary], p_weighted: bool) -> void:
		var total := 0
		for build in p_candidates:
			total += 1 + int(recent.get(build.key, 0)) if p_weighted else 1
		var at := PartySchedule.draw(stream, p_period * 16 + int(count.draws)) % total
		count.draws += 1
		for build in p_candidates:
			at -= 1 + int(recent.get(build.key, 0)) if p_weighted else 1
			if at < 0:
				chosen.append(build.key)
				circles_used[build.circle] = true
				held_by_tier[tier_of.call(build)] += 1
				return

	if p_rules & RESERVED_SLOT:
		var fresh: Array[Dictionary] = []
		for build in eligible:
			if not ever.has(build.key) and int(build.committed_period) > p_period - WINDOW_PERIODS:
				fresh.append(build)
		if not fresh.is_empty():
			take.call(fresh, false)

	while chosen.size() < SLOTS:
		# The tiers that can fill a turn, and of them the one holding fewest, the first in this period's order.
		var best_tier := -1
		var best_candidates: Array[Dictionary] = []
		for turn in TIERS:
			var tier := (p_period + turn) % TIERS
			var candidates: Array[Dictionary] = []
			for build in eligible:
				if tier_of.call(build) == tier and not chosen.has(build.key) \
						and not ((p_rules & CIRCLE_LIMIT) and circles_used.has(build.circle)):
					candidates.append(build)
			if not candidates.is_empty() and (best_tier < 0 or held_by_tier[tier] < held_by_tier[best_tier]):
				best_tier = tier
				best_candidates = candidates
		if best_tier < 0:
			break
		take.call(best_candidates, (p_rules & WEIGHT_BY_LIKES) != 0)
	return chosen


## Every period from p_from to p_to in turn, each seeing what the ones before it featured: [{period, build}].
static func run(p_seed: int, p_from: int, p_to: int, p_builds: Array, p_likes: Array, p_rules := ALL_RULES) -> Array:
	var featured: Array = []
	for period in range(p_from, p_to + 1):
		for key in select(p_seed, period, p_builds, p_likes, featured, p_rules):
			featured.append({ period = period, build = key })
	return featured
