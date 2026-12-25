# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## What a client knows of somebody else, and of each of their tracked parts: the states, and what takes one to another.
## No state waits for a time. The authority keeps the newest of everything until its arrival is known, so that silence
## says nothing, and only the word of leaving is leaving. The end of the connection is the end of the whole world, and
## is no event here.
##
## An avatar and the parts of its tick come in one packet. So all that has come is taken before the states are asked
## for: first the avatars, then the parts, and then for each part whether the root has turned since (ROOT_TURNED).
##
## player_feed.gd does not go by this table yet: today's authority still repeats and sends keyframes, and there a
## person is given up after Packets.AVATAR_GONE_AFTER_TICKS.

enum Person { UNKNOWN, PRESENT, LEFT }
## AVATAR and WORD_OF_LEAVING are of a tick later than any of that person before, and OLD_AVATAR is not.
enum PersonEvent { AVATAR, OLD_AVATAR, WORD_OF_LEAVING, SILENCE }

## UNNAMED: not in the avatar's `parts`. WAITING: named, and nothing has come. TRACKED: drawn by its own packets.
## BEHIND: the root has turned since the newest packet, so that its motion no longer holds. In all but TRACKED the
## person's own calm pose is drawn, which is a drawing and is never kept as a part.
enum Part { UNNAMED, WAITING, TRACKED, BEHIND }
## PACKET is as new as the last turn of the root, and OLD_PACKET is older than it, or than one that came before.
enum PartEvent { NAMED, NOT_NAMED, PACKET, OLD_PACKET, ROOT_TURNED, SILENCE }

## state -> event -> the state after it. What is not here is forbidden: it changes nothing, and what brought it is dropped.
const PERSON := {
	Person.UNKNOWN: { PersonEvent.AVATAR: Person.PRESENT, PersonEvent.WORD_OF_LEAVING: Person.LEFT, PersonEvent.SILENCE: Person.UNKNOWN },
	Person.PRESENT: { PersonEvent.AVATAR: Person.PRESENT, PersonEvent.OLD_AVATAR: Person.PRESENT, PersonEvent.WORD_OF_LEAVING: Person.LEFT,
			PersonEvent.SILENCE: Person.PRESENT },
	Person.LEFT: { PersonEvent.AVATAR: Person.PRESENT, PersonEvent.OLD_AVATAR: Person.LEFT, PersonEvent.WORD_OF_LEAVING: Person.LEFT,
			PersonEvent.SILENCE: Person.LEFT },
}
const PART := {
	Part.UNNAMED: { PartEvent.NAMED: Part.WAITING, PartEvent.NOT_NAMED: Part.UNNAMED, PartEvent.ROOT_TURNED: Part.UNNAMED,
			PartEvent.SILENCE: Part.UNNAMED },
	Part.WAITING: { PartEvent.NAMED: Part.WAITING, PartEvent.NOT_NAMED: Part.UNNAMED, PartEvent.PACKET: Part.TRACKED,
			PartEvent.OLD_PACKET: Part.BEHIND, PartEvent.ROOT_TURNED: Part.WAITING, PartEvent.SILENCE: Part.WAITING },
	Part.TRACKED: { PartEvent.NAMED: Part.TRACKED, PartEvent.NOT_NAMED: Part.UNNAMED, PartEvent.PACKET: Part.TRACKED,
			PartEvent.OLD_PACKET: Part.TRACKED, PartEvent.ROOT_TURNED: Part.BEHIND, PartEvent.SILENCE: Part.TRACKED },
	Part.BEHIND: { PartEvent.NAMED: Part.BEHIND, PartEvent.NOT_NAMED: Part.UNNAMED, PartEvent.PACKET: Part.TRACKED,
			PartEvent.OLD_PACKET: Part.BEHIND, PartEvent.ROOT_TURNED: Part.BEHIND, PartEvent.SILENCE: Part.BEHIND },
}


static func is_allowed(p_table: Dictionary, p_state: int, p_event: int) -> bool:
	return p_table[p_state].has(p_event)


static func after(p_table: Dictionary, p_state: int, p_event: int) -> int:
	return p_table[p_state].get(p_event, p_state)


## Whether a part is drawn by its own packets.
static func is_drawn_by_packets(p_part: Part) -> bool:
	return p_part == Part.TRACKED
