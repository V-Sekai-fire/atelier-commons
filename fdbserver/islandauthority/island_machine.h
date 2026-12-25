/*
 * island_machine.h
 *
 * This source file is part of the V-Sekai fork of FoundationDB.
 *
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

// One island held by the recruited authority, as a state machine for run_state_machine
// (fdbserver/spatial_fabric/state_machine.h). It reads no clock, touches no socket and awaits nothing.
//
// Motion and actions are kept apart. A push from the session that controls a cube is motion: it moves the cube
// in the event that brings it, the tick that follows delivers the cube to every viewer whether or not anything
// is committed, and the pose is written behind. A request is an action: it is answered only by the event that
// says its transaction committed.
//
// Each tick that advances is delivered once, whole: every cube the island has a pose for, with who controls it,
// stamped with the tick and with the last committed tick. The shell hands each viewer the cubes it is to see.
//
// At most one transaction of the island is in flight. A write-behind commit carries the newest pose of each cube
// that changed since the last one and the ticks it covers, so a slow commit makes the next one cover more ticks,
// never more rows than there are cubes. The attempt is kept unchanged until it is known to have landed, because
// only the same bytes sent again can be recognised as already landed. A commit that ran out of time, or whose
// result is unknown, may still land: it is never taken as failed.
//
// A neighbouring island is known in two ways (presence.md, the concentric halos). Halo 1 is read from the rows it
// commits, and only says who is near and whose the lease is. How often is the period of the ring its nearest cube
// stands in, worked out at each tick from where this island's cubes are now. Halo 0 is live: a holder sends
// what it shows for its tick t, when t is stepped, to the holder of every island that has a cube within halo 1 of one
// of its own, one way and never again. What has come is applied when this island's timer next fires, in the order of
// zone, epoch and tick and never of arrival, and is delivered then: that is the t+1 of the schedule. Nothing waits for
// a message. The newest state is held when the next one is late, for NEIGHBOUR_HELD_TICKS, and is then dropped. A
// state from an older lease than the rows name is not taken. A cube that jumps, or is newly shown, or whose island has
// a new holder, is told to every neighbour at once, however far it is by the last reading: nothing that a speed does
// not bound waits for a ring. The two islands' ticks are never compared: a state keeps the tick of the island it is of,
// and a slow neighbour's cubes move at its pace. A holder whose tick waits sends the state it has again, so slow is
// told from silent.
//
// Everything else is told between holders too: on every tick the cubes near anybody or anything of the other island,
// and on every 8th tick all of them. A person is told of when the receiver, who steps them on as they last went, would
// be wrong about them (people_intents.h), however far they are. What has been heard of another island is kept in
// `abroad`.
//
// Leaving is said, and silence is not leaving. The people of an island whose holder is not heard walk on for as long as
// a MOVE is held, and then stand, until the next holder speaks of them, or for SILENT_ISLAND_KEPT_TICKS.
//
// A person is in one island. Their HELLO counts their visits, across all islands (island_commands.h), and the holder
// with the higher count speaks for them. The holder they were with speaks until it hears from the other that they are
// there, and then takes them out, in the tick in which it has the other's word of them to hand on. The one they come to
// starts them where the last word of them, stepped on to now, has them.
//
// The ticks of two islands are counted apart. What a holder tells carries the count of its timer, and gives back the
// other's count that it heard last and how long ago, so the receiver has the length of a round trip in its own ticks. A
// state is half of the shortest one old when it is taken. Both ways take up to a tick to be taken, at the next timer,
// so this is right to within one tick, and to half of what the network's two ways differ by: an eighth of a metre at a
// walk.
//
// The tick never passes the last committed tick by more than DURABILITY_WINDOW_TICKS. What the machine holds of
// a cube is what its own transactions reported, and it is only read while the island is held: a fenced machine
// stops, and its memory goes with it.
#ifndef FDBSERVER_ISLANDAUTHORITY_ISLAND_MACHINE_H
#define FDBSERVER_ISLANDAUTHORITY_ISLAND_MACHINE_H

#include "fdbserver/islandauthority/island_commands.h"
#include "fdbserver/islandauthority/island_players.h"
#include "fdbserver/islandauthority/island_relay.h"
#include "fdbserver/islandauthority/party_schedule.h"
#include "fdbserver/netphys/people_intents.h"
#include "fdbserver/netphys/sight_rings.h"
#include "fdbserver/netphys/NetphysLease.h"
#include "fdbserver/netphys/NetphysVisCheck.h"
#include "fdbserver/netphys/NetphysWire.h"

#include <algorithm>
#include <cstdint>
#include <deque>
#include <limits>
#include <map>
#include <optional>
#include <set>
#include <tuple>
#include <utility>
#include <vector>

namespace island_authority {

// The outcomes of the authority's commit (NetphysCore.h Outcome), which this header does not include, and one
// more that is never sent: the action's transaction ended with nothing known of whether it landed.
constexpr int ANSWER_COMMITTED = 0;
constexpr int ANSWER_CONFLICT = 2;
constexpr int ANSWER_ERROR = 3;
constexpr int ANSWER_UNKNOWN = 4;
constexpr int ANSWER_BUSY = netphys::ANSWER_BUSY; // nothing more of it can land, and it may have been done before
constexpr int ANSWER_PENDING = netphys::ANSWER_PENDING; // it may have landed

struct IslandMachine {
	enum class State { claiming, held, stopped };

	struct CubeState {
		uint32_t controller = 0;
		netphys::EntityPacket pose;
		bool built = false;
	};

	// A neighbouring island as its committed rows have it: its cubes, held or at rest, by gid, as they were
	// delivered at `tick` under `epoch`. Tick 0 is an island that has committed none.
	struct NeighbourReading {
		uint32_t zone = 0;
		uint64_t epoch = 0;
		uint64_t tick = 0;
		double started = 0; // when the reading began, for a check
		uint64_t lease_owner = 0; // 0: nobody holds it, or the holder's feed is not known
		uint64_t lease_epoch = 0;
		std::vector<CubeState> cubes;
	};
	// A neighbouring island as its holder sent it: its cubes that are within halo 1 of this island's, by gid.
	struct NeighbourLive {
		uint32_t zone = 0;
		uint64_t owner = 0;
		uint64_t epoch = 0;
		uint64_t tick = 0;
		uint64_t committed_tick = 0;
		uint64_t arrived_at = 0; // the count of timer ticks when it came
		std::vector<CubeState> cubes;
		const char* kept_by = nullptr; // planted: the defect without which it would not be here
	};

	static constexpr uint64_t NOT_MEASURED = std::numeric_limits<uint64_t>::max();
	// What a holder sends of its island: all of it when `whole`, or what is near the other island.
	struct PersonThere {
		PersonSeen person;
		uint64_t visit = 0; // of the person's visits to islands, which one this is
		uint64_t epoch = 0; // the island's lease and tick at which they were so
		uint64_t tick = 0;
		uint64_t heard_at = 0; // the count of timer ticks when it was heard
	};
	struct IslandTold {
		uint32_t zone = 0;
		uint64_t owner = 0;
		uint64_t epoch = 0;
		uint64_t tick = 0;
		bool whole = false;
		uint64_t clock = 0; // the count of its timer
		uint64_t echo = 0; // the receiver's count as it was last heard, and how many of its own ticks ago
		uint64_t echo_held = 0;
		std::vector<CubeState> cubes; // by gid
		std::vector<PersonThere> people; // by player
	};
	struct CubeThere {
		CubeState cube;
		uint64_t epoch = 0;
		uint64_t tick = 0;
	};
	struct IslandAbroad {
		std::pair<uint64_t, uint64_t> whole = { 0, 0 }; // the epoch and tick of the newest whole one
		std::map<uint32_t, CubeThere> cubes; // by gid
		std::map<uint32_t, PersonThere> people; // by player
		std::map<uint32_t, std::pair<uint64_t, uint64_t>> left; // by player: the epoch and tick they left at
		std::pair<uint64_t, uint64_t> newest = { 0, 0 }; // the epoch and tick its holder last told of anything at
		uint64_t heard_at = 0; // the count of timer ticks then
		uint64_t clock = 0; // and its holder's
		uint64_t round_trip = NOT_MEASURED; // the shortest, in timer ticks, under this epoch
		// By how much this holder's timer is ahead of theirs, with the quickest message on its way: the least of the last
		// CLOCKS_HEARD messages, and of those since then. The two timers drift apart, so an old one says nothing.
		std::optional<int64_t> timer_ahead;
		std::optional<int64_t> timer_ahead_lately;
		uint64_t clocks_heard = 0;
		// The last of their ticks that people were shown at, and which of this island's ticks that was called.
		std::pair<uint64_t, uint64_t> shown_at = { 0, 0 };
	};
	static constexpr uint64_t CLOCKS_HEARD = 64;

	// What another island's holder has been told of the people of this one.
	struct HolderTold {
		std::pair<uint64_t, uint64_t> lease = { 0, 0 }; // the holder, and the epoch it holds its island under
		struct Person {
			netphys::intents::Told told;
			uint64_t visit = 0;
			std::optional<uint64_t> left_at; // the count of timer ticks
		};
		std::map<uint32_t, Person> people; // by player
	};

	enum class EventKind {
		start,
		claimed,
		tick_due,
		request,
		push,
		move,
		tracked_part,
		build,
		like,
		enter,
		hello,
		bye,
		session_reset,
		applied,
		built,
		liked,
		entered,
		greeted,
		parted,
		swept,
		loaded,
		committed,
		neighbours_read,
		neighbour_shown,
		island_told,
		halt
	};
	struct Event {
		EventKind kind = EventKind::tick_due;
		uint64_t at = 0; // when it is handled, by the run loop's clock in milliseconds
		uint64_t session = 0; // the connection's number, which no other connection of this instance ever has
		netphys::WireRequest request;
		netphys::EntityPacket packet;
		int outcome = 0; // applied: the authority's answer. committed: a netphys LEASE_ outcome.
		bool fenced = false; // applied: the action's transaction found the lease gone
		uint32_t zone = 0; // claimed: the zone that was free
		uint32_t gid = 0;
		uint32_t controller = 0;
		uint64_t epoch = 0;
		uint64_t sequence = 0;
		uint64_t committed_tick = 0;
		uint64_t lease_renewed_at = 0; // claimed: when what renewed it last was sent, by the same clock
		// claimed: the cubes the rows have a pose for, each with who controls it.
		std::vector<std::pair<uint32_t, netphys::EntityPacket>> restored;
		std::vector<std::pair<uint32_t, uint32_t>> restored_held; // claimed: a cube with no pose, and who controls it
		std::vector<uint32_t> restored_built; // claimed: which of them are builds
		// claimed: they are the start world, of an island that has committed no span, and no row has them yet
		bool started = false;
		// claimed: the cubes the rows show, and the epoch they were shown under
		std::vector<CubeState> restored_shown;
		uint64_t shown_epoch = 0;
		std::vector<uint32_t> zones; // claimed: every zone there is, in their order
		std::vector<NeighbourReading> neighbours; // neighbours_read, when its outcome is ANSWER_COMMITTED
		NeighbourLive live; // neighbour_shown
		IslandTold told; // island_told
		uint64_t visit = 0; // greeted: which of the player's visits this is
		std::optional<netphys::player::Place> stood; // greeted: where they stood in the island they come from
		// claimed: the party as the rows have it, and the seed of its schedule
		uint64_t party_seed = 0;
		uint64_t party_period = 0;
		party_schedule::Point party_point;
		std::vector<std::pair<uint32_t, netphys::player::Place>> restored_places; // claimed: where each player stood
		std::vector<netphys::player::Place> start_points; // claimed: where new players enter
		netphys::player::Move move; // move
		netphys::player::ClientPart part; // tracked_part
		BuildCommand build_command; // build, built
		LikeCommand like_command; // like, liked
		EnterCommand enter_command; // enter, entered
		SessionCommand session_command; // hello, bye, greeted, parted: the session asked for, or as it is
		bool reload = false; // applied: what the rows have of the cube is to be read again
		// request, applied: the identity the request carried, when it carried one
		bool identified = false;
		uint32_t request_identity = 0;
		bool repeated = false; // applied: the request had committed before, and nothing was applied
	};

	// A cube whose shown row changes with a span: what it is shown as, or that it is shown no longer.
	struct ShownChange {
		uint32_t gid = 0;
		bool shown = false;
		CubeState cube;
	};

	enum class ActionKind {
		claim,
		set_tick_timer,
		apply,
		build,
		like,
		enter,
		greet,
		part,
		sweep,
		welcome,
		redirect,
		load,
		read_neighbours,
		send_shown,
		tell_island,
		commit,
		reply,
		deliver,
		beat,
		announce,
		fenced
	};
	struct Action {
		ActionKind kind = ActionKind::beat;
		uint64_t session = 0;
		netphys::WireRequest request;
		int outcome = 0;
		uint32_t gid = 0;
		netphys::IslandHeartbeat heartbeat;
		uint64_t epoch = 0;
		uint64_t sequence = 0; // commit: the committed sequence this attempt advances from
		bool resend = false; // commit: these same rows were sent before and may have landed
		CommittedSpan span;
		std::vector<netphys::EntityPacket> poses; // commit: the newest pose of each cube that changed
		std::vector<ShownChange> shown_changes; // commit
		std::vector<std::pair<uint32_t, netphys::player::Place>> roots; // commit: of each player who moved
		std::vector<PersonSeen> people; // deliver: everybody in the island, by player
		// deliver: each neighbour's newest reading, and its live state when there is one, by zone
		std::vector<NeighbourReading> neighbours;
		std::vector<NeighbourLive> live;
		std::vector<std::pair<uint32_t, uint32_t>> rings; // read_neighbours: each zone to read, and its ring
		// send_shown: whom to, the reading by which its cubes are near, and the state to send
		NeighbourReading to;
		NeighbourLive state;
		IslandTold told; // tell_island, to the holder `to` names
		std::map<uint32_t, IslandAbroad> abroad; // deliver: by zone, with nobody that is here or in two of them
		// commit, when the party moved in the span: its period and point, to be written with the span. announce:
		// the party now, and the tick of its next move.
		bool party_moved = false;
		uint64_t party_period = 0;
		party_schedule::Point party_point;
		uint64_t party_next_tick = 0;
		uint64_t tick = 0; // deliver
		uint64_t committed_tick = 0; // deliver
		std::vector<CubeState> cubes; // deliver: every cube with a pose, by gid
		BuildCommand build_command; // build
		LikeCommand like_command; // like
		EnterCommand enter_command; // enter
		SessionCommand session_command; // greet, part, welcome, redirect
		uint64_t token = 0; // apply: the session the request is of
		bool identified = false; // apply, reply: the request carried an identity, which its answer repeats
		uint32_t request_identity = 0;
		uint8_t answers = 0; // reply: the action of the request it answers, for a check
		// deliver: the player each session acts for, which is who the session's viewer is
		std::vector<std::pair<uint64_t, uint32_t>> players;
		// beat: counts of this holder, for a check that the next span is never kept back past the bound
		uint64_t spans_waited = 0;
		uint64_t idle_at_bound = 0;
		uint64_t pushes_moved = 0;
		uint64_t pushes_behind = 0;
		uint64_t most_waiting = 0;
		uint64_t oldest_begun = 0;
	};

	struct Cube {
		bool known = false; // the controller below is what a transaction of this holder reported
		bool loading = false;
		uint32_t controller = 0;
		bool posed = false;
		bool built = false; // a committed build
		bool dirty = false;
		bool releasing = false; // its release is in its transaction: the pose that goes with it is the place
		netphys::EntityPacket pose;
	};
	struct PendingAction {
		uint64_t session = 0;
		uint64_t waits_since = 0; // the count of timer ticks when it was queued
		netphys::WireRequest request;
		bool is_build = false;
		bool identified = false;
		uint32_t request_identity = 0;
		BuildCommand build_command;
		bool is_like = false;
		LikeCommand like_command;
		bool is_enter = false;
		EnterCommand enter_command;
		bool is_greet = false;
		bool is_part = false;
		SessionCommand session_command;

		// Whether both ask for the same thing, whichever connection each came on.
		bool same_as(PendingAction const& p_other) const {
			if (is_build || p_other.is_build) {
				return is_build == p_other.is_build && build_command == p_other.build_command;
			}
			if (is_like || p_other.is_like) {
				return is_like == p_other.is_like && like_command == p_other.like_command;
			}
			if (is_enter || p_other.is_enter) {
				return is_enter == p_other.is_enter && enter_command == p_other.enter_command;
			}
			if (is_greet || is_part || p_other.is_greet || p_other.is_part) {
				return is_greet == p_other.is_greet && is_part == p_other.is_part &&
				       session_command == p_other.session_command;
			}
			return request.action == p_other.request.action && request.zone == p_other.request.zone &&
			       request.gid == p_other.request.gid && request.player == p_other.request.player &&
			       identified == p_other.identified && request_identity == p_other.request_identity;
		}
	};
	struct Attempt {
		CommittedSpan span;
		std::vector<netphys::EntityPacket> poses;
		std::vector<ShownChange> shown_changes;
		std::vector<std::pair<uint32_t, netphys::player::Place>> roots;
		bool sent = false;
		bool party_moved = false;
		uint64_t party_period = 0;
		party_schedule::Point party_point;
		uint64_t first_sent_at = 0; // the clock when it was first sent
		uint64_t first_sent_in_period = 0; // planted: the count of timer ticks then
	};

	uint32_t zone = ISLAND_ZONE;
	std::vector<uint32_t> zones; // every zone there is, as the claim found them
	uint64_t owner = 0;
	const PlantedDefects* defects = nullptr;

	State state = State::claiming;
	uint64_t epoch = 0;
	uint64_t sequence = 0;
	uint64_t tick = 0;
	uint64_t committed_tick = 0;
	uint64_t clock = 0; // the newest event's time, in milliseconds
	// When the lease was last renewed, for all that is known: when the commit that renewed it was first sent, and not
	// when it was heard to have landed. Counted from the news, or in timer ticks that may come late, the holder could
	// speak after its lease had passed.
	uint64_t lease_renewed_at = 0;
	uint64_t renewed_in_period = 0; // planted: the count of timer ticks when it was heard of
	uint64_t timer_ticks = 0;
	uint64_t ticks_since_commit_started = TICKS_BETWEEN_COMMITS;
	bool in_flight = false;
	bool applying = false; // the transaction in flight is a request's
	bool committed_last = false; // the transaction before this one was a span's commit
	std::optional<Attempt> attempt;
	// The last span commit took longer than the durability window, from its first send to its landing.
	bool last_commit_slow = false;
	uint64_t span_waited_ticks = 0; // tick periods the next span has been kept back
	uint64_t spans_waited = 0;
	uint64_t idle_at_bound = 0; // tick periods at the bound with nothing in the lane
	std::map<uint32_t, Cube> cubes;
	// The cubes as the last tick delivered them, and those that have changed since the last span was
	// made. A span writes these and not the cubes as they are when it is made: a push that comes after a tick is
	// the next tick's.
	std::map<uint32_t, CubeState> shown;
	std::set<uint32_t> shown_changed;
	uint64_t shown_epoch = 0; // the epoch of the holder that delivered the tick `shown` is of
	std::vector<NeighbourReading> neighbours;
	bool reading_neighbours = false;
	bool stepped = false; // whether the timer's last firing took a tick
	bool stands = false; // whether it found the tick at the bound
	bool stood = false; // whether it took the first tick after a stand
	bool missed_in_stand = false; // planted: whether this stand's first due reading was left out
	std::map<uint32_t, uint32_t> nearest_since_read; // by zone: the nearest ring it was in since it was last read
	std::map<uint32_t, uint64_t> read_asked_at; // by zone: the count of timer ticks when it was last asked for
	std::map<uint32_t, uint64_t> jumped_at; // by gid: the tick a shown cube jumped, or was first shown, at
	std::vector<NeighbourLive> arrived; // since the timer last fired
	std::map<uint32_t, NeighbourLive> live; // by zone
	std::vector<IslandTold> arrived_told; // since the timer last fired
	std::map<uint32_t, IslandAbroad> abroad; // by zone
	std::map<uint32_t, HolderTold> holders_told; // by zone
	std::map<uint32_t, std::pair<uint64_t, uint64_t>> whole_told; // by zone: which owner was sent the whole, and when
	std::map<uint32_t, std::pair<uint64_t, uint64_t>> live_newest; // epoch and tick of the newest ever taken
	std::deque<PendingAction> pending_actions;
	std::deque<uint32_t> pending_loads;
	// Cubes whose action ended unknown. The action's transaction read the lease, which every commit of a span
	// writes: once a span commits, that transaction can no longer land, and the cube's row is read again.
	std::vector<uint32_t> loads_after_commit;
	std::vector<uint32_t> loads_after_next_commit;
	// The action in its transaction, and, for as long as such a cube waits, those that ended unknown: a copy of one
	// that is asked for again may be the one that lands.
	std::optional<PendingAction> begun;
	std::vector<PendingAction> unknown_until_commit;
	std::vector<PendingAction> unknown_until_next_commit;

	uint64_t moved = 0;
	// The party: a point that jumps on the seeded schedule (party_schedule.h) each time the island's tick
	// passes a multiple of the period. The period's index is the tick divided by the period, so a holder that
	// takes the island goes on with the same party, and the period and point are written with the span in
	// which they change.
	uint64_t party_every_ticks = PARTY_EVERY_TICKS;
	uint64_t party_seed = 0;
	uint64_t party_period = 0;
	party_schedule::Point party_point;
	bool party_moved = false;
	std::set<uint32_t> built_early; // planted: the builds that are shown and not committed
	std::set<uint32_t> released_unposed; // planted: the releases in flight whose cube has moved since the last commit
	uint64_t party_counts_from = 0; // planted: the tick the period count restarts from
	uint64_t refused = 0;
	uint64_t pushes_behind = 0; // pushes older than one taken before
	uint64_t aged_out = 0; // actions refused because they had waited their age
	uint64_t most_waiting = 0; // the most actions that waited at once
	uint64_t oldest_begun = 0; // the timer ticks the longest-waiting action had waited when it began
	uint64_t held_back = 0; // pushes that arrived while the island was not held, or was quiet
	// The player a session last acted for with success: a committed grab or take, or a push that moved a cube.
	// A connection that has said HELLO and been welcomed: the session it is of, and the session's player. A
	// connection that has not is answered nothing but a welcome or a redirect.
	struct Bound {
		uint64_t token = 0;
		uint32_t player = 0;
		uint64_t visit = 0; // of the player's visits to islands
		std::map<uint32_t, uint64_t> newest_push; // each cube it moved: the newest of its ticks taken for that cube
	};
	std::map<uint64_t, Bound> bound;
	netphys::people::People players;
	std::vector<PersonSeen> people_now; // as the last tick stepped them
	// The connection whose HELLO is in its transaction. One that closes meanwhile is not welcomed.
	std::optional<uint64_t> greeting;
	uint64_t ticks_since_sweep = 0;

	bool stopped() const { return state == State::stopped; }

	static bool timer_request(const Action& p_action, int& r_timer, double& r_seconds) {
		if (p_action.kind != ActionKind::set_tick_timer) {
			return false;
		}
		r_timer = 0;
		r_seconds = TICK_SECONDS + planted_defects().timer_late_seconds;
		planted_defects().timer_late_seconds = 0;
		return true;
	}
	static Event timeout_event(int) {
		Event event;
		event.kind = EventKind::tick_due;
		return event;
	}
	static void handled_at(Event& r_event, double p_seconds) { r_event.at = (uint64_t)(p_seconds * 1000.0); }

	bool lawless() const { return defects != nullptr && defects->relay_without_lease; }
	uint64_t lease_age() const {
		return defects != nullptr && defects->lease_counted_in_ticks
		           ? (timer_ticks - renewed_in_period) * 1000 / TICK_HZ
		           : clock - lease_renewed_at;
	}
	bool quiet() const {
		// planted: the holder speaks until the lease's whole term has passed, and not its term less its margin
		uint64_t late = defects != nullptr && defects->quiet_late ? LEASE_MARGIN_MILLISECONDS : 0;
		bool held = defects != nullptr && defects->held_is_quiet && defects->actions_to_hold > 0 && applying;
		return (held || lease_age() >= QUIET_AFTER_MILLISECONDS + late) && !lawless();
	}
	bool at_bound() const { return tick >= committed_tick + DURABILITY_WINDOW_TICKS && !lawless(); }
	// After a commit that took longer than the durability window, the next span is sent when the tick reaches
	// the bound and not at once. Sent at once it covers only the ticks up to where the tick stood while the last
	// commit was in flight, about half the window; sent at the bound it covers the whole window, so a slow
	// database is asked for half as many commits for the same ticks. It costs two things, both inside what the
	// contract allows: a shown tick waits up to one window longer for its commit, and the lease is renewed up to
	// one window later, which is inside its margin. A holder that would go quiet within a window does not wait.
	bool waits_for_bound() const {
		if (attempt.has_value() || !last_commit_slow || lawless() ||
		    (defects != nullptr && defects->spans_sent_at_once)) {
			return false;
		}
		if (defects != nullptr && defects->span_held_past_bound) {
			bool waits = span_waited_ticks < 3 * DURABILITY_WINDOW_TICKS; // planted: the bound does not end the wait
			if (waits && at_bound()) {
				defects->took_effect("span_held_past_bound");
			}
			return waits;
		}
		return !at_bound() && span_waited_ticks < DURABILITY_WINDOW_TICKS &&
		       lease_age() + DURABILITY_WINDOW_MILLISECONDS < QUIET_AFTER_MILLISECONDS;
	}

	std::vector<Action> handle_event(const Event& p_event) {
		std::vector<Action> actions;
		if (state == State::stopped) {
			return actions;
		}
		clock = std::max(clock, p_event.at);
		switch (p_event.kind) {
		case EventKind::start:
			actions.push_back(plain(ActionKind::claim));
			break;
		case EventKind::claimed:
			state = State::held;
			zone = p_event.zone;
			zones = p_event.zones;
			epoch = p_event.epoch;
			sequence = p_event.sequence;
			tick = p_event.committed_tick;
			committed_tick = p_event.committed_tick;
			lease_renewed_at = p_event.lease_renewed_at;
			renewed_in_period = timer_ticks;
			cubes.clear();
			for (std::pair<uint32_t, netphys::EntityPacket> const& restored : p_event.restored) {
				Cube& cube = cubes[restored.second.gid];
				cube.known = true;
				cube.controller = restored.first;
				cube.posed = true;
				cube.pose = restored.second;
				cube.dirty = p_event.started;
			}
			for (std::pair<uint32_t, uint32_t> const& held : p_event.restored_held) {
				Cube& cube = cubes[held.first];
				cube.known = true;
				cube.controller = held.second;
			}
			for (uint32_t gid : p_event.restored_built) {
				cubes[gid].built = true;
			}
			shown.clear();
			for (CubeState const& cube : p_event.restored_shown) {
				shown[cube.pose.gid] = cube;
			}
			shown_changed.clear();
			shown_epoch = p_event.shown_epoch;
			players.places.clear();
			players.start_points = p_event.start_points;
			if (defects == nullptr || !defects->places_not_restored) {
				players.places.insert(p_event.restored_places.begin(), p_event.restored_places.end());
			} else if (!p_event.restored_places.empty()) {
				defects->took_effect("places_not_restored");
			}
			arrived.clear();
			arrived_told.clear();
			abroad.clear();
			whole_told.clear();
			holders_told.clear();
			jumped_at.clear();
			read_neighbours(actions);
			actions.push_back(plain(ActionKind::set_tick_timer));
			party_seed = p_event.party_seed;
			party_period = p_event.party_period;
			party_point = p_event.party_point;
			party_moved = false;
			if (defects != nullptr && defects->party_restarts) {
				if (tick != 0) {
					defects->took_effect("party_restarts");
				}
				party_period = 0;
				party_point = party_schedule::point_of_period(party_seed, 0);
				party_counts_from = tick;
			}
			if (defects != nullptr && defects->party_every_ticks != 0) {
				party_every_ticks = defects->party_every_ticks;
			}
			actions.push_back(beat());
			break;
		case EventKind::tick_due:
			if (state != State::held) {
				break;
			}
			timer_ticks++;
			ticks_since_commit_started++;
			ticks_since_sweep++;
			actions.push_back(plain(ActionKind::set_tick_timer));
			take_arrived();
			take_told();
			hand_over();
			note_rings(); // before the island's own cubes move or go
			stepped = false;
			stood = false;
			// A quiet holder's time stands still, as it does at the bound: a tick that is not delivered is not taken.
			if (!at_bound() && !quiet()) {
				if (lawless() &&
				    (lease_age() >= QUIET_AFTER_MILLISECONDS || tick >= committed_tick + DURABILITY_WINDOW_TICKS)) {
					defects->took_effect("relay_without_lease");
				} else if (clock - lease_renewed_at >= QUIET_AFTER_MILLISECONDS) {
					defects->took_effect(defects->quiet_late ? "quiet_late" : "lease_counted_in_ticks");
				}
				for (size_t early = 0; early < built_early.size(); early++) {
					defects->took_effect("build_shown_before_commit");
				}
				stepped = true;
				stood = stands;
				tick++;
				move_party();
				show();
				people_now = players.step(zone, tick, stamp_of(tick, 0), people_defects(*defects));
				for (PersonSeen& person : people_now) {
					person.avatar.crossings = (uint32_t)visit_of(person.avatar.player);
				}
				for (std::pair<const uint32_t, IslandAbroad>& island : abroad) {
					show_at(island.second);
				}
				actions.push_back(deliver());
			}
			if (!quiet()) {
				actions.push_back(beat());
				actions.push_back(announce());
			}
			send_shown(actions);
			tell_islands(actions);
			read_neighbours(actions);
			stands = at_bound() && !stepped;
			missed_in_stand = missed_in_stand && stands;
			if (waits_for_bound()) {
				span_waited_ticks++;
			}
			refuse_aged(actions);
			start_next(actions);
			if (at_bound() && !quiet() && !in_flight) {
				idle_at_bound++;
			}
			break;
		case EventKind::build:
			take_build(p_event, actions);
			break;
		case EventKind::like:
			take_like(p_event, actions);
			break;
		case EventKind::enter:
			take_enter(p_event, actions);
			break;
		case EventKind::hello:
			take_hello(p_event, actions);
			break;
		case EventKind::bye:
			// The token is the session: a connection that was not welcomed here may end it too, as a connection
			// that came back while its BYE was unanswered does.
			// One that finds the queue full is said again, as one whose answer was lost.
			if (state == State::held && p_event.session_command.zone == zone && p_event.session_command.token != 0 &&
			    (pending_actions.size() < PENDING_ACTIONS_MOST || (defects != nullptr && defects->byes_unbounded))) {
				if (pending_actions.size() >= PENDING_ACTIONS_MOST) {
					defects->took_effect("byes_unbounded");
				}
				PendingAction pending;
				pending.session = p_event.session;
				pending.is_part = true;
				pending.session_command = p_event.session_command;
				wait_in_line(pending);
			}
			break;
		case EventKind::session_reset:
			// Nothing that waits for a connection is begun once it has closed: there is nobody to answer, and what was
			// asked under its session would be begun under none. Its client asks again. A BYE names its session itself.
			bound.erase(p_event.session);
			players.closed(p_event.session);
			if (greeting == p_event.session) {
				greeting.reset();
			}
			std::erase_if(pending_actions, [&p_event](PendingAction const& p_pending) {
				return !p_pending.is_part && p_pending.session == p_event.session;
			});
			break;
		case EventKind::greeted:
			in_flight = false;
			if (p_event.fenced && !lawless()) {
				stop(actions);
				break;
			}
			if (greeting != p_event.session) {
				break;
			}
			greeting.reset();
			if (p_event.outcome == ANSWER_COMMITTED) {
				std::optional<uint64_t> before = players.session_is(p_event.session, p_event.session_command.player);
				if (before.has_value()) {
					bound.erase(*before);
				}
				// The same session welcomed again keeps the order of its pushes. Another one counts from its own start.
				Bound& welcomed = bound[p_event.session];
				if (welcomed.token != p_event.session_command.token) {
					welcomed.newest_push.clear();
				}
				welcomed.token = p_event.session_command.token;
				welcomed.player = p_event.session_command.player;
				welcomed.visit = p_event.visit;
				if (p_event.stood.has_value()) {
					stand_at(welcomed.player, *p_event.stood);
				}
				Action action = plain(ActionKind::welcome);
				action.session = p_event.session;
				action.session_command = p_event.session_command;
				actions.push_back(action);
			} else if (p_event.outcome != ANSWER_UNKNOWN) {
				// A token that names no session of this zone: the connection is told so and starts a new one.
				actions.push_back(reply(p_event.session, p_event.outcome, 0));
			}
			break;
		case EventKind::parted:
			in_flight = false;
			if (p_event.fenced && !lawless()) {
				stop(actions);
				break;
			}
			if (p_event.outcome == ANSWER_COMMITTED) {
				for (std::map<uint64_t, Bound>::iterator entry = bound.begin(); entry != bound.end();) {
					if (entry->second.token == p_event.session_command.token) {
						players.closed(entry->first);
						entry = bound.erase(entry);
					} else {
						++entry;
					}
				}
				Action action = plain(ActionKind::welcome);
				action.session = p_event.session;
				action.session_command = p_event.session_command;
				action.session_command.token = 0; // the session is gone
				actions.push_back(action);
			}
			break;
		case EventKind::swept:
			in_flight = false;
			if (p_event.fenced && !lawless()) {
				stop(actions);
			}
			break;
		case EventKind::entered:
			in_flight = false;
			ended(p_event);
			if (p_event.fenced && !lawless()) {
				stop(actions);
				break;
			}
			// Asked again, an entering whose outcome is not known finds the row it wrote, or does not.
			actions.push_back(
			    enter_answer(p_event, p_event.outcome == ANSWER_UNKNOWN ? ANSWER_PENDING : p_event.outcome));
			break;
		case EventKind::liked:
			in_flight = false;
			ended(p_event);
			if (p_event.fenced && !lawless()) {
				stop(actions);
				break;
			}
			// A Like whose outcome is not known is asked again: its row is there or it is not, and the giver's
			// second asking finds out.
			actions.push_back(reply(p_event.session,
			                        p_event.outcome == ANSWER_UNKNOWN ? ANSWER_PENDING : p_event.outcome,
			                        p_event.like_command.gid));
			break;
		case EventKind::built:
			in_flight = false;
			ended(p_event);
			built_early.erase(p_event.build_command.gid);
			if (p_event.fenced && !lawless()) {
				stop(actions);
				break;
			}
			if (p_event.outcome == ANSWER_UNKNOWN) {
				// The same build sent again finds its own row when it had landed, so the client may ask again.
				actions.push_back(reply(p_event.session, ANSWER_PENDING, p_event.build_command.gid));
				break;
			}
			if (p_event.outcome == ANSWER_COMMITTED) {
				place(p_event.build_command);
			}
			actions.push_back(reply(p_event.session, p_event.outcome, p_event.build_command.gid));
			break;
		case EventKind::request:
			take_request(p_event, actions);
			break;
		case EventKind::push:
			take_push(p_event);
			break;
		case EventKind::move:
			if (may_act(p_event.session, p_event.move.zone, p_event.move.player)) {
				enter_from_abroad(p_event.move.player);
				players.take_move(p_event.move, tick);
			}
			break;
		case EventKind::tracked_part:
			if (may_act(p_event.session, p_event.part.zone, p_event.part.player)) {
				players.take_part(p_event.part);
			}
			break;
		case EventKind::applied:
			in_flight = false;
			applying = false;
			ended(p_event);
			if (released_unposed.erase(p_event.gid) != 0 && p_event.outcome == ANSWER_COMMITTED && !p_event.repeated) {
				defects->took_effect("release_without_pose");
			}
			if (cubes.contains(p_event.gid) && cubes[p_event.gid].releasing) {
				cubes[p_event.gid].releasing = false;
				if (p_event.outcome == ANSWER_COMMITTED && !p_event.repeated) {
					cubes[p_event.gid].dirty = false;
				}
			}
			if (p_event.fenced && !lawless()) {
				stop(actions);
				break;
			}
			if (p_event.repeated) {
				// Nothing was applied by this transaction: the request's row said what became of it.
				if (p_event.reload) {
					Cube& cube = cubes[p_event.gid];
					cube.known = false;
					if (!cube.loading) {
						cube.loading = true;
						pending_loads.push_back(p_event.gid);
					}
				}
				actions.push_back(answer(p_event, p_event.outcome));
				break;
			}
			if (p_event.outcome == ANSWER_UNKNOWN) {
				Cube& cube = cubes[p_event.gid];
				cube.known = false;
				cube.loading = true;
				loads_after_commit.push_back(p_event.gid);
				not_settled(p_event, ANSWER_PENDING, actions);
				break;
			}
			if (p_event.outcome == ANSWER_COMMITTED) {
				Cube& cube = cubes[p_event.gid];
				cube.known = true;
				cube.controller = p_event.controller;
				forget_if_no_rows(p_event.gid);
			}
			actions.push_back(answer(p_event, p_event.outcome));
			break;
		case EventKind::loaded: {
			in_flight = false;
			Cube& cube = cubes[p_event.gid];
			cube.known = true;
			cube.loading = false;
			cube.controller = p_event.controller;
			forget_if_no_rows(p_event.gid);
			break;
		}
		case EventKind::committed:
			in_flight = false;
			if (p_event.outcome == netphys::LEASE_FENCED && lawless()) {
				attempt.reset(); // planted: the fence is not obeyed
				break;
			}
			if (p_event.outcome == netphys::LEASE_FENCED) {
				stop(actions);
				break;
			}
			if (p_event.outcome == netphys::LEASE_COMMITTED) {
				sequence = attempt->span.sequence;
				committed_tick = attempt->span.last_tick;
				lease_renewed_at = std::max(lease_renewed_at, attempt->first_sent_at);
				renewed_in_period = attempt->first_sent_in_period;
				last_commit_slow = clock - attempt->first_sent_at > DURABILITY_WINDOW_MILLISECONDS;
				span_waited_ticks = 0;
				attempt.reset();
				// Two commits, not one: the first to be reported may be an attempt that landed before the action began.
				for (uint32_t gid : loads_after_next_commit) {
					pending_loads.push_back(gid);
				}
				loads_after_next_commit = loads_after_commit;
				loads_after_commit.clear();
				unknown_until_next_commit = unknown_until_commit;
				unknown_until_commit.clear();
				actions.push_back(beat());
			} else {
				attempt->sent = true;
			}
			break;
		case EventKind::neighbours_read:
			reading_neighbours = false;
			if (p_event.outcome == ANSWER_COMMITTED) {
				for (NeighbourReading const& read : p_event.neighbours) {
					std::vector<NeighbourReading>::iterator known =
					    std::find_if(neighbours.begin(), neighbours.end(), [&read](NeighbourReading const& p_known) {
						    return p_known.zone >= read.zone;
					    });
					if (known != neighbours.end() && known->zone == read.zone) {
						*known = read;
					} else {
						neighbours.insert(known, read);
					}
					if (read.tick != 0) {
						IslandTold rows{ read.zone, read.lease_owner, read.epoch, read.tick, true, 0, 0,
							             0,         read.cubes,       {} };
						keep(rows);
					}
				}
			}
			nearest_since_read.clear();
			note_rings();
			break;
		case EventKind::neighbour_shown:
			arrived.push_back(p_event.live);
			arrived.back().arrived_at = timer_ticks;
			break;
		case EventKind::island_told:
			arrived_told.push_back(p_event.told);
			break;
		case EventKind::halt:
			state = State::stopped;
			break;
		}
		start_next(actions);
		return actions;
	}

private:
	// A cube that nobody holds and that has no pose has no rows either.
	void forget_if_no_rows(uint32_t p_gid) {
		std::map<uint32_t, Cube>::const_iterator found = cubes.find(p_gid);
		bool kept = defects != nullptr && defects->unknown_cubes_read;
		if (found != cubes.end() && !found->second.posed && !found->second.built && !found->second.loading &&
		    found->second.controller == 0 && !kept) {
			cubes.erase(found);
		}
	}
	static Action plain(ActionKind p_kind) {
		Action action;
		action.kind = p_kind;
		return action;
	}
	static Action reply(uint64_t p_session, int p_outcome, uint32_t p_gid) {
		Action action;
		action.kind = ActionKind::reply;
		action.session = p_session;
		action.outcome = p_outcome;
		action.gid = p_gid;
		return action;
	}
	// The answer to a request, which repeats the identity the request carried.
	static Action answer(const Event& p_event, int p_outcome) {
		Action action = reply(p_event.session, p_outcome, p_event.request.gid);
		action.identified = p_event.identified;
		action.request_identity = p_event.request_identity;
		action.answers = p_event.request.action;
		return action;
	}
	// A request that is not taken, or of which nothing is known. "Not done" is an answer its client acts on: it asks
	// for the same thing as a new request. So a request with an identity is told so only when its refusal is a row,
	// because a copy of it may be in the island's transaction, or in its queue, or may have landed under an earlier
	// holder. Until then it is told nothing: its client sends it again, and the row then says what became of it.
	void not_settled(const Event& p_event, int p_unidentified_told, std::vector<Action>& r_actions) const {
		if (p_event.identified && defects != nullptr && defects->conflict_unsettled) {
			defects->took_effect("conflict_unsettled");
		}
		if (!p_event.identified || (defects != nullptr && defects->conflict_unsettled)) {
			r_actions.push_back(answer(p_event, p_event.identified ? ANSWER_BUSY : p_unidentified_told));
		}
	}
	// Every cube known of a neighbour: as its rows had it at the last reading, and as its holder last sent it.
	std::vector<CubeState> known_of(NeighbourReading const& p_reading) const {
		std::vector<CubeState> known = p_reading.cubes;
		std::map<uint32_t, NeighbourLive>::const_iterator sent = live.find(p_reading.zone);
		if (sent != live.end()) {
			known.insert(known.end(), sent->second.cubes.begin(), sent->second.cubes.end());
		}
		return known;
	}
	uint32_t ring_of_neighbour(NeighbourReading const& p_reading) const {
		uint32_t ring = RING_MOST;
		for (CubeState const& theirs : known_of(p_reading)) {
			for (std::pair<const uint32_t, CubeState> const& ours : shown) {
				ring = std::min(ring, ring_of(micrometres_between(ours.second.pose.posUm, theirs.pose.posUm)));
			}
		}
		return ring;
	}
	// Keeps the nearest ring that each neighbour has been in since it was last read. A cube that is gone at the next
	// tick, on either side, was near all the same.
	void note_rings() {
		if (defects != nullptr && (defects->read_as_ring != 0 || defects->read_as_ring_standing != 0)) {
			return; // planted: the ring isn't asked
		}
		for (NeighbourReading const& reading : neighbours) {
			uint32_t ring = ring_of_neighbour(reading);
			std::map<uint32_t, uint32_t>::iterator since = nearest_since_read.try_emplace(reading.zone, ring).first;
			since->second = std::min(since->second, ring);
		}
	}
	// Asks for the rows of each neighbour whose ring's period has passed, that was never read, or that has sent a
	// state under a newer lease than its rows were read with.
	void read_neighbours(std::vector<Action>& r_actions) {
		if (reading_neighbours) {
			return;
		}
		Action action = plain(ActionKind::read_neighbours);
		for (uint32_t neighbour : zones) {
			if (neighbour == zone) {
				continue;
			}
			uint32_t ring = 1;
			bool due = true;
			for (NeighbourReading const& reading : neighbours) {
				if (reading.zone == neighbour) {
					ring = ring_of_neighbour(reading);
					if (defects != nullptr && defects->read_as_ring != 0 && defects->read_as_ring != ring) {
						defects->took_effect("read_as_ring");
						ring = defects->read_as_ring;
					}
					std::map<uint32_t, NeighbourLive>::const_iterator sent = live.find(neighbour);
					if (defects != nullptr && defects->read_as_ring_standing != 0 && at_bound() && !stepped &&
					    defects->read_as_ring_standing != ring) {
						defects->took_effect("read_as_ring_standing");
						ring = defects->read_as_ring_standing;
					}
					// A state that came is dropped after a while, and what it told of a cube the rows don't have yet
					// must not go with it: the rows are read by the nearest ring since the last reading.
					std::map<uint32_t, uint32_t>::iterator since =
					    nearest_since_read.try_emplace(neighbour, ring).first;
					since->second = std::min(since->second, ring);
					uint64_t waited = timer_ticks - read_asked_at[neighbour];
					if (defects == nullptr || !defects->ring_forgotten) {
						ring = since->second;
					} else if (waited >= ring_every_ticks(since->second) && waited < ring_every_ticks(ring)) {
						defects->took_effect("ring_forgotten");
					}
					due = timer_ticks >= read_asked_at[neighbour] + ring_every_ticks(ring) ||
					      (sent != live.end() && sent->second.epoch > reading.lease_epoch) ||
					      abroad[neighbour].whole.first > reading.lease_epoch;
					if (due && defects != nullptr && defects->reading_missed_standing && at_bound() && !stepped &&
					    !missed_in_stand) {
						defects->took_effect("reading_missed_standing");
						missed_in_stand = true;
						read_asked_at[neighbour] = timer_ticks;
						due = false;
					}
					if (due && defects != nullptr && defects->reading_missed_after_stand && stood) {
						defects->took_effect("reading_missed_after_stand");
						read_asked_at[neighbour] = timer_ticks;
						due = false;
					}
				}
			}
			if (due) {
				read_asked_at[neighbour] = timer_ticks;
				nearest_since_read.erase(neighbour);
				action.rings.push_back({ neighbour, ring });
			}
		}
		if (!action.rings.empty()) {
			reading_neighbours = true;
			r_actions.push_back(std::move(action));
		}
	}
	bool lost_its_lease(NeighbourLive const& p_state) const {
		for (NeighbourReading const& reading : neighbours) {
			if (reading.zone == p_state.zone && p_state.epoch < reading.lease_epoch) {
				return true;
			}
		}
		return false;
	}
	bool deposed(NeighbourLive const& p_state) const {
		return lost_its_lease(p_state) && (defects == nullptr || !defects->deposed_accepted);
	}
	// What came of the neighbours since the timer last fired, by zone, epoch and tick; then what has been silent for
	// too long, or has lost its lease, goes.
	void take_arrived() {
		bool in_order = defects == nullptr || !defects->miss_across_arrival_order;
		if (in_order) {
			std::stable_sort(
			    arrived.begin(), arrived.end(), [](NeighbourLive const& p_one, NeighbourLive const& p_other) {
				    return std::tie(p_one.zone, p_one.epoch, p_one.tick) <
				           std::tie(p_other.zone, p_other.epoch, p_other.tick);
			    });
		}
		bool any_lease = defects != nullptr && defects->deposed_accepted;
		for (NeighbourLive& state : arrived) {
			std::pair<uint64_t, uint64_t>& newest = live_newest[state.zone];
			std::pair<uint64_t, uint64_t> of_state{ state.epoch, state.tick };
			if (deposed(state) || (in_order && !any_lease && of_state < newest)) {
				continue;
			}
			std::map<uint32_t, NeighbourLive>::const_iterator known = live.find(state.zone);
			if (any_lease && known != live.end() && known->second.epoch < state.epoch) {
				continue; // planted: it stays with the holder it knows
			}
			state.kept_by = of_state < newest ? "miss_across_arrival_order" : nullptr;
			newest = std::max(newest, of_state);
			live[state.zone] = std::move(state);
		}
		arrived.clear();
		for (std::map<uint32_t, NeighbourLive>::iterator entry = live.begin(); entry != live.end();) {
			bool silent = timer_ticks > entry->second.arrived_at + NEIGHBOUR_HELD_TICKS;
			if (lost_its_lease(entry->second)) {
				entry->second.kept_by = "deposed_accepted";
			} else if (silent && defects != nullptr && defects->miss_across_held_on) {
				entry->second.kept_by = "miss_across_held_on";
			}
			silent = silent && (defects == nullptr || !defects->miss_across_held_on);
			entry = silent || deposed(entry->second) ? live.erase(entry) : std::next(entry);
		}
	}
	// The state of the last tick, to the holder of each neighbouring island: the cubes within halo 1 of one of that
	// island's, and those that jumped lately.
	void send_shown(std::vector<Action>& r_actions) const {
		if (quiet() || shown_epoch != epoch) {
			return;
		}
		int64_t radius = defects != nullptr && defects->miss_across_feed_late ? netphys::vischeck::HALO0_ENTER_UM
		                                                                      : HALO1_MICROMETRES;
		for (NeighbourReading const& reading : neighbours) {
			if (reading.lease_owner == 0 || reading.lease_owner == owner) {
				continue;
			}
			NeighbourLive state;
			std::vector<CubeState> known = known_of(reading);
			for (std::pair<const uint32_t, CubeState> const& entry : shown) {
				std::map<uint32_t, uint64_t>::const_iterator jumped = jumped_at.find(entry.first);
				bool told = jumped != jumped_at.end() && tick < jumped->second + JUMP_TOLD_TICKS;
				bool near = told && (defects == nullptr || !defects->jump_untold);
				bool in_halo1 = false;
				for (CubeState const& theirs : known) {
					near = near || netphys::vischeck::withinUm(place_of(entry.second), place_of(theirs), radius);
					in_halo1 = in_halo1 ||
					           netphys::vischeck::withinUm(place_of(entry.second), place_of(theirs), HALO1_MICROMETRES);
				}
				if (!near && stepped && (told || in_halo1)) {
					defects->took_effect(in_halo1 ? "miss_across_feed_late"
					                              : "jump_untold"); // left out by a defect alone
				}
				if (near) {
					state.cubes.push_back(entry.second);
				}
			}
			if (state.cubes.empty()) {
				continue;
			}
			state.zone = zone;
			state.owner = owner;
			state.epoch = epoch;
			state.tick = tick;
			state.committed_tick = committed_tick;
			Action action = plain(ActionKind::send_shown);
			action.to = reading;
			std::map<uint32_t, NeighbourLive>::const_iterator sent = live.find(reading.zone);
			if (sent != live.end()) {
				action.live.push_back(sent->second);
			}
			action.state = std::move(state);
			r_actions.push_back(std::move(action));
		}
	}
	// Newer states of what another island has. A whole one also says which cubes it no longer has.
	void keep(IslandTold const& p_told) {
		IslandAbroad& there = abroad[p_told.zone];
		std::pair<uint64_t, uint64_t> at{ p_told.epoch, p_told.tick };
		if (at < there.whole) {
			return;
		}
		for (CubeState const& cube : p_told.cubes) {
			CubeThere& known = there.cubes[cube.pose.gid];
			if (std::pair(known.epoch, known.tick) <= at) {
				known = CubeThere{ cube, p_told.epoch, p_told.tick };
			}
		}
		for (PersonThere const& person : p_told.people) {
			uint32_t player = person.person.avatar.player;
			std::map<uint32_t, std::pair<uint64_t, uint64_t>>::iterator left = there.left.find(player);
			if (left != there.left.end() && at <= left->second) {
				continue;
			}
			if (person.person.avatar.parts == netphys::player::PARTS_LEFT) {
				std::map<uint32_t, PersonThere>::iterator goes = there.people.find(player);
				if (goes != there.people.end() && std::pair(goes->second.epoch, goes->second.tick) <= at) {
					there.people.erase(goes);
				}
				there.left[player] = at;
				continue;
			}
			there.left.erase(player);
			PersonThere& known = there.people[player];
			if (std::pair(known.epoch, known.tick) <= at) {
				known = person;
				known.epoch = p_told.epoch;
				known.tick = p_told.tick;
				known.heard_at = timer_ticks;
			}
		}
		if (p_told.whole) {
			there.whole = at;
			std::erase_if(there.cubes, [&at](std::pair<const uint32_t, CubeThere> const& p_known) {
				return std::pair(p_known.second.epoch, p_known.second.tick) < at;
			});
		}
	}
	// What came of other islands since the timer last fired, in the order of zone, epoch and tick and not of arrival.
	void take_told() {
		std::stable_sort(
		    arrived_told.begin(), arrived_told.end(), [](IslandTold const& p_one, IslandTold const& p_other) {
			    return std::tie(p_one.zone, p_one.epoch, p_one.tick) <
			           std::tie(p_other.zone, p_other.epoch, p_other.tick);
		    });
		for (IslandTold const& told : arrived_told) {
			bool lost = std::any_of(neighbours.begin(), neighbours.end(), [&told](NeighbourReading const& p_reading) {
				return p_reading.zone == told.zone && told.epoch < p_reading.lease_epoch;
			});
			if (!lost) {
				hear(told);
				keep(told);
			}
		}
		arrived_told.clear();
		for (std::pair<const uint32_t, NeighbourLive> const& entry : live) {
			NeighbourLive const& state = entry.second;
			keep(IslandTold{ state.zone, state.owner, state.epoch, state.tick, false, 0, 0, 0, state.cubes, {} });
		}
		for (std::pair<const uint32_t, IslandAbroad>& island : abroad) {
			bool silent = timer_ticks > island.second.heard_at + SILENT_ISLAND_KEPT_TICKS;
			uint64_t spoke_at = island.second.heard_at;
			if (defects != nullptr && defects->silent_cubes_dropped && !island.second.cubes.empty() &&
			    timer_ticks > spoke_at + NEIGHBOUR_HELD_TICKS) {
				defects->took_effect("silent_cubes_dropped");
				island.second.cubes.clear();
			}
			std::erase_if(island.second.people,
			              [silent, spoke_at](std::pair<const uint32_t, PersonThere> const& p_known) {
				              return silent || spoke_at > p_known.second.heard_at + PERSON_ABROAD_KEPT_TICKS;
			              });
		}
	}
	// When an island's holder was last heard, and how far its clock is from here.
	void hear(IslandTold const& p_told) {
		IslandAbroad& there = abroad[p_told.zone];
		std::pair<uint64_t, uint64_t> at{ p_told.epoch, p_told.tick };
		if (at <= there.newest) {
			return;
		}
		if (there.newest.first != p_told.epoch) {
			there.round_trip = NOT_MEASURED;
			there.timer_ahead.reset();
			there.timer_ahead_lately.reset();
			there.clocks_heard = 0;
			there.shown_at = { 0, there.shown_at.second };
			there.left.clear();
			for (std::pair<const uint32_t, PersonThere>& person : there.people) {
				person.second = standing(there, person.second); // until the new holder speaks of them
			}
		}
		there.newest = at;
		there.heard_at = timer_ticks;
		there.clock = p_told.clock;
		if (p_told.echo != 0 && p_told.echo + p_told.echo_held <= timer_ticks) {
			there.round_trip = std::min(there.round_trip, timer_ticks - p_told.echo - p_told.echo_held);
		}
		if (p_told.clock != 0) {
			int64_t ahead = (int64_t)(timer_ticks - p_told.clock);
			there.timer_ahead_lately = std::min(there.timer_ahead_lately.value_or(ahead), ahead);
			there.timer_ahead = std::min(there.timer_ahead.value_or(ahead), ahead);
			if (++there.clocks_heard % CLOCKS_HEARD == 0) {
				there.timer_ahead = there.timer_ahead_lately;
				there.timer_ahead_lately.reset();
			}
		}
	}
	// Which tick of this island the newest one heard of another was: the viewers here are told of its people in ticks of
	// this island, and never of a tick that is still to come. A later tick there is a later one here.
	void show_at(IslandAbroad& r_there) const {
		if (r_there.newest.second == r_there.shown_at.first || r_there.clock == 0) {
			return;
		}
		int64_t way = r_there.round_trip == NOT_MEASURED ? 0 : (int64_t)(r_there.round_trip / 2);
		int64_t ago = (int64_t)(timer_ticks - r_there.clock) - r_there.timer_ahead.value_or(0) + way;
		uint64_t here = tick - std::min<uint64_t>(tick, (uint64_t)std::max<int64_t>(ago, 0));
		r_there.shown_at = { r_there.newest.second, std::min(tick, std::max(here, r_there.shown_at.second + 1)) };
	}
	// Somebody of another island as this one's viewers are told of them.
	static PersonThere in_ticks_of_here(IslandAbroad const& p_there, PersonThere p_person, uint64_t p_tick) {
		int64_t later = (int64_t)(p_person.person.avatar.tick - p_there.shown_at.first);
		uint64_t here = std::min(p_tick, (uint64_t)std::max<int64_t>((int64_t)p_there.shown_at.second + later, 1));
		netphys::player::Avatar& avatar = p_person.person.avatar;
		avatar.tick = here;
		avatar.hlc = stamp_of(here, 0);
		avatar.crossings = (uint32_t)p_person.visit;
		for (netphys::player::TrackedPart& part : p_person.person.parts) {
			part.tick = here;
			part.hlc = avatar.hlc;
		}
		return p_person;
	}
	// Somebody of another island as they are p_ahead ticks after its holder last spoke: as they were last told to go.
	static PersonThere stepped_on(IslandAbroad const& p_there, PersonThere p_person, uint64_t p_ahead) {
		netphys::player::Avatar& avatar = p_person.person.avatar;
		uint64_t to = p_there.newest.second + p_ahead;
		if (p_person.epoch != p_there.newest.first) {
			return p_person;
		}
		if (avatar.tick < to) {
			avatar.root = netphys::intents::stepped(avatar.root, avatar.velocity, to - avatar.tick);
			avatar.tick = to;
			avatar.hlc = stamp_of(to, 0);
		}
		p_person.tick = avatar.tick;
		return p_person;
	}
	// Somebody whose island is silent: they went on for as long as a MOVE is held.
	static PersonThere standing(IslandAbroad const& p_there, PersonThere const& p_person) {
		PersonThere person = stepped_on(p_there, p_person, netphys::player::MOVE_HELD_TICKS);
		person.person.avatar.velocity = {};
		person.person.avatar.parts = 0;
		person.person.parts.clear();
		return person;
	}
	// A person as the newest of their visits to another island has them.
	PersonThere const* person_abroad(uint32_t p_player) const {
		PersonThere const* newest = nullptr;
		for (std::pair<const uint32_t, IslandAbroad> const& island : abroad) {
			std::map<uint32_t, PersonThere>::const_iterator there = island.second.people.find(p_player);
			if (there != island.second.people.end() && (newest == nullptr || newest->visit < there->second.visit)) {
				newest = &there->second;
			}
		}
		return newest;
	}
	uint64_t visit_of(uint32_t p_player) const {
		uint64_t visit = 0;
		for (std::pair<const uint64_t, Bound> const& entry : bound) {
			visit = entry.second.player == p_player ? std::max(visit, entry.second.visit) : visit;
		}
		return visit;
	}
	// Whoever has gone on to another island is spoken for by its holder from here on.
	void hand_over() {
		if (state != State::held) {
			return;
		}
		for (std::map<uint64_t, Bound>::iterator entry = bound.begin(); entry != bound.end();) {
			PersonThere const* there = person_abroad(entry->second.player);
			if (there == nullptr || there->visit <= entry->second.visit) {
				++entry;
				continue;
			}
			if (defects != nullptr && defects->handed_over_never) {
				defects->took_effect("handed_over_never");
				++entry;
				continue;
			}
			players.closed(entry->first);
			entry = bound.erase(entry);
		}
	}
	void stand_at(uint32_t p_player, netphys::player::Place const& p_place) {
		std::map<uint32_t, netphys::people::People::Person>::iterator person = players.people.find(p_player);
		if (person == players.people.end()) {
			players.places[p_player] = p_place;
		} else {
			person->second.line = netphys::people::Timeline(p_place, person->second.line.tick());
		}
		players.moved.insert(p_player);
	}
	// Somebody whose first MOVE here has come goes on from where the other island had them last.
	void enter_from_abroad(uint32_t p_player) {
		PersonThere const* there = players.people.contains(p_player) ? nullptr : person_abroad(p_player);
		if (there == nullptr || there->visit >= visit_of(p_player)) {
			return;
		}
		if (defects != nullptr && defects->crossing_forgets_place) {
			defects->took_effect("crossing_forgets_place");
			players.places.erase(p_player);
			return;
		}
		IslandAbroad const& island = abroad.at(there->person.avatar.zone);
		uint64_t since = std::min(timer_ticks - island.heard_at, netphys::player::MOVE_HELD_TICKS);
		uint64_t way = island.round_trip == NOT_MEASURED ? 0 : island.round_trip / 2;
		stand_at(
		    p_player,
		    stepped_on(island, *there, since + std::min(way, netphys::player::MOVE_HELD_TICKS)).person.avatar.root);
	}
	// What another holder is to be told of this island's people now.
	std::vector<PersonThere> people_to_tell(NeighbourReading const& p_to,
	                                        std::vector<PersonThere> const& p_here,
	                                        std::vector<netphys::vischeck::Point> const& p_theirs) {
		HolderTold& holder = holders_told[p_to.zone];
		std::pair<uint64_t, uint64_t> lease{ p_to.lease_owner, p_to.lease_epoch };
		if (holder.lease != lease) {
			holder = HolderTold{ lease, {} };
		}
		std::vector<PersonThere> told;
		std::set<uint32_t> here;
		for (PersonThere const& person : p_here) {
			netphys::player::Avatar const& avatar = person.person.avatar;
			here.insert(avatar.player);
			HolderTold::Person& known = holder.people[avatar.player];
			known.visit = person.visit;
			known.left_at.reset();
			bool wrong = known.told.look(0, netphys::intents::State{ avatar, epoch }, timer_ticks);
			if (wrong || (!person.person.parts.empty() &&
			              near_any(p_theirs, netphys::people::point_of_root(avatar.root), PARTS_TOLD_MICROMETRES))) {
				told.push_back(person);
			}
		}
		std::erase_if(holder.people, [&](std::pair<const uint32_t, HolderTold::Person>& p_known) {
			if (here.contains(p_known.first)) {
				return false;
			}
			HolderTold::Person& known = p_known.second;
			PersonThere const* there = person_abroad(p_known.first);
			if (there != nullptr && there->visit > known.visit) {
				return true; // in another island, whose holder speaks for them
			}
			if (!known.left_at.has_value()) {
				known.left_at = timer_ticks;
			}
			if (timer_ticks > *known.left_at + netphys::intents::LEFT_TOLD_STEPS) {
				return true;
			}
			netphys::intents::State state = known.told.last();
			state.avatar.velocity = {};
			state.avatar.parts = netphys::player::PARTS_LEFT;
			state.avatar.tick = tick;
			state.avatar.hlc = stamp_of(tick, 0);
			if (known.told.look(0, state, timer_ticks)) {
				if (defects != nullptr && defects->leaving_unsaid) {
					defects->took_effect("leaving_unsaid");
				} else {
					told.push_back(PersonThere{ PersonSeen{ state.avatar, {} }, known.visit, epoch, tick, 0 });
				}
			}
			return false;
		});
		return told;
	}
	// What this island has, to the holder of every other: on each tick the cubes near anybody or anything of theirs,
	// and all of them by turns, and at once to a holder that has never had them; and of people what it does not know.
	void tell_islands(std::vector<Action>& r_actions) {
		if (!stepped || shown_epoch != epoch) {
			return;
		}
		std::vector<PersonThere> here;
		for (PersonSeen const& person : people_now) {
			here.push_back(PersonThere{ person, visit_of(person.avatar.player), epoch, tick, 0 });
		}
		for (NeighbourReading const& reading : neighbours) {
			if (reading.lease_owner == 0 || reading.lease_owner == owner) {
				continue;
			}
			std::pair<uint64_t, uint64_t>& last = whole_told[reading.zone];
			Action action = plain(ActionKind::tell_island);
			action.to = reading;
			IslandTold& told = action.told;
			told = IslandTold{ zone, owner, epoch, tick, false, timer_ticks, 0, 0, {}, {} };
			std::map<uint32_t, IslandAbroad>::const_iterator heard = abroad.find(reading.zone);
			if (heard != abroad.end() && heard->second.clock != 0) {
				told.echo = heard->second.clock;
				told.echo_held = timer_ticks - heard->second.heard_at;
			}
			told.whole = last.first != reading.lease_owner ||
			             netphys::sight::turn_since(last.second, tick, WHOLE_ISLAND_EVERY_TICKS, reading.zone);
			if (told.whole) {
				last = { reading.lease_owner, tick };
			}
			std::vector<netphys::vischeck::Point> theirs = places_abroad(reading.zone);
			std::set<uint32_t> sent_already; // with the state of this tick that send_shown sends
			for (Action const& other : r_actions) {
				if (other.kind == ActionKind::send_shown && other.to.zone == reading.zone) {
					for (CubeState const& cube : other.state.cubes) {
						sent_already.insert(cube.pose.gid);
					}
				}
			}
			for (std::pair<const uint32_t, CubeState> const& entry : shown) {
				if (told.whole || (!sent_already.contains(entry.first) &&
				                   near_any(theirs, place_of(entry.second), TOLD_EVERY_TICK_MICROMETRES))) {
					told.cubes.push_back(entry.second);
				}
			}
			if (defects != nullptr && defects->people_untold) {
				if (!here.empty()) {
					defects->took_effect("people_untold");
				}
			} else {
				told.people = people_to_tell(reading, here, theirs);
			}
			r_actions.push_back(std::move(action)); // with nothing in it, it still says that the island goes on
		}
	}
	// Where everybody and everything of another island is, as far as it was heard.
	std::vector<netphys::vischeck::Point> places_abroad(uint32_t p_zone) const {
		std::vector<netphys::vischeck::Point> places;
		std::map<uint32_t, IslandAbroad>::const_iterator island = abroad.find(p_zone);
		if (island == abroad.end()) {
			return places;
		}
		for (std::pair<const uint32_t, CubeThere> const& cube : island->second.cubes) {
			places.push_back(place_of(cube.second.cube));
		}
		if (defects != nullptr && defects->near_by_cubes_alone) {
			if (!island->second.people.empty()) {
				defects->took_effect("near_by_cubes_alone");
			}
			return places;
		}
		for (std::pair<const uint32_t, PersonThere> const& person : island->second.people) {
			places.push_back(
			    netphys::people::point_of_root(stepped_on(island->second, person.second, 0).person.avatar.root));
		}
		return places;
	}
	static bool near_any(std::vector<netphys::vischeck::Point> const& p_places,
	                     netphys::vischeck::Point const& p_place,
	                     int64_t p_micrometres) {
		return std::any_of(p_places.begin(), p_places.end(), [&](netphys::vischeck::Point const& p_other) {
			return netphys::vischeck::withinUm(p_other, p_place, p_micrometres);
		});
	}
	static netphys::vischeck::Point place_of(CubeState const& p_cube) {
		return netphys::vischeck::Point{ p_cube.pose.posUm[0], p_cube.pose.posUm[1], p_cube.pose.posUm[2] };
	}
	CubeState state_of(Cube const& p_cube) const {
		return CubeState{ p_cube.known ? p_cube.controller : 0, p_cube.pose, p_cube.built };
	}
	// By what a shown row holds.
	static bool shown_alike(CubeState const& p_one, CubeState const& p_other) {
		if (p_one.controller != p_other.controller || p_one.built != p_other.built) {
			return false;
		}
		for (int axis = 0; axis < 3; axis++) {
			if (p_one.pose.posUm[axis] != p_other.pose.posUm[axis] || p_one.pose.vel[axis] != p_other.pose.vel[axis] ||
			    p_one.pose.rot[axis] != p_other.pose.rot[axis]) {
				return false;
			}
		}
		return true;
	}
	// What the tick that is about to be delivered shows, held against what the tick before showed.
	void show() {
		bool new_holder = shown_epoch != epoch;
		shown_epoch = epoch;
		std::map<uint32_t, CubeState> now_shown;
		for (std::pair<const uint32_t, Cube> const& entry : cubes) {
			CubeState cube = state_of(entry.second);
			if (entry.second.posed) {
				std::map<uint32_t, CubeState>::const_iterator before = shown.find(entry.first);
				if (before == shown.end() || !shown_alike(before->second, cube)) {
					shown_changed.insert(entry.first);
				}
				if (new_holder || before == shown.end() ||
				    micrometres_between(before->second.pose.posUm, cube.pose.posUm) >
				        (double)WALKED_MOST_MICROMETRES_A_TICK) {
					jumped_at[entry.first] = tick;
				}
				now_shown[entry.first] = cube;
			}
		}
		for (std::pair<const uint32_t, CubeState> const& entry : shown) {
			if (!now_shown.contains(entry.first)) {
				shown_changed.insert(entry.first);
			}
		}
		shown = std::move(now_shown);
	}
	// The party's point for the period the tick is in, by each jump it has not made yet.
	void move_party() {
		if (defects != nullptr && defects->party_every_ticks != 0) {
			party_every_ticks = defects->party_every_ticks; // a test's shorter period
		}
		uint64_t period = (tick - party_counts_from) / party_every_ticks;
		while (party_period < period) {
			party_period++;
			uint64_t draw_period = party_period;
			if (defects != nullptr && defects->party_off_schedule) {
				draw_period += 1000; // planted: another period's draw
				defects->took_effect("party_off_schedule");
			}
			party_point = party_schedule::step(
			    party_seed, draw_period, party_point, party_schedule::MAX_JUMP_UM, party_schedule::BOUND_UM);
			party_moved = true;
		}
	}
	Action announce() const {
		Action action;
		action.kind = ActionKind::announce;
		action.party_period = party_period;
		action.party_point = party_point;
		action.party_next_tick = party_counts_from + (party_period + 1) * party_every_ticks;
		action.tick = tick;
		return action;
	}
	Action beat() const {
		Action action;
		action.kind = ActionKind::beat;
		action.heartbeat.zone = zone;
		action.heartbeat.owner = owner;
		action.heartbeat.epoch = epoch;
		action.heartbeat.tick = tick;
		action.heartbeat.durableTick = committed_tick;
		action.tick = timer_ticks; // for a measurement: the tick periods this holder has seen
		action.spans_waited = spans_waited;
		action.idle_at_bound = idle_at_bound;
		action.pushes_moved = moved;
		action.pushes_behind = pushes_behind;
		action.most_waiting = most_waiting;
		action.oldest_begun = oldest_begun;
		return action;
	}
	Action deliver() const {
		Action action;
		action.kind = ActionKind::deliver;
		action.epoch = epoch;
		action.tick = tick;
		action.committed_tick = committed_tick;
		for (std::pair<const uint64_t, Bound> const& entry : bound) {
			action.players.push_back({ entry.first, entry.second.player });
		}
		for (std::pair<const uint32_t, Cube> const& entry : cubes) {
			if (entry.second.posed) {
				action.cubes.push_back(state_of(entry.second));
			}
		}
		action.people = people_now;
		action.neighbours = neighbours;
		for (std::pair<const uint32_t, NeighbourLive> const& entry : live) {
			action.live.push_back(entry.second);
		}
		action.abroad = abroad;
		for (std::pair<const uint32_t, IslandAbroad>& island : action.abroad) {
			std::erase_if(island.second.people, [this](std::pair<const uint32_t, PersonThere> const& p_known) {
				if (defects != nullptr && defects->handed_over_never) {
					return false; // planted: whoever speaks of them is handed on
				}
				bool here = std::any_of(people_now.begin(), people_now.end(), [&p_known](PersonSeen const& p_person) {
					return p_person.avatar.player == p_known.first;
				});
				return here || person_abroad(p_known.first)->visit != p_known.second.visit;
			});
			bool silent = timer_ticks > island.second.heard_at + netphys::player::MOVE_HELD_TICKS;
			for (std::pair<const uint32_t, PersonThere>& person : island.second.people) {
				person.second =
				    silent ? standing(island.second, person.second) : stepped_on(island.second, person.second, 0);
				person.second = in_ticks_of_here(island.second, person.second, tick);
			}
		}
		return action;
	}
	void stop(std::vector<Action>& r_actions) {
		state = State::stopped;
		cubes.clear();
		pending_actions.clear();
		pending_loads.clear();
		bound.clear();
		players = netphys::people::People{};
		abroad.clear();
		arrived_told.clear();
		loads_after_commit.clear();
		loads_after_next_commit.clear();
		begun.reset();
		unknown_until_commit.clear();
		unknown_until_next_commit.clear();
		r_actions.push_back(plain(ActionKind::fenced));
	}

	// A committed build is in the island from the tick after the event that says it committed.
	void place(BuildCommand const& p_build) {
		Cube& cube = cubes[p_build.gid];
		cube.known = true;
		cube.posed = true;
		cube.built = true;
		cube.pose = netphys::EntityPacket{};
		cube.pose.gid = p_build.gid;
		cube.pose.classOwner = (uint32_t)netphys::CLASS_PROP << 24;
		cube.pose.subIndex = zone;
		for (int axis = 0; axis < 3; axis++) {
			cube.pose.posUm[axis] = p_build.position[axis];
		}
	}

	void ended(const Event& p_event) {
		if (p_event.outcome == ANSWER_UNKNOWN && begun.has_value()) {
			unknown_until_commit.push_back(*begun);
		}
		begun.reset();
	}

	// What an action is told that is not taken now. "Busy" says that nothing of it can land, so it is not said while
	// an earlier copy waits, is in its transaction, or ended with nothing known.
	int not_taken(PendingAction const& p_asked) const {
		if (begun.has_value() && begun->same_as(p_asked)) {
			return ANSWER_PENDING;
		}
		for (PendingAction const& waiting : pending_actions) {
			if (waiting.same_as(p_asked)) {
				return ANSWER_PENDING;
			}
		}
		for (std::vector<PendingAction> const* unknown : { &unknown_until_commit, &unknown_until_next_commit }) {
			for (PendingAction const& earlier : *unknown) {
				if (earlier.same_as(p_asked)) {
					return ANSWER_PENDING;
				}
			}
		}
		return ANSWER_BUSY;
	}

	void take_build(const Event& p_event, std::vector<Action>& r_actions) {
		if (p_event.build_command.zone != zone || !of_its_session(p_event.session, p_event.build_command.player)) {
			r_actions.push_back(reply(p_event.session, ANSWER_ERROR, p_event.build_command.gid));
			return;
		}
		PendingAction pending;
		pending.session = p_event.session;
		pending.is_build = true;
		pending.build_command = p_event.build_command;
		if (state != State::held || quiet() || pending_actions.size() >= PENDING_ACTIONS_MOST) {
			r_actions.push_back(reply(p_event.session, not_taken(pending), p_event.build_command.gid));
			return;
		}
		if (defects != nullptr && defects->build_shown_before_commit) {
			if (!cubes[p_event.build_command.gid].built) {
				built_early.insert(p_event.build_command.gid);
			}
			place(p_event.build_command); // planted: seen before it is committed
		}
		for (PendingAction const& waiting : pending_actions) {
			if (waiting.session == p_event.session && waiting.is_build &&
			    waiting.build_command.gid == p_event.build_command.gid) {
				return;
			}
		}
		wait_in_line(pending);
	}

	// A HELLO for this island, while it is held, makes or resumes a session in a transaction. Any other is sent on:
	// the shell reads whose the zone is and says so.
	void take_hello(const Event& p_event, std::vector<Action>& r_actions) {
		bool here = state == State::held && p_event.session_command.zone == zone;
		bool planted = defects != nullptr && defects->wrong_zone_served && state == State::held;
		if (!here && !planted) {
			Action action = plain(ActionKind::redirect);
			action.session = p_event.session;
			action.session_command = p_event.session_command;
			r_actions.push_back(action);
			return;
		}
		if (!here) {
			defects->took_effect("wrong_zone_served");
		}
		std::map<uint64_t, Bound>::const_iterator known = bound.find(p_event.session);
		if (known != bound.end() &&
		    (p_event.session_command.token == 0 || p_event.session_command.token == known->second.token)) {
			// Said again because the welcome was lost.
			Action action = plain(ActionKind::welcome);
			action.session = p_event.session;
			action.session_command = SessionCommand{ zone, known->second.player, known->second.token };
			r_actions.push_back(action);
			return;
		}
		PendingAction pending;
		pending.session = p_event.session;
		pending.is_greet = true;
		pending.session_command = p_event.session_command;
		if (quiet() || pending_actions.size() >= PENDING_ACTIONS_MOST) {
			r_actions.push_back(reply(p_event.session, not_taken(pending), 0)); // not now: it says HELLO again
			return;
		}
		for (PendingAction const& waiting : pending_actions) {
			if (waiting.is_greet && waiting.session == p_event.session) {
				return;
			}
		}
		wait_in_line(pending);
	}

	// What a connection sends is taken only when it has been welcomed, and only as its session's player. The
	// player number it writes must be the session's.
	bool of_its_session(uint64_t p_session, uint32_t p_written) const {
		std::map<uint64_t, Bound>::const_iterator known = bound.find(p_session);
		if (known == bound.end()) {
			return false;
		}
		if (known->second.player != p_written && defects != nullptr && defects->written_player_accepted) {
			defects->took_effect("written_player_accepted");
			return true;
		}
		return known->second.player == p_written;
	}

	// Whether what a person does with their body is taken: here, now, and as their connection's player.
	bool may_act(uint64_t p_session, uint32_t p_zone, uint32_t p_player) {
		if (p_zone != zone || !of_its_session(p_session, p_player)) {
			refused++;
			return false;
		}
		if (state != State::held || quiet()) {
			held_back++;
			return false;
		}
		return true;
	}

	// The answer to an entering names the overlay where an answer names a cube, and repeats the entering's identity.
	static Action enter_answer(const Event& p_event, int p_outcome) {
		Action action = reply(p_event.session, p_outcome, p_event.enter_command.overlay);
		action.identified = true;
		action.request_identity = p_event.enter_command.identity;
		return action;
	}

	// The answer to an entering names the overlay where an answer names a cube.
	void take_enter(const Event& p_event, std::vector<Action>& r_actions) {
		if (p_event.enter_command.zone != zone || !of_its_session(p_event.session, p_event.enter_command.player)) {
			r_actions.push_back(enter_answer(p_event, ANSWER_ERROR));
			return;
		}
		PendingAction pending;
		pending.session = p_event.session;
		pending.is_enter = true;
		pending.enter_command = p_event.enter_command;
		if (state != State::held || quiet() || pending_actions.size() >= PENDING_ACTIONS_MOST) {
			r_actions.push_back(enter_answer(p_event, not_taken(pending)));
			return;
		}
		for (PendingAction const& waiting : pending_actions) {
			if (waiting.session == p_event.session && waiting.is_enter &&
			    waiting.enter_command == p_event.enter_command) {
				return;
			}
		}
		wait_in_line(pending);
	}

	void take_like(const Event& p_event, std::vector<Action>& r_actions) {
		if (p_event.like_command.zone != zone || !of_its_session(p_event.session, p_event.like_command.giver)) {
			r_actions.push_back(reply(p_event.session, ANSWER_ERROR, p_event.like_command.gid));
			return;
		}
		PendingAction pending;
		pending.session = p_event.session;
		pending.is_like = true;
		pending.like_command = p_event.like_command;
		if (state != State::held || quiet() || pending_actions.size() >= PENDING_ACTIONS_MOST) {
			r_actions.push_back(reply(p_event.session, not_taken(pending), p_event.like_command.gid));
			return;
		}
		if (defects != nullptr && defects->like_acknowledged_before_commit) {
			// planted: the giver is told before anything is committed
			r_actions.push_back(reply(p_event.session, ANSWER_COMMITTED, p_event.like_command.gid));
			defects->took_effect("like_acknowledged_before_commit");
		}
		for (PendingAction const& waiting : pending_actions) {
			if (waiting.session == p_event.session && waiting.is_like && waiting.like_command == p_event.like_command) {
				return;
			}
		}
		wait_in_line(pending);
	}

	void take_request(const Event& p_event, std::vector<Action>& r_actions) {
		if (p_event.request.zone != zone || !of_its_session(p_event.session, p_event.request.player)) {
			r_actions.push_back(answer(p_event, ANSWER_ERROR));
			return;
		}
		bool full = pending_actions.size() >= PENDING_ACTIONS_MOST ||
		            (defects != nullptr && defects->actions_to_hold > 0 && applying);
		PendingAction pending;
		pending.session = p_event.session;
		pending.request = p_event.request;
		pending.identified = p_event.identified;
		pending.request_identity = p_event.request_identity;
		if (state != State::held || quiet() || full) {
			not_settled(p_event, not_taken(pending), r_actions);
			return;
		}
		// A request that is already waiting in the lane isn't queued again: the one that waits will be answered,
		// and a connection that asks faster than the lane runs must not fill it for everyone.
		for (PendingAction const& waiting : pending_actions) {
			if (waiting.session == p_event.session && !waiting.is_build && !waiting.is_like && !waiting.is_enter &&
			    !waiting.is_greet && !waiting.is_part && waiting.request.action == p_event.request.action &&
			    waiting.request.gid == p_event.request.gid && waiting.identified == p_event.identified &&
			    waiting.request_identity == p_event.request_identity) {
				return;
			}
		}
		wait_in_line(pending);
	}

	void wait_in_line(PendingAction& p_pending) {
		p_pending.waits_since = timer_ticks;
		pending_actions.push_back(p_pending);
		most_waiting = std::max(most_waiting, (uint64_t)pending_actions.size());
	}

	// An action that has waited its age isn't begun. It is answered as one that finds the queue full. The first in
	// the queue has waited longest.
	void refuse_aged(std::vector<Action>& r_actions) {
		while (!pending_actions.empty() &&
		       timer_ticks - pending_actions.front().waits_since >= ACTION_AGE_MOST_MILLISECONDS * TICK_HZ / 1000) {
			if (defects != nullptr && defects->action_age_unbounded) {
				defects->took_effect("action_age_unbounded");
				return;
			}
			PendingAction const& aged = pending_actions.front();
			Event refused;
			refused.session = aged.session;
			refused.request = aged.request;
			refused.gid = aged.request.gid;
			refused.identified = aged.identified;
			refused.request_identity = aged.request_identity;
			refused.enter_command = aged.enter_command;
			if (aged.is_enter) {
				r_actions.push_back(enter_answer(refused, ANSWER_BUSY));
			} else if (aged.is_build || aged.is_like || aged.is_greet) {
				uint32_t gid = aged.is_build ? aged.build_command.gid : aged.is_like ? aged.like_command.gid : 0;
				r_actions.push_back(reply(aged.session, ANSWER_BUSY, gid));
			} else if (!aged.is_part) {
				not_settled(refused, ANSWER_BUSY, r_actions);
			}
			pending_actions.pop_front();
			aged_out++;
		}
	}

	void take_push(const Event& p_event) {
		const netphys::EntityPacket& pushed = p_event.packet;
		// A client echoes the zone it was sent in sub_index, and one that was never sent it leaves 0.
		if ((pushed.classOwner >> 24) != netphys::CLASS_PROP || (pushed.subIndex != zone && pushed.subIndex != 0)) {
			return;
		}
		if (!of_its_session(p_event.session, pushed.classOwner & 0xffffff)) {
			refused++;
			return;
		}
		// A push that comes while the tick waits at the durability bound still moves the cube: the tick that is
		// delivered when a commit lands has the newest pose. The bound is on ticks not committed, not on pushes, so
		// an island whose commits are slow runs slow and does not go deaf.
		if (state != State::held || quiet()) {
			held_back++;
			return;
		}
		// The holder has every cube the rows have, from when it took the island. A cube it does not have has no rows
		// and nobody holds it: a push for it makes no entry and asks nothing of the database.
		std::map<uint32_t, Cube>::iterator found = cubes.find(pushed.gid);
		if (found == cubes.end()) {
			refused++;
			if (defects != nullptr && defects->unknown_cubes_read) {
				defects->took_effect("unknown_cubes_read");
				cubes[pushed.gid].loading = true;
				pending_loads.push_back(pushed.gid);
			}
			return;
		}
		Cube& cube = found->second;
		if (cube.releasing) {
			return; // the release in flight names the place
		}
		if (!cube.known) {
			return; // what became of its action is being read
		}
		uint32_t player = pushed.classOwner & 0xffffff;
		bool unchecked = defects != nullptr && defects->holder_unchecked;
		if ((player == 0 || cube.controller != player) && !unchecked) {
			refused++;
			return;
		}
		if (player == 0 || cube.controller != player) {
			defects->took_effect("holder_unchecked");
		}
		// Datagrams come late and out of order. An older pose is not put over a newer one. Two pushes may have one
		// tick, the last of a hold among them, and are taken as they come. A sender with no tick writes 0 in every
		// push.
		uint64_t pushed_tick = 0;
		for (size_t index = 0; index < PROP_TICK_BYTES; index++) {
			pushed_tick |= (uint64_t)pushed.payload[PROP_TICK_IN_PAYLOAD + index] << (8 * index);
		}
		uint64_t& newest_tick = bound[p_event.session].newest_push[pushed.gid];
		if (pushed_tick < newest_tick) {
			pushes_behind++;
			if (defects == nullptr || !defects->push_order_unchecked) {
				return;
			}
			defects->took_effect("push_order_unchecked");
		}
		newest_tick = std::max(newest_tick, pushed_tick);
		cube.pose = pushed;
		// The sender's tick is not the island's, and no viewer is sent it.
		std::fill_n(cube.pose.payload.begin() + PROP_TICK_IN_PAYLOAD, PROP_TICK_BYTES, (uint8_t)0);
		cube.pose.classOwner = ((uint32_t)netphys::CLASS_PROP << 24) | player;
		cube.pose.subIndex = zone;
		cube.posed = true;
		cube.dirty = true;
		moved++;
	}

	// The island's one transaction: the write-behind commit when it is due, then the read of a cube this holder
	// does not know, then an action.
	void start_next(std::vector<Action>& r_actions) {
		if (state != State::held || in_flight) {
			return;
		}
		// A commit and an action take turns, so that slow commits do not keep an action waiting for ever.
		bool others_wait = !pending_actions.empty() || !pending_loads.empty();
		// A release is committed with the pose its cube has, so that a cube that was let go has a committed place
		// and that place is where it was shown. A span that was sent and is not known to have landed could land
		// after the release and put an older pose over it, so a release waits for that span, and the span does not
		// wait its turn behind the release.
		bool release_waits = !pending_actions.empty() && !pending_actions.front().is_build &&
		                     !pending_actions.front().is_like && !pending_actions.front().is_enter &&
		                     pending_actions.front().request.action == netphys::OP_RELEASE && attempt.has_value();
		if (release_waits && pending_loads.empty()) {
			others_wait = false;
		}
		if (ticks_since_commit_started >= TICKS_BETWEEN_COMMITS && !(committed_last && others_wait) &&
		    !waits_for_bound()) {
			committed_last = true;
			ticks_since_commit_started = 0;
			if (!attempt.has_value()) {
				Attempt made;
				made.party_moved = party_moved;
				made.party_period = party_period;
				made.party_point = party_point;
				party_moved = false;
				made.first_sent_at = clock;
				made.first_sent_in_period = timer_ticks;
				spans_waited += span_waited_ticks > 0 ? 1 : 0;
				made.span.sequence = sequence + 1;
				made.span.first_tick = committed_tick < tick ? committed_tick + 1 : tick;
				made.span.last_tick = tick;
				made.span.shown_epoch = shown_epoch;
				for (uint32_t gid : shown_changed) {
					std::map<uint32_t, CubeState>::const_iterator cube = shown.find(gid);
					made.shown_changes.push_back(cube == shown.end() ? ShownChange{ gid, false, CubeState{} }
					                                                 : ShownChange{ gid, true, cube->second });
				}
				shown_changed.clear();
				made.roots = players.take_moved();
				for (std::pair<const uint32_t, Cube>& entry : cubes) {
					if (entry.second.dirty) {
						entry.second.dirty = false;
						made.poses.push_back(entry.second.pose);
					}
				}
				attempt = std::move(made);
			}
			Action action;
			action.kind = ActionKind::commit;
			action.epoch = epoch;
			action.sequence = sequence;
			action.resend = attempt->sent;
			action.span = attempt->span;
			action.poses = attempt->poses;
			action.shown_changes = attempt->shown_changes;
			action.roots = attempt->roots;
			action.party_moved = attempt->party_moved;
			action.party_period = attempt->party_period;
			action.party_point = attempt->party_point;
			in_flight = true;
			r_actions.push_back(std::move(action));
			return;
		}
		committed_last = false;
		// The read of a cube goes before an action. Only an action that ended unknown asks for one, so there are never
		// more reads than actions; until it is done every push for that cube is dropped, and a stream of requests must
		// not keep it waiting.
		if (!pending_loads.empty()) {
			Action action;
			action.kind = ActionKind::load;
			action.gid = pending_loads.front();
			pending_loads.pop_front();
			in_flight = true;
			r_actions.push_back(std::move(action));
			return;
		}
		if (!pending_actions.empty() && !release_waits) {
			Action action;
			PendingAction const& front = pending_actions.front();
			action.kind = front.is_greet   ? ActionKind::greet
			              : front.is_part  ? ActionKind::part
			              : front.is_build ? ActionKind::build
			              : front.is_like  ? ActionKind::like
			              : front.is_enter ? ActionKind::enter
			                               : ActionKind::apply;
			action.session_command = front.session_command;
			std::map<uint64_t, Bound>::const_iterator known = bound.find(front.session);
			action.token = known == bound.end() ? 0 : known->second.token;
			action.like_command = pending_actions.front().like_command;
			action.enter_command = pending_actions.front().enter_command;
			action.party_period = party_period;
			action.session = pending_actions.front().session;
			action.request = pending_actions.front().request;
			action.identified = pending_actions.front().identified;
			action.request_identity = pending_actions.front().request_identity;
			if (action.kind == ActionKind::apply && action.request.action == netphys::OP_RELEASE) {
				std::map<uint32_t, Cube>::iterator found = cubes.find(action.request.gid);
				Cube unknown;
				Cube& cube = found == cubes.end() ? unknown : found->second;
				bool planted = defects != nullptr && defects->release_without_pose;
				if (cube.known && cube.posed && cube.controller == action.request.player && !planted) {
					cube.releasing = true;
					action.poses.push_back(cube.pose);
				} else if (planted && cube.known && cube.controller == action.request.player && cube.dirty) {
					released_unposed.insert(action.request.gid);
				}
			}
			applying = action.kind == ActionKind::apply;
			if (front.is_greet) {
				greeting = front.session;
			}
			action.build_command = pending_actions.front().build_command;
			oldest_begun = std::max(oldest_begun, timer_ticks - pending_actions.front().waits_since);
			action.tick = tick;
			action.epoch = epoch;
			begun = front;
			pending_actions.pop_front();
			in_flight = true;
			r_actions.push_back(std::move(action));
			return;
		}
		// With nothing else to do, the requests' rows that are past their age are removed, a batch at a time.
		if (ticks_since_sweep >= IDENTITY_SWEEP_TICKS) {
			ticks_since_sweep = 0;
			Action action = plain(ActionKind::sweep);
			action.epoch = epoch;
			in_flight = true;
			r_actions.push_back(std::move(action));
		}
	}
};

} // namespace island_authority

#endif
