# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Where the party goes (cube_sandbox/featuring.gd), against the cases another program wrote and the authority's
## header reads too. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/featuring_test.gd -- [--vectors=DIR]
## Required: the numbers are the file's; every scenario's hostings are the file's; builds.gd, asked for a late period
## at once, says what a client that asked every period says. Controls: each part of the rule taken away changes the
## hostings of at least one scenario.

const Featuring := preload("res://cube_sandbox/featuring.gd")
const Builds := preload("res://cube_sandbox/builds.gd")
const VECTORS_DIRECTORY := "../layers/vsekaiCommons/design"
const VECTORS_FILE := "featured_vectors.json"

var _problems := PackedStringArray()


static func _vectors_path() -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--vectors="):
			return argument.trim_prefix("--vectors=").path_join(VECTORS_FILE)
	return ProjectSettings.globalize_path("res://").path_join(VECTORS_DIRECTORY).path_join(VECTORS_FILE)


## The hostings of a scenario as text, so that whole numbers read from JSON compare with those computed here.
static func _hostings(p_scenario: Dictionary, p_planted := &"") -> PackedStringArray:
	var hosted: Array = []
	var said := PackedStringArray()
	for period in int(p_scenario.periods):
		var key := Featuring.place(String(p_scenario.seed).to_int(), period, p_scenario.builds, p_scenario.stays, hosted, p_planted)
		if not key.is_empty() and (hosted.is_empty() or hosted[-1].build != key):
			hosted.append({ period = period, build = key })
			said.append("%d %s" % [period, key])
	return said


static func _expected(p_scenario: Dictionary) -> PackedStringArray:
	var said := PackedStringArray()
	for row: Dictionary in p_scenario.hosted:
		said.append("%d %s" % [int(row.period), row.build])
	return said


func _check_builds() -> void:
	var clients: Array = [Builds.new(), Builds.new()]
	for client: Builds in clients:
		for gid in 3:
			client.add_build({ zone = 1, gid = gid, commit_counter = 5, circle = "circle %d" % gid, creator_name = "maker" }, 40 + gid)
	for period in range(40, 400):
		clients[0].party_build(7, period)
	if clients[1].party_build(7, 399) != clients[0].party_build(7, 399) or clients[0].hosted != clients[1].hosted or clients[0].hosted.size() < 2:
		_problems.append("asked once or every period, builds.gd says two things: %s and %s" % [clients[0].hosted, clients[1].hosted])
	if clients[0].caption(clients[0].build_on("1:2")) != "circle 2 / maker":
		_problems.append("a build's words are \"%s\"" % clients[0].caption(clients[0].build_on("1:2")))
	clients[0].taken_up("1:2", 6)
	if not clients[0].build_on("1:2").is_empty() or clients[0].build_on("1:1").is_empty():
		_problems.append("a cube taken up still has its build, or another lost its own")


func _initialize() -> void:
	if not FileAccess.file_exists(_vectors_path()):
		print("VECTORS_MISSING %s is not there; name the directory that holds %s with --vectors=DIR" % [_vectors_path(), VECTORS_FILE])
		quit(1)
		return
	var document: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_vectors_path()))
	for number: String in document.numbers:
		if int(document.numbers[number]) != Featuring.NUMBERS.get(number):
			_problems.append("%s is %s here and %d in the file" % [number, Featuring.NUMBERS.get(number), int(document.numbers[number])])
	var periods := 0
	for scenario: Dictionary in document.scenarios:
		periods += int(scenario.periods)
		if _hostings(scenario) != _expected(scenario):
			_problems.append("%s: hosted %s, the file says %s" % [scenario.name, _hostings(scenario), _expected(scenario)])
	for planted in Featuring.PLANTED:
		if document.scenarios.all(func(p_scenario: Dictionary) -> bool: return _hostings(p_scenario, planted) == _expected(p_scenario)):
			_problems.append("NOT CAUGHT: %s" % planted)
	_check_builds()
	if _problems.is_empty() and periods > 0:
		print("FEATURING_PASS %d periods agree; caught: %s" % [periods, ", ".join(Featuring.PLANTED)])
	else:
		print("FEATURING_FAIL %s" % "; ".join(_problems))
	quit(0 if _problems.is_empty() and periods > 0 else 1)
