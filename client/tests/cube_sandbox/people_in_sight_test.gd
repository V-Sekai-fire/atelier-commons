# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The client draws exactly the people it is sent. One person walks out past where the authority lets go of them and
## back (sight_walk.gd), at 144 frames a second of uneven length, by packets in the contract's bytes, through the feed
## and the bodies the client plays with. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/people_in_sight_test.gd [-- --avatar=PATH|none]
## The limits, from the frame a packet came or should have come:
##   seen      whole and in their place within SEEN_SECONDS of the first packet; nothing of them drawn before their head
##             is known, and never farther than APART_METRES from where they were;
##   gone      fading from FADES_SECONDS after the last packet of them, and no body within GONE_SECONDS of the last packet of them, while others' come (this person's own avatar always
##             does), and within SILENT_GONE_SECONDS when nobody's comes;
##   lost      no blink while up to LOST_TICKS ticks in a row are lost, one packet in ten besides;
##   returned  the same avatar file and the same name, one body for one person at every frame;
##   reconnect the same after the session is dropped and opened again.
## Defects planted, each of which must be caught: a feed that never lets anybody go; one that lets go after 4 ticks; a
## body made again while the old one fades; a person drawn at once, before their head is known.

const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const CubeFeed := preload("res://cube_sandbox/cube_feed.gd")
const EntityPacket := preload("res://cube_sandbox/entity_packet.gd")
const Packets := preload("res://cube_sandbox/player_packets.gd")
const PeerBodies := preload("res://cube_sandbox/peer_bodies.gd")
const ScriptedRelay := preload("scripted_relay.gd")
const SightWalk := preload("sight_walk.gd")

const SEEN_SECONDS := 0.5
const GONE_SECONDS := 1.5
const SILENT_GONE_SECONDS := 2.0
const LOST_TICKS := 16
const APART_METRES := 0.05
const TICK_USEC := 31250
const FRAME_USEC := 6944
const VIEWER := 201
const WALKER := 202
const CASES := {
	"walks out and back": {}, "nothing comes at all": { all_stop = true }, "ticks lost in a row": { lost = true },
	"only avatars stop": { near = true, stalls = true }, "turns back while fading": { back_early = true }, "back before the fade ends": { near = true, forgets = true },
	"reconnects": { reconnects = true },
	"control: nobody is let go": { never_gone = true }, "control: let go at once": { lost = true, hasty = true },
	"control: drawn twice": { near = true, forgets = true, twice = true }, "control: drawn before the head": { headless = true },
}

var _path := ""
var _problems := PackedStringArray()


func _initialize() -> void:
	_path = AvatarCache.default_avatar()
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--avatar="):
			_path = argument.trim_prefix("--avatar=")
	_run.call_deferred()


## The walker's own steps do not count on from the heartbeat: the numbers of the two have nothing to do with each other.
const TICKS_APART := 1000


func _run() -> void:
	if _path != "none":
		Avatar.keep_model(_path)
	for name: String in CASES:
		if _path == "none" and CASES[name].has("headless"):
			continue # it shows an avatar
		var found := await _case(CASES[name])
		var must_fail := name.begins_with("control")
		print("PEOPLE_IN_SIGHT %-32s %s" % [name, "ok, " + found.said if found.wrong.is_empty() else ("caught: " if must_fail else "FAIL: ") + "; ".join(found.wrong.slice(0, 3))])
		if found.wrong.is_empty() == must_fail:
			_problems.append(name)
	print("PEOPLE_IN_SIGHT_PASS" if _problems.is_empty() else "PEOPLE_IN_SIGHT_FAIL %s" % ", ".join(_problems))
	quit(0 if _problems.is_empty() else 1)


func _case(p_case: Dictionary) -> Dictionary:
	var wrong := PackedStringArray()
	var relay := ScriptedRelay.new()
	var feed: RefCounted = CubeFeed.new()
	var bodies: Node3D = PeerBodies.new()
	bodies.avatar_path = _path
	root.add_child(bodies)
	bodies.prepare()
	var random := RandomNumberGenerator.new()
	random.seed = 5
	var now := 5_000_000
	var next_tick := now
	var in_sight := true
	var first_sent := -1 # usec of the first packet since they came into sight
	var last_sent := -1
	var sent_again := 0 # after a gap; what is drawn across one is a way between two places, and is not judged
	var seen_at := -1
	var gone_at := -1
	var lost_until := -1
	var name := ""
	var longest_seen := 0.0
	var longest_gone := 0.0
	var longest_draw := 0.0
	var least_share := 1.0
	var worst := 0.0
	var times_seen := 0
	var walked := 0.0
	var reconnected := false
	var walk_seconds: float = SightWalk.SECONDS
	var truth := {} # tick -> the walker's root
	var frame := 0
	while walked < walk_seconds:
		frame += 1
		var length := FRAME_USEC + random.randi_range(-3000, 3000)
		now += length
		while next_tick <= now:
			walked += TICK_USEC / 1e6
			var at: Vector3 = SightWalk.place(walked)
			if p_case.get("back_early", false) or p_case.get("near", false):
				at = SightWalk.place_back_early(walked)
			var step: int = relay.tick + 1 + TICKS_APART
			truth[step] = at
			var velocity: Vector3 = SightWalk.velocity(walked)
			if p_case.get("back_early", false) or p_case.get("near", false):
				velocity = (SightWalk.place_back_early(walked + 0.001) - at) / 0.001
			var was := in_sight
			in_sight = SightWalk.in_sight(at, in_sight)
			if p_case.get("back_early", false):
				in_sight = not SightWalk.hidden_early(walked)
			elif p_case.get("near", false):
				in_sight = true
			if p_case.get("forgets", false) and not reconnected and walked > 3.0:
				reconnected = true
				feed.players.forget(feed)
				first_sent = -1
			if in_sight and not was:
				first_sent = -1
			relay.step([])
			var silent: bool = p_case.get("reconnects", false) and walked > 3.0 and walked < 7.0
			if p_case.get("lost", false) and in_sight and relay.tick % 80 == 0:
				lost_until = relay.tick + LOST_TICKS
			var stalled: bool = (p_case.get("stalls", false) and walked > 3.0 and walked < 7.0) or (p_case.get("forgets", false) and walked > 3.0 and walked < 3.15)
			var lost: bool = p_case.get("lost", false) and (relay.tick < lost_until or random.randf() < 0.1)
			if not silent and not lost and (in_sight or not p_case.get("all_stop", false)):
				feed.receive_datagram(relay._heartbeat(), next_tick)
				if not stalled:
					feed.receive_datagram(_packets(VIEWER, Vector3.ZERO, Vector3.ZERO, relay.tick + TICKS_APART, false)[0], next_tick)
			if in_sight and not silent and not lost and not stalled:
				if first_sent < 0:
					first_sent = next_tick
				if next_tick - last_sent > 2 * TICK_USEC:
					sent_again = next_tick
				last_sent = next_tick
				# A person comes with their root first; the parts are packets of their own, and here a tick later.
				for bytes in _packets(WALKER, at, velocity, relay.tick + TICKS_APART, next_tick - first_sent > 0):
					feed.receive_datagram(bytes, next_tick)
			if silent and not reconnected and walked > 6.5:
				reconnected = true
				feed.forget_ticks()
			next_tick += TICK_USEC
		if p_case.get("never_gone", false):
			for player: int in feed.players.players:
				feed.players._silent_seconds = 0.0
				feed.players._last_heard[player] = feed.players._ticks_heard[7777][1]
		if p_case.get("hasty", false) and last_sent >= 0 and now - last_sent > 4 * TICK_USEC:
			feed.players.remove(feed, WALKER)
		feed.players.advance(feed, length / 1e6)
		if p_case.get("twice", false):
			# The old one is not known again when they come back.
			for body: Node3D in bodies.leaving:
				body.player = 0
		var before := Time.get_ticks_usec()
		bodies.draw(feed, VIEWER, now, null, length / 1e6)
		longest_draw = maxf(longest_draw, (Time.get_ticks_usec() - before) / 1e3)
		if frame % 40 == 0:
			await process_frame
		var drawn: Array = bodies.get_children().filter(func(p_body: Node) -> bool: return p_body is PeerBodies.Body and not p_body.is_queued_for_deletion())
		if drawn.size() > 1:
			wrong.append("%d bodies for one person at %.2f s" % [drawn.size(), walked])
		var body: Node3D = bodies.bodies.get(WALKER)
		if body != null and body.avatar != null:
			body.avatar.visible = body.avatar.visible or p_case.get("headless", false)
			var apart: Vector3 = body.avatar.model.global_position - body.root_place
			if body.avatar.visible and Vector2(apart.x, apart.z).length() > 0.5:
				wrong.append("the avatar is %.1f m from its person at %.2f s" % [apart.length(), walked])
		if body != null:
			least_share = minf(least_share, body.share if times_seen > 0 and walked > 1.0 else 1.0)
		if body != null and body.shown[0].valid:
			if seen_at < 0:
				seen_at = now
				gone_at = -1
				times_seen += 1
				longest_seen = maxf(longest_seen, (now - first_sent) / 1e6)
				if name.is_empty():
					name = body.nameplate.text
				elif name != body.nameplate.text:
					wrong.append("%s came back as %s" % [name, body.nameplate.text])
			var tick: float = feed.players.shown_tick(feed, WALKER, now)
			if tick >= 0.0 and truth.has(floori(tick)) and truth.has(floori(tick) + 1) and now - last_sent < 3 * TICK_USEC and (now - sent_again > 500000 or p_case.get("lost", false)) and tick < feed.players.players[WALKER].tick:
				var expected: Vector3 = (truth[floori(tick)] as Vector3).lerp(truth[floori(tick) + 1], tick - floori(tick))
				worst = maxf(worst, body.root_place.distance_to(expected))
		elif seen_at >= 0 and body == null:
			if in_sight and now - last_sent < (LOST_TICKS + 4) * TICK_USEC and not p_case.get("reconnects", false) and not p_case.get("forgets", false):
				wrong.append("nobody drawn at %.2f s, while they are sent" % walked)
			seen_at = -1
		if first_sent >= 0 and seen_at < 0 and in_sight and now - first_sent > SEEN_SECONDS * 1e6 and now - last_sent < 2 * TICK_USEC:
			wrong.append("not drawn %.2f s after the first packet" % ((now - first_sent) / 1e6))
		var gone_seconds := SILENT_GONE_SECONDS if p_case.get("all_stop", false) or p_case.get("reconnects", false) else GONE_SECONDS
		if last_sent >= 0 and now - last_sent > gone_seconds * 1e6 and not p_case.get("stalls", false):
			if not drawn.is_empty():
				wrong.append("still drawn %.2f s after the last packet" % ((now - last_sent) / 1e6))
		if drawn.is_empty() and last_sent >= 0 and gone_at < 0 and seen_at < 0:
			gone_at = now
			longest_gone = maxf(longest_gone, (now - last_sent) / 1e6)
			first_sent = -1
			last_sent = -1
	if worst > APART_METRES:
		wrong.append("%.0f mm from where they were" % (worst * 1e3))
	var once: bool = p_case.get("back_early", false) or p_case.get("stalls", false)
	if times_seen != (1 if once else 2) and not p_case.get("hasty", false):
		wrong.append("seen %d times" % times_seen)
	if p_case.get("back_early", false) and not (least_share > 0.0 and least_share < 0.9):
		wrong.append("faded to %.2f while not heard of" % least_share)
	if (p_case.get("stalls", false) or p_case.get("lost", false) and times_seen == 1) and least_share < 1.0:
		wrong.append("faded to %.2f though nobody left" % least_share)
	bodies.queue_free()
	await process_frame
	return { wrong = wrong, said = "seen %d times as %s, at most %.2f s after the first packet and %.2f s after the last, %.0f mm off; the longest drawing of them took %.1f ms" % [
			times_seen, name, longest_seen, longest_gone, worst * 1e3, longest_draw] }


static func _packets(p_player: int, p_at: Vector3, p_velocity: Vector3, p_tick: int, p_parts: bool) -> Array[PackedByteArray]:
	var place: Array[int] = [roundi(p_at.x * 1e6), 0, roundi(p_at.z * 1e6)]
	var codes := Packets.velocity_of(Vector2i(roundi(p_velocity.x / 4.0 * Packets.DIRECTION_FULL), roundi(p_velocity.z / 4.0 * Packets.DIRECTION_FULL)))
	var tracked := (1 << 1) | (1 << 2) | (1 << 3)
	var packets: Array[PackedByteArray] = [Packets.encode_avatar({ player = p_player, zone = 7777, position_micrometres = place, velocity_codes = codes,
			hlc = p_tick << 16, tick = p_tick, parts = tracked, input_tick = p_tick })]
	if not p_parts:
		return packets
	for part: int in SightWalk.OFFSETS:
		var offset: Array[int] = SightWalk.OFFSETS[part]
		var relayed := Packets.relayed_part(place, codes, offset, [0, 0, 0] as Array[int])
		packets.append(Packets.encode_part({ player = p_player, zone = 7777, part = part, position_micrometres = relayed[0], velocity_codes = relayed[1],
				rotation_codes = EntityPacket.rotation_codes(Basis.IDENTITY), hlc = p_tick << 16, tick = p_tick }))
	return packets
