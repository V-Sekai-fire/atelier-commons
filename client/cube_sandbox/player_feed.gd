# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## The people the authority sends. An avatar says where a person's root is after a tick and at which velocity they walk,
## and a tracked part says the same of a head or a hand. Another one comes when that is no longer so, and now and then
## so that a lost one is made good. Between them each is stepped here, a tick at a time in whole micrometres, by the
## authority's own rule (player_packets.gd step_root). So silence is not leaving: the authority says when somebody left.
##
## People are drawn a short time back, the buffer's delay behind the island's clock, so that a change is mostly known
## before it is drawn. One that comes later corrects what is drawn: the difference runs out over BLEND_SECONDS, and
## beyond BLEND_MOST_METRES they are at once where they are said to be. The clock is made of the ticks in everybody's
## packets, this person's own avatar among them, and how long a tick lasts is learned from it.
##
## A person is their number alone, whichever island speaks for them. The ticks of two islands have nothing to do with
## each other, and are compared only by when they came.

const EntityPacket := preload("entity_packet.gd")
const Packets := preload("player_packets.gd")
const JitterBuffer := preload("jitter_buffer.gd")
const TICK_USEC := 1000000.0 / Packets.TICK_HZ
const TICK_USEC_FEWEST := 1000000.0 / 128.0
const TICK_USEC_MOST := 1000000.0 / 8.0
## The length of a tick is that of the last so many ticks that came, once there are the fewest and they span this many:
## a change comes three times in three ticks, which say little of time.
const TICKS_LEARNED_FROM := 64
const TICKS_LEARNED_FROM_FEWEST := 8
const TICKS_LEARNED_OVER := 32
## The island's clock is where its earliest packets put it. A packet later than that moves it this much of the way,
## so that it follows an island that runs slow.
const CLOCK_CREEP := 1.0 / 16.0
## A packet this far from the clock is from an island that stopped or started again: the clock starts at it.
const CLOCK_RESTART_USEC := 500000
const SAMPLES_KEPT := 16
## A part is sent again as soon as stepping it is a few millimetres wrong. So when the root goes another way by so much in
## a tick, and no packet of a part has come from then or later within so many ticks, that part's last one is out of date.
const TURNS_MICROMETRES := 750
const PART_FOLLOWS_TICKS := 4
## The authority sends no part farther than Packets.PART_REACH_UM from the root. This is for a blend between two ticks.
const PART_REACH_SPARE_UM := 100000
const CHANGE_MICROMETRES := 1000
const EXPLAINED_MICROMETRES := 6000 # a part's own movement bends besides
## A place farther off than this from the one stepped to is no change of the last tick: something was lost.
const LOST_MICROMETRES := 60000
const BLEND_SECONDS := 0.3
const BLEND_MOST_METRES := 3.0
## Of somebody whose packets stop with no word that they left, that word was lost: they begin to fade after this many
## ticks, two missed keyframes and a little, and are gone at Packets.AVATAR_GONE_AFTER_TICKS. So is a part.
const FADES_AFTER_TICKS := 68
## When nothing at all has come for this long the connection may be lost, and people stand where they are drawn.
const SILENT_SECONDS_MOST := 1.0
## Of a frame no more than this counts as silence: a client that stood still did not listen.
const SILENT_FRAME_SECONDS := 0.1
## With nobody's packets for this long the feed is not heard, and nobody's silence is counted.
const HEARD_SECONDS := 0.1
## An island that spoke for somebody before may speak for them again. Until its tick is this far past the last one taken
## from it, what comes is a late datagram from before they left it.
const RETURNS_AFTER_TICKS := 8
## The root's track, beside the parts', which are from 1.
const ROOT := 0


## The root or a part of one person: what came of it, as [tick, place, what a tick adds to it, turn, seconds heard when it
## came, whether it was made up by turn_earlier()], the places in micrometres
## of the world, oldest first. Each goes by its own packets alone: the root and the parts are lost independently.
class Track extends RefCounted:
	var samples: Array = []
	var off := Vector3.ZERO # what is left to run out of what late ones corrected
	var _off_from := Vector3.ZERO
	var _off_speed := Vector3.ZERO # at _off_from, in metres a second
	var _off_seconds := BLEND_SECONDS
	var shifted := Vector3.ZERO # all that ever ran out: a way that was drawn and that nobody walked

	## By the newest sample that is not after p_tick, stepped from its own tick to that one.
	func place_at(p_tick: int) -> Vector3:
		return EntityPacket.position_metres(micrometres_at(p_tick))

	func micrometres_at(p_tick: int) -> Array[int]:
		var sample := sample_at(p_tick)
		var ticks := maxi(p_tick - sample[0], 0)
		return [sample[1][0] + sample[2][0] * ticks, sample[1][1] + sample[2][1] * ticks, sample[1][2] + sample[2][2] * ticks]

	func sample_at(p_tick: int) -> Array:
		var index := samples.size() - 1
		while index > 0 and samples[index][0] > p_tick:
			index -= 1
		return samples[index]

	func drawn_at(p_tick: float) -> Vector3:
		var whole := floori(p_tick)
		return place_at(whole).lerp(place_at(whole + 1), p_tick - whole)

	func turn_at(p_tick: float) -> Quaternion:
		var whole := floori(p_tick)
		var from: Array = sample_at(whole)
		var to: Array = sample_at(whole + 1)
		return from[3] if from == to else (from[3] as Quaternion).slerp(to[3], p_tick - whole)

	## When the newest sample isn't where the one before it steps to, the word of a change was lost or came late: the
	## change was before the sample's tick. If one change explains it, the new way is taken from the tick of that one, and
	## otherwise from p_drawn on; so nobody is thrown over the difference between two ticks.
	## Whether one change explains it.
	func turn_earlier(p_drawn: int) -> bool:
		var was: Array = samples[-2]
		var now: Array = samples[-1]
		var ticks: int = now[0] - was[0]
		var apart := 0
		var along := 0
		var across := 0
		var ago := 0
		for axis in 3:
			var off: int = now[1][axis] - was[1][axis] - was[2][axis] * ticks
			var turned: int = now[2][axis] - was[2][axis]
			apart = maxi(apart, absi(off))
			along += off * turned
			across += turned * turned
		if ticks < 2 or apart < CHANGE_MICROMETRES:
			return false
		if across > 0:
			ago = roundi(float(along) / across)
			for axis in 3:
				var off: int = now[1][axis] - was[1][axis] - was[2][axis] * ticks
				if absi(off - ago * (now[2][axis] - was[2][axis])) > EXPLAINED_MICROMETRES:
					ago = 0
					break
		var exact := ago > 0 and ago < ticks
		if ago < 1 and apart > LOST_MICROMETRES:
			ago = now[0] - p_drawn
		ago = mini(ago, ticks - 1)
		if ago < 1:
			return false
		samples.insert(samples.size() - 1, [now[0] - ago, [now[1][0] - now[2][0] * ago, now[1][1] - now[2][1] * ago, now[1][2] - now[2][2] * ago],
				now[2], now[3], now[4], true])
		return exact

	## Keeps what was drawn as p_before going on from there, now that it would be drawn at p_after.
	## Whether there is anything to run out.
	func run_out(p_before: Vector3, p_after: Vector3) -> bool:
		var apart := p_before - p_after
		if apart.length() < 1e-5:
			return false
		_off_speed = _speed()
		_off_from = off + apart
		_off_seconds = 0.0
		if _off_from.length() > BLEND_MOST_METRES:
			_off_from = Vector3.ZERO
			_off_speed = Vector3.ZERO
		off = _off_from
		return true

	## Along a makima curve to nothing: it sets out at the speed it has, and arrives at rest. Whether it has arrived.
	func advance(p_delta: float) -> bool:
		var was := off
		_off_seconds += p_delta
		var at := minf(_off_seconds / BLEND_SECONDS, 1.0)
		off = _off_from * (1.0 - smoothstep(0.0, 1.0, at)) + _off_speed * BLEND_SECONDS * at * (1.0 - at) * (1.0 - at)
		shifted += off - was
		return _off_seconds >= BLEND_SECONDS

	func _speed() -> Vector3:
		if _off_seconds >= BLEND_SECONDS:
			return Vector3.ZERO
		var at := _off_seconds / BLEND_SECONDS
		return _off_from * 6.0 * at * (at - 1.0) / BLEND_SECONDS + _off_speed * (1.0 - at) * (1.0 - 3.0 * at)


## player -> {zone, player, tick, parts, input_tick, position_micrometres, velocity_codes, hlc}
var players := {}
## How far behind the island's clock people are drawn.
var buffer := JitterBuffer.new()
## Off, what comes is drawn where it says until the next one, a control: nobody is stepped.
var stepping := true
## player -> true: of whom an avatar was taken since whoever draws them cleared this.
var came := {}
## The same of who is no longer there.
var went := {}
var _tracks := {} # player -> {part -> Track}
var _turned := {} # player -> the first tick in which the root went the way it goes now
## How long the feed has been heard, in seconds, and player -> what that was when their own last avatar was taken. The
## time in which nobody's packets come is not in it: what the network or a late authority holds back, it holds back of
## everybody, and nobody has left.
var _heard_seconds := 0.0
var _last_heard := {}
## Track -> [player, part], for the parts. This and _last_heard are kept with the longest unheard first, so that a frame
## asks after nobody but those who are due.
var _part_heard := {}
var _running := {} # Track -> true: those that something runs out of
## player -> {zone -> the newest tick taken of them from there}, until they are gone.
var _zone_ticks := {}
var _left := {} # player -> [the island that said they left, the tick it said so at]
var _silent_seconds := 0.0
var _people_silent_seconds := 0.0
var _stands_since_usec := -1 # when everybody was made to stand, or -1
## zone -> [the newest tick, when it was, how long a tick lasts, the last arrivals as [tick, when]], in microseconds
var _clocks := {}


## Takes a datagram of either class. p_feed is the cube_feed.gd it came by.
func receive(p_feed: RefCounted, p_bytes: PackedByteArray, p_arrival_usec: int) -> void:
	var avatar := Packets.decode_avatar(p_bytes)
	if not avatar.is_empty():
		_receive_avatar(p_feed, avatar, p_arrival_usec)
		return
	var part := Packets.decode_part(p_bytes)
	if not part.is_empty():
		_receive_part(part, p_arrival_usec)


func _receive_avatar(p_feed: RefCounted, p_avatar: Dictionary, p_arrival_usec: int) -> void:
	var player: int = p_avatar.player
	var known: Dictionary = players.get(player, {})
	if p_avatar.parts == Packets.PARTS_LEFT:
		if known.is_empty() or known.zone == p_avatar.zone and EntityPacket.unsigned_less(known.tick, p_avatar.tick):
			remove(p_feed, player)
			_left[player] = [p_avatar.zone, p_avatar.tick]
		return
	# What was sent of them before they left may come after the word of it.
	var left: Array = _left.get(player, [])
	if not left.is_empty() and left[0] == p_avatar.zone and not EntityPacket.unsigned_less(left[1], p_avatar.tick):
		return
	_left.erase(player)
	if not known.is_empty() and known.zone == p_avatar.zone and not EntityPacket.unsigned_less(known.tick, p_avatar.tick):
		return
	var ticks: Dictionary = _zone_ticks.get_or_add(player, {})
	var moves: bool = not known.is_empty() and known.zone != p_avatar.zone
	if moves and ticks.has(p_avatar.zone):
		var waits := 0 if ticks_unheard(player) >= RETURNS_AFTER_TICKS else RETURNS_AFTER_TICKS
		if not EntityPacket.unsigned_less(ticks[p_avatar.zone] + waits, p_avatar.tick):
			return
	ticks[p_avatar.zone] = p_avatar.tick
	_note_clock(p_avatar.zone, p_avatar.tick, p_arrival_usec)
	if moves:
		_change_zone(known, p_avatar)
	players[player] = p_avatar
	_last_heard.erase(player)
	_last_heard[player] = _heard_seconds
	came[player] = true
	went.erase(player)
	var tracks: Dictionary = _tracks.get_or_add(player, {})
	for part: int in tracks.keys():
		if part != ROOT and not p_avatar.parts & (1 << part):
			# Lost: when it is tracked again it is somewhere else, and nothing is drawn between the two places.
			tracks.erase(part)
	_keep(p_avatar, ROOT, p_arrival_usec)


func _receive_part(p_part: Dictionary, p_arrival_usec: int) -> void:
	# A part that comes before its avatar waits for the next: whose floor it stands on is not known yet.
	var known: Dictionary = players.get(p_part.player, {})
	if known.is_empty() or known.zone != p_part.zone or not known.parts & (1 << p_part.part):
		return
	_note_clock(p_part.zone, p_part.tick, p_arrival_usec)
	_keep(p_part, p_part.part, p_arrival_usec)


func _keep(p_packet: Dictionary, p_part: int, p_now_usec: int) -> void:
	_silent_seconds = 0.0
	_people_silent_seconds = 0.0
	var tracks: Dictionary = _tracks[p_packet.player]
	var track: Track = tracks.get(p_part)
	var before := Vector3.ZERO
	var at := tick_drawn(p_packet.zone, p_now_usec)
	if track == null:
		track = Track.new()
		tracks[p_part] = track
	else:
		before = track.drawn_at(at)
	var samples := track.samples
	var index := samples.size()
	while index > 0 and samples[index - 1][0] >= p_packet.tick:
		if samples[index - 1][0] == p_packet.tick:
			if not samples[index - 1][5]:
				return # the same tick twice
			samples.remove_at(index - 1)
		index -= 1
	samples.insert(index, [p_packet.tick, p_packet.position_micrometres,
			Packets.step_root([0, 0, 0], p_packet.velocity_codes) if stepping else [0, 0, 0] as Array[int],
			EntityPacket.rotation_basis(p_packet.rotation_codes).get_rotation_quaternion() if p_part != ROOT else Quaternion.IDENTITY,
			_heard_seconds, false])
	if p_part != ROOT and index == samples.size() - 1:
		_part_heard.erase(track)
		_part_heard[track] = [p_packet.player, p_part]
	if index > 0 and index == samples.size() - 1:
		var was: Array = samples[-2]
		var exact := track.turn_earlier(ceili(at))
		if p_part == ROOT and range(3).any(func(p_axis: int) -> bool: return absi(samples[-1][2][p_axis] - was[2][p_axis]) > TURNS_MICROMETRES):
			_turned[p_packet.player] = samples[-2][0] + 1 if exact else p_packet.tick
	if samples.size() > SAMPLES_KEPT:
		samples.pop_front()
	if samples.size() > 1:
		_run_out(track, before, track.drawn_at(at))


## Another island speaks for a person now. What is known goes on, its ticks counted on from the first one of the new
## island. That island starts them from the root it was told last, which may be a metre behind: its track is moved over by
## the difference, which runs out. The parts go on where they are, until the new island's come or are out of date.
func _change_zone(p_known: Dictionary, p_avatar: Dictionary) -> void:
	var old: Array = _clocks[p_known.zone]
	var tick := roundi(old[0] + (_usec_of(_clocks[p_avatar.zone], p_avatar.tick) - old[1]) / old[2])
	var tracks: Dictionary = _tracks[p_known.player]
	var apart := EntityPacket.position_metres(p_avatar.position_micrometres) - (tracks[ROOT] as Track).place_at(tick)
	var over: Array[int] = [0, 0, 0]
	if apart.length() <= BLEND_MOST_METRES:
		for axis in 3:
			over[axis] = roundi(apart[axis] * EntityPacket.MICROMETRES_PER_METRE)
	for track: Track in tracks.values():
		for sample: Array in track.samples:
			sample[0] += p_avatar.tick - tick
	for sample: Array in tracks[ROOT].samples:
		sample[1] = [sample[1][0] + over[0], sample[1][1] + over[1], sample[1][2] + over[2]]
	_run_out(tracks[ROOT], Vector3.ZERO, EntityPacket.position_metres(over))
	_turned[p_known.player] = p_avatar.tick


func _run_out(p_track: Track, p_before: Vector3, p_after: Vector3) -> void:
	if p_track.run_out(p_before, p_after):
		_running[p_track] = true


## Sets the island's clock by a packet.
func _note_clock(p_zone: int, p_tick: int, p_arrival_usec: int) -> void:
	var clock: Array = _clocks.get(p_zone, [])
	if clock.is_empty() or absf(p_arrival_usec - _usec_of(clock, p_tick)) > CLOCK_RESTART_USEC:
		_clocks[p_zone] = [p_tick, float(p_arrival_usec), TICK_USEC, [[p_tick, p_arrival_usec]]]
		return
	var late := p_arrival_usec - _usec_of(clock, p_tick)
	buffer.note_wait((clock[2] + maxf(late, 0.0)) / 1e6)
	if p_tick <= clock[0]:
		return
	clock[1] = _usec_of(clock, p_tick) + (late if late < 0.0 else late * CLOCK_CREEP)
	clock[0] = p_tick
	var arrivals: Array = clock[3]
	arrivals.append([p_tick, p_arrival_usec])
	if arrivals.size() > TICKS_LEARNED_FROM:
		arrivals.pop_front()
	if arrivals.size() >= TICKS_LEARNED_FROM_FEWEST and arrivals[-1][0] - arrivals[0][0] >= TICKS_LEARNED_OVER:
		clock[2] = _tick_length(arrivals)


static func _usec_of(p_clock: Array, p_tick: int) -> float:
	return p_clock[1] + (p_tick - p_clock[0]) * p_clock[2]


## The slope of the line nearest to the arrivals.
static func _tick_length(p_arrivals: Array) -> float:
	var ticks := 0.0
	var times := 0.0
	for arrival: Array in p_arrivals:
		ticks += float(arrival[0] - p_arrivals[0][0]) / p_arrivals.size()
		times += float(arrival[1] - p_arrivals[0][1]) / p_arrivals.size()
	var across := 0.0
	var along := 0.0
	for arrival: Array in p_arrivals:
		var tick: float = arrival[0] - p_arrivals[0][0] - ticks
		across += tick * (arrival[1] - p_arrivals[0][1] - times)
		along += tick * tick
	return clampf(across / along, TICK_USEC_FEWEST, TICK_USEC_MOST)


## Once a frame, when all that has arrived is taken.
func advance(p_feed: RefCounted, p_delta_seconds: float) -> void:
	buffer.advance(p_delta_seconds)
	var passed := minf(p_delta_seconds, SILENT_FRAME_SECONDS)
	_silent_seconds += passed
	_people_silent_seconds += passed
	if _people_silent_seconds < HEARD_SECONDS:
		_heard_seconds += passed
	for track: Track in _running.keys():
		if track.advance(p_delta_seconds):
			_running.erase(track)
	var gone: Array = []
	for player: int in _last_heard:
		if ticks_unheard(player) < Packets.AVATAR_GONE_AFTER_TICKS:
			break
		gone.append(player)
	for player: int in gone:
		remove(p_feed, player)
	gone.clear()
	for track: Track in _part_heard:
		if (_heard_seconds - track.samples[-1][4]) * Packets.TICK_HZ < Packets.AVATAR_GONE_AFTER_TICKS:
			break
		gone.append(track)
	for track: Track in gone:
		var whose: Array = _part_heard[track]
		var tracks: Dictionary = _tracks.get(whose[0], {})
		if tracks.get(whose[1]) == track: # and not one that came after it
			tracks.erase(whose[1])
		_part_heard.erase(track)


## For how many ticks nothing was heard of a player while others were.
func ticks_unheard(p_player: int) -> int:
	return int((_heard_seconds - _last_heard[p_player]) * Packets.TICK_HZ)


## How much of a player is still there: 1, and less to 0 when they are not heard of and nobody said they left.
func presence(p_player: int) -> float:
	return 1.0 - clampf(float(ticks_unheard(p_player) - FADES_AFTER_TICKS) / (Packets.AVATAR_GONE_AFTER_TICKS - FADES_AFTER_TICKS), 0.0, 1.0)


func note_heartbeat() -> void:
	_silent_seconds = 0.0


## How long a tick of a zone lasts, by its packets, or 0.
func tick_seconds(p_zone: int) -> float:
	return _clocks[p_zone][2] / 1e6 if _clocks.has(p_zone) else 0.0


## The tick of an island, with its fraction, whose people are drawn at p_now_usec.
func tick_drawn(p_zone: int, p_now_usec: int) -> float:
	var clock: Array = _clocks[p_zone]
	return clock[0] + (p_now_usec - buffer.delay_seconds * 1e6 - clock[1]) / clock[2]


func zones() -> Array:
	return _clocks.keys()


## tick_drawn(), but standing while nothing is heard any more, as drawn() has it.
func tick_shown_of(p_zone: int, p_now_usec: int) -> float:
	_stand_or_go_on(p_now_usec)
	return tick_drawn(p_zone, p_now_usec if _stands_since_usec < 0 else _stands_since_usec)


## The tick a player is drawn at, or -1 when there is no such player.
func shown_tick(_feed: RefCounted, p_player: int, p_now_usec: int) -> float:
	return tick_drawn(players[p_player].zone, p_now_usec) if players.has(p_player) else -1.0


## Where a player's root is after a whole tick, by what is known now, or null.
func root_at(p_player: int, p_tick: int) -> Variant:
	return (_tracks[p_player][ROOT] as Track).place_at(p_tick) if players.has(p_player) else null


## Where a player's root (ROOT) or part is drawn at p_now_usec, or null when it is not tracked.
func drawn(_feed: RefCounted, p_player: int, p_part: int, p_now_usec: int) -> Variant:
	if not players.has(p_player) or not _tracks[p_player].has(p_part):
		return null
	var track: Track = _tracks[p_player][p_part]
	_stand_or_go_on(p_now_usec)
	var at := tick_drawn(players[p_player].zone, p_now_usec if _stands_since_usec < 0 else _stands_since_usec)
	var place := track.drawn_at(at) + track.off
	if p_part == ROOT:
		return Transform3D(Basis.IDENTITY, place)
	return Transform3D(Basis(track.turn_at(at)), place) if _is_of_now(p_player, track, floori(at)) else null


## How far corrections have moved a player's root or part as it was drawn, ever since it came. Of two frames, the
## difference is the way between them that was not walked.
func shifted(p_player: int, p_part: int) -> Vector3:
	var tracks: Dictionary = _tracks.get(p_player, {})
	return (tracks[p_part] as Track).shifted if tracks.has(p_part) else Vector3.ZERO


## Whether p_track, a part's, may still be where its newest packet steps to.
func _is_of_now(p_player: int, p_track: Track, p_tick: int) -> bool:
	var turned: int = _turned.get(p_player, -1)
	if turned >= 0 and p_track.samples[-1][0] < turned and _clocks[players[p_player].zone][0] >= turned + PART_FOLLOWS_TICKS:
		return false
	var root := (_tracks[p_player][ROOT] as Track).micrometres_at(p_tick)
	var part := p_track.micrometres_at(p_tick)
	for axis in 3:
		if absi(part[axis] - root[axis]) > Packets.PART_REACH_UM + PART_REACH_SPARE_UM:
			return false
	return true


## With nothing heard any more, everybody is drawn at the moment that began; and when it is heard again, what they
## went on by meanwhile runs out.
func _stand_or_go_on(p_now_usec: int) -> void:
	if _silent_seconds > SILENT_SECONDS_MOST:
		if _stands_since_usec < 0:
			_stands_since_usec = p_now_usec
	elif _stands_since_usec >= 0:
		for player: int in players:
			var zone: int = players[player].zone
			for track: Track in _tracks[player].values():
				_run_out(track, track.drawn_at(tick_drawn(zone, _stands_since_usec)), track.drawn_at(tick_drawn(zone, p_now_usec)))
		_stands_since_usec = -1


func remove(_feed: RefCounted, p_player: int) -> void:
	players.erase(p_player)
	came.erase(p_player)
	went[p_player] = true
	_tracks.erase(p_player)
	_turned.erase(p_player)
	_last_heard.erase(p_player)
	_zone_ticks.erase(p_player)


## The holder of an island has changed, and the new one goes on from the last committed tick: what was shown after it
## is not what happened. Everybody there is taken afresh.
func forget_zone(p_feed: RefCounted, p_zone: int) -> void:
	_clocks.erase(p_zone)
	for player: int in players.keys():
		if players[player].zone == p_zone:
			remove(p_feed, player)


func forget(p_feed: RefCounted) -> void:
	for player: int in players.keys():
		remove(p_feed, player)
	_left.clear()
	_clocks.clear()
	_stands_since_usec = -1
