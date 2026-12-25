# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends Node
## A stopgap until the engine's order-independent transparency is repaired: today it makes strands grey. As long as one
## of these is in the tree it is off, and strands blend in the order they are drawn. To remove it, delete this file and
## the line in strands.gd that adds it.

const SETTING := "rendering/oit/enabled"

static var _here := 0
## Whether anybody asked for it, so that it comes back when the last of these leaves.
static var _wanted := false


func _enter_tree() -> void:
	if _here == 0:
		_wanted = false
	_here += 1
	_turn_off()


func _exit_tree() -> void:
	_here -= 1
	if _here == 0 and _wanted:
		ProjectSettings.set_setting(SETTING, true)


## An avatar that is loaded later turns the setting on.
func _process(_delta: float) -> void:
	_turn_off()


func _turn_off() -> void:
	if ProjectSettings.get_setting(SETTING, false):
		_wanted = true
		ProjectSettings.set_setting(SETTING, false)
