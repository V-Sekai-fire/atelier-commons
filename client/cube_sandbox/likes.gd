# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## Builds and the Likes given to them, as this client keeps them while no authority does. A Like is give-only and
## positive-only (layers/vsekaiCommons/design/build_and_party.md, The Like): there is nothing here to take one
## back with or to give one against. A person gives a build one Like, once. Only a confirmed placement is a build;
## a pending one cannot be Liked. Everything here is local to the client that holds it, and the screen says so.

const Featuring := preload("featuring.gd")
const EntityPacket := preload("entity_packet.gd")

enum Outcome { GIVEN, ALREADY_GIVEN, NOT_A_BUILD }

## The rows, in the shapes featuring.gd reads. A build's key is "zone:gid@commit counter": the cube and the
## authority's commit counter on it when the placement was confirmed.
var builds: Array = []
var likes: Array = []
var featured: Array = []
## cube key -> the key of the build standing on that cube now.
var _standing := {}
var _counts := {}
var _given := {}
var _by_key := {}
var _featured_period := -1


## Records a confirmed placement (cube_sandbox.gd placements) as a build, committed in p_period.
func add_build(p_placement: Dictionary, p_period: int) -> String:
	var cube_key := "%d:%d" % [p_placement.zone, p_placement.gid]
	var key := "%s@%d" % [cube_key, p_placement.commit_counter]
	var build := {
		key = key, circle = p_placement.circle, creator_name = p_placement.creator_name, committed_period = p_period,
		commit_counter = p_placement.commit_counter,
	}
	builds.append(build)
	_by_key[key] = build
	_standing[cube_key] = key
	return key


## The build standing on a cube, or "": none, or the cube has been taken up since.
func build_on(p_cube_key: String) -> String:
	return _standing.get(p_cube_key, "")


## The cube is held, as of the authority's commit counter p_commit_counter on it: if that is after the build's, what
## was placed no longer stands there. Its Likes stay.
func taken_up(p_cube_key: String, p_commit_counter: int) -> void:
	var key: String = _standing.get(p_cube_key, "")
	if not key.is_empty() and EntityPacket.unsigned_less(_by_key[key].commit_counter, p_commit_counter):
		_standing.erase(p_cube_key)


func give(p_cube_key: String, p_giver: int, p_period: int) -> Outcome:
	var key := build_on(p_cube_key)
	if key.is_empty():
		return Outcome.NOT_A_BUILD
	if _given.has("%s|%d" % [key, p_giver]):
		return Outcome.ALREADY_GIVEN
	_given["%s|%d" % [key, p_giver]] = true
	_counts[key] = count(key) + 1
	likes.append({ build = key, giver = p_giver, period = p_period })
	return Outcome.GIVEN


func count(p_build_key: String) -> int:
	return _counts.get(p_build_key, 0)


## What is shown on a build: who made it and its Likes, never an account.
func caption(p_build_key: String) -> String:
	var build: Dictionary = _by_key[p_build_key]
	var made_by := "%s / %s" % [build.circle, build.creator_name] if not String(build.circle).is_empty() else ""
	var counted := "%d %s (local)" % [count(p_build_key), "Like" if count(p_build_key) == 1 else "Likes"]
	return counted if made_by.is_empty() else "%s\n%s" % [made_by, counted]


## What the party features in p_period, by featuring.gd over these rows, each period seeing what the ones before
## it featured here: the captions' first lines with their Likes, in slot order.
func featured_lines(p_seed: int, p_period: int) -> PackedStringArray:
	if p_period != _featured_period:
		_featured_period = p_period
		for key in Featuring.select(p_seed, p_period, builds, likes, featured):
			featured.append({ period = p_period, build = key })
	var lines := PackedStringArray()
	for entry: Dictionary in featured:
		if entry.period == p_period:
			lines.append(caption(entry.build).replace("\n", ", "))
	return lines


## The keys featured in p_period, in slot order, once featured_lines has been asked for it.
func featured_keys(p_period: int) -> Array[String]:
	var keys: Array[String] = []
	for entry: Dictionary in featured:
		if entry.period == p_period:
			keys.append(entry.build)
	return keys
