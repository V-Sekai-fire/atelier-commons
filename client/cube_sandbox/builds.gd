# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## The builds this client has seen confirmed, and where the party would go among them, as this client keeps them while
## no authority does. Only a confirmed placement is a build. Everything here is local to the client that holds it, and
## the screen says so. It counts nobody aloud: no heat, no ranking and no total is ever shown.

const Featuring := preload("featuring.gd")
const EntityPacket := preload("entity_packet.gd")

## The rows, in the shapes featuring.gd reads. A build's key is "zone:gid@commit counter": the cube and the
## authority's commit counter on it when the placement was confirmed.
var builds: Array = []
var stays: Array = []
var hosted: Array = []
## cube key -> the key of the build standing on that cube now.
var _standing := {}
var _by_key := {}
var _reviewed_period := -1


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
## was placed no longer stands there.
func taken_up(p_cube_key: String, p_commit_counter: int) -> void:
	var key: String = _standing.get(p_cube_key, "")
	if not key.is_empty() and EntityPacket.unsigned_less(_by_key[key].commit_counter, p_commit_counter):
		_standing.erase(p_cube_key)


## What is shown on a build: who made it, never an account. A build of no circle says nothing.
func caption(p_build_key: String) -> String:
	var build: Dictionary = _by_key[p_build_key]
	return "" if String(build.circle).is_empty() else "%s / %s" % [build.circle, build.creator_name]


## The key of the build the party would be at in p_period, "" while there is none. The periods since the last one asked
## for are reviewed in turn, from the first build on.
func party_build(p_seed: int, p_period: int) -> String:
	if not builds.is_empty():
		_reviewed_period = maxi(_reviewed_period, int(builds[0].committed_period) - 1)
		while _reviewed_period < p_period:
			_reviewed_period += 1
			var key := Featuring.place(p_seed, _reviewed_period, builds, stays, hosted)
			if not key.is_empty() and (hosted.is_empty() or hosted[-1].build != key):
				hosted.append({ period = _reviewed_period, build = key })
	return "" if hosted.is_empty() else String(hosted[-1].build)
