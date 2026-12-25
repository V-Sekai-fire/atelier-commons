/*
 * island_relay.h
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

// What the recruited island authority and a test of it agree on: the island's numbers, the rows it writes
// behind, where its edge listens, and the defects a simulation may plant in it.
#ifndef FDBSERVER_ISLANDAUTHORITY_ISLAND_RELAY_H
#define FDBSERVER_ISLANDAUTHORITY_ISLAND_RELAY_H

#include "fdbserver/netphys/NetphysKeys.h"
#include "fdbserver/netphys/people_on_tick.h"
#include "fdbserver/netphys/sight_rings.h"
#include "flow/network.h"

#include <cmath>
#include <array>
#include <cstdint>
#include <limits>
#include <optional>
#include <string>
#include <map>
#include <string_view>
#include <vector>

namespace island_authority {

// One instance of the role holds one island: whichever of the zones it finds free. An instance that finds none
// stands by and keeps asking, so a zone whose holder is gone is taken when its lease has passed. The zones are the
// island_zone rows (fdbserver/netphys/island_zones.h). Where there are none they are 0 up to this count.
constexpr uint32_t ISLAND_ZONE_COUNT = 2;
// The zone a test of one island uses.
constexpr uint32_t ISLAND_ZONE = 0;

// The contract's numbers, each as layers/vsekaiCommons/design/core.json gives it, and each checked against that file
// by gates/scripts/check_island_numbers.py: a number here that is not the contract's fails the gate. The name in a
// comment's brackets is the number's place in core.json.
constexpr uint64_t TICK_HZ = 32; // [world.tick_hz]
constexpr double TICK_SECONDS = 1.0 / TICK_HZ;
// The island's tick never runs further than this past the last committed tick, so this much motion is the most a
// failover loses: 250 ms.
constexpr uint64_t DURABILITY_WINDOW_TICKS = 8; // [tick.durability_window_ticks]
// The most write-behind commits an island starts in a second. At 32 ticks a second that is one a tick.
constexpr uint64_t COMMITS_PER_SECOND_MOST = 32; // [tick.commits_per_second_max]
constexpr uint64_t TICKS_BETWEEN_COMMITS = TICK_HZ / COMMITS_PER_SECOND_MOST;
// How soon a dead holder's island may be taken. A commit renews it.
constexpr uint64_t LEASE_TERM_MILLISECONDS = 3000; // [tick.lease.term_ms]
// With no commit for the term less its margin the holder says nothing that claims authority: a second holder may
// be near.
constexpr uint64_t LEASE_MARGIN_MILLISECONDS = 750; // [tick.lease.margin_ms]
constexpr uint64_t QUIET_AFTER_MILLISECONDS = LEASE_TERM_MILLISECONDS - LEASE_MARGIN_MILLISECONDS;
constexpr uint64_t DURABILITY_WINDOW_MILLISECONDS = DURABILITY_WINDOW_TICKS * 1000 / TICK_HZ;
// The concentric halos (presence.md, "What every player sees"). Ring n reaches halo 0's radius times 4^n, and is read
// every 2 * 4^(n-1) ticks: 16, 4 and 1 a second for rings 1, 2 and 3. Within ring 1 the rows of a neighbouring island
// say who is near, and what either island has within ring 1 of the other is what the live exchange for halo 0 is
// about. gates/scripts/check_island_numbers.py asserts that nobody can cross a ring at the top speed between two
// readings of it.
constexpr int64_t HALO0_METRES = 50; // [vis.halo0_m]
constexpr int64_t RING_RADIUS_FACTOR = 4; // [vis.radius_factor]
constexpr uint64_t RING_RATE_FALLOFF = 4; // [vis.rate_falloff]
constexpr uint64_t HALO1_EVERY_TICKS = 2; // [vis.halo1_every_ticks]
constexpr int64_t HALO1_MICROMETRES = HALO0_METRES * 1000000 * RING_RADIUS_FACTOR;
// The contract names no last ring. This is the slowest a neighbour is read, every 16 s: past it an island is heard of
// when something of it jumps, and the reading only stands behind a message that was lost.
constexpr uint32_t RING_MOST = 5;
// The top speed, in micrometres in one step of the physics, and the steps in a second. A cube that moves further in a
// tick than that has jumped.
constexpr int64_t SPEED_MOST_MICROMETRES_A_STEP = 500000; // [packet.v_max_um_per_tick]
constexpr int64_t STEPS_A_SECOND = 64; // [world.physics_step_hz]
constexpr int64_t WALKED_MOST_MICROMETRES_A_TICK = SPEED_MOST_MICROMETRES_A_STEP * STEPS_A_SECOND / (int64_t)TICK_HZ;
// The whole island goes to every other holder this often, as often as what is beyond the last ring is sent to a viewer.
constexpr uint64_t WHOLE_ISLAND_EVERY_TICKS = netphys::sight::RING_EVERY_STEPS[netphys::sight::RING_LAST];
// What is this near anybody or anything of another island goes there on every tick: as far as a viewer keeps the ring
// within it, and what both can move while only the whole is told.
constexpr int64_t TOLD_EVERY_TICK_MICROMETRES = netphys::sight::RING_KEEP_UM[netphys::sight::RING_LAST - 1] +
                                                2 * (int64_t)WHOLE_ISLAND_EVERY_TICKS * WALKED_MOST_MICROMETRES_A_TICK;
// Within this of anybody or anything of another island, a person's tracked parts are told to its holder on every tick:
// halo 0, and what both walk in the 8 ticks between two whole tellings.
constexpr int64_t PARTS_TOLD_MICROMETRES =
    netphys::sight::RING_KEEP_UM[0] + 2 * (int64_t)WHOLE_ISLAND_EVERY_TICKS * WALKED_MOST_MICROMETRES_A_TICK;
// Of the people within halo 0 a viewer is sent the parts of the nearest, and whoever has them keeps them a little
// longer.
constexpr size_t PARTS_FOR_NEAREST = 32; // [players.parts_for_nearest]
constexpr size_t PARTS_KEPT_FOR_NEAREST = 40; // [players.parts_kept_for_nearest]
// Leaving is said. If every word of it is lost, the person is let go when their island has gone on speaking for this
// long without them: three keyframes and a little.
constexpr uint64_t PERSON_ABROAD_KEPT_TICKS = 100;
// Silence is not leaving. The people of an island whose holder has said nothing go on as they last went for as long as
// a MOVE is held, and then stand, until the next holder speaks or this long has passed: the lease's term, and time for
// another to take the island.
constexpr uint64_t SILENT_ISLAND_KEPT_TICKS = 5 * TICK_HZ;
// A jump is told to every neighbour for this many ticks, so that one lost message does not hide it.
constexpr uint64_t JUMP_TOLD_TICKS = 8;

// The ring that a distance falls in, from 1: what is in halo 0 is read as ring 1 is.
inline uint32_t ring_of(double p_micrometres) {
	double reaches = (double)HALO1_MICROMETRES;
	uint32_t ring = 1;
	for (; ring < RING_MOST && p_micrometres > reaches; ring++) {
		reaches *= (double)RING_RADIUS_FACTOR;
	}
	return ring;
}
inline uint64_t ring_every_ticks(uint32_t p_ring) {
	uint64_t ticks = HALO1_EVERY_TICKS;
	for (uint32_t ring = 1; ring < p_ring; ring++) {
		ticks *= RING_RATE_FALLOFF;
	}
	return ticks;
}
inline double micrometres_between(const int64_t p_one[3], const int64_t p_other[3]) {
	double squares = 0;
	for (int axis = 0; axis < 3; axis++) {
		double along = (double)p_one[axis] - (double)p_other[axis];
		squares += along * along;
	}
	return std::sqrt(squares);
}
// A neighbour's state is held this long after it last came, and is then dropped: as long as motion may be shown
// ahead of the rows.
constexpr uint64_t NEIGHBOUR_HELD_TICKS = DURABILITY_WINDOW_TICKS;
// Actions that wait for the island's one transaction. One more is refused as a conflict, which a client retries.
constexpr size_t PENDING_ACTIONS_MOST = 64; // [tick.action_queue.count_max]
constexpr int64_t ACTION_AGE_MOST_MILLISECONDS = 2000; // [tick.action_queue.age_max_ms]
// How often a holder with nothing else to do removes requests' rows that are past their age.
constexpr uint64_t IDENTITY_SWEEP_TICKS = 320;
// The party jumps every minute.
constexpr uint64_t PARTY_EVERY_TICKS = 1920; // [event.every_ticks]

// Every transaction of the island states how long it may take. A transaction that runs out of time may still
// land, so running out is never read as a failure: see commit_span and apply_action.
// A span's commit gives up inside the durability window and the lease's margin, so that a stalled one is abandoned
// before the lease can pass.
constexpr int64_t SPAN_COMMIT_TIMEOUT_MILLISECONDS = 200; // [tick.timeouts.span_commit_ms]
// An action waits no longer than it may wait in the queue.
constexpr int64_t ACTION_TIMEOUT_MILLISECONDS = 2000; // [tick.timeouts.action_ms]
// Taking an island, and reading back a cube, may use all that a transaction can live.
constexpr int64_t RESTORE_TIMEOUT_MILLISECONDS = 5000; // [tick.timeouts.restore_read_ms]

// Where the payload of a prop has its tick: byte 68 of the packet. On a push it is the sender's own tick, and 0
// from a sender that has none.
constexpr size_t PROP_TICK_IN_PAYLOAD = 6;
constexpr size_t PROP_TICK_BYTES = 8;

// A relayed cube's stamp: the island tick, and its place among the cubes relayed in that tick.
constexpr uint64_t stamp_of(uint64_t p_tick, uint64_t p_place) {
	return (p_tick << 16) | (p_place < 0xffff ? p_place : 0xffff);
}
constexpr uint64_t tick_of_stamp(uint64_t p_stamp) {
	return p_stamp >> 16;
}

// Until a node's endpoint is a row, the edge listens on the role's own address at a port made from its port, so
// two roles on one machine never share one.
inline uint16_t island_edge_port(NetworkAddress const& p_role) {
	return (uint16_t)(20000 + p_role.port % 20000);
}

// The session certificates under the simulator come from this seed and this time. A constant can only ever be a
// test's: outside the simulator the role opens an edge only when it is given a seed file, and takes the time
// from the wall clock.
constexpr int64_t SIMULATION_SESSION_TIME = 1700000000;
constexpr int64_t SIMULATION_SESSION_SECONDS = 86400;
inline const unsigned char* simulation_session_seed() {
	static const unsigned char seed[32] = { 'i', 's', 'l', 'a', 'n', 'd', '-', 'r', 'e', 'l', 'a',
		                                    'y', '-', 's', 'i', 'm', 'u', 'l', 'a', 't', 'i', 'o',
		                                    'n', '-', 's', 'e', 'e', 'd', '-', 'v', '1', 0 };
	return seed;
}

// An instance's endpoint row, in the shape netphysd writes: host:udpPort:discoveryPort:certHash. An edge with no
// discovery has the port 0, and one under the simulator has no hash to give.
inline std::string endpoint_value(NetworkAddress const& p_edge,
                                  uint16_t p_discovery_port = 0,
                                  std::string const& p_certificate_hash = std::string()) {
	return p_edge.toString() + ":" + std::to_string(p_discovery_port) + ":" + p_certificate_hash;
}
inline Optional<NetworkAddress> parse_endpoint(std::string const& p_value) {
	size_t hash = p_value.rfind(':');
	size_t discovery = hash == std::string::npos || hash == 0 ? std::string::npos : p_value.rfind(':', hash - 1);
	if (discovery == std::string::npos) {
		return Optional<NetworkAddress>();
	}
	return NetworkAddress::parseOptional(p_value.substr(0, discovery));
}

// The span a write-behind commit covered, beside the committed sequence it advanced. `shown_epoch` is the epoch of
// the holder that delivered `last_tick`: a holder that commits before its first tick renews its lease, and the rows
// still show the island as the holder before it had it. With the epoch, the tick names one delivered state.
struct CommittedSpan {
	uint64_t sequence = 0;
	uint64_t first_tick = 0;
	uint64_t last_tick = 0;
	uint64_t shown_epoch = 0;
};

inline std::string lease_key(uint32_t p_zone) {
	return netphys::keys::authKey(netphys::keys::LEASE_TAG, p_zone, 0);
}
inline std::string sequence_key(uint32_t p_zone) {
	return netphys::keys::authKey(netphys::keys::LEASE_STATE_TAG, p_zone, 0);
}
inline std::string span_key(uint32_t p_zone) {
	return netphys::keys::authKey(netphys::keys::LEASE_STATE_TAG, p_zone, 1);
}
constexpr uint8_t POSE_TAG = 10;
constexpr size_t POSE_BYTES = 36;
inline std::string pose_key(uint32_t p_zone, uint32_t p_gid) {
	return netphys::keys::authKey(POSE_TAG, p_zone, p_gid);
}
constexpr uint8_t CONTROLLER_TAG = 4;
inline std::string controller_key(uint32_t p_zone, uint32_t p_gid) {
	return netphys::keys::authKey(CONTROLLER_TAG, p_zone, p_gid);
}
// What the keys of one tag in one zone begin with: the tag's byte and the zone's four.
inline std::string zone_prefix(uint8_t p_tag, uint32_t p_zone) {
	return netphys::keys::authKey(p_tag, p_zone, 0).substr(0, 5);
}

inline std::string span_value(CommittedSpan const& p_span) {
	return netphys::keys::valueU64(p_span.sequence) + netphys::keys::valueU64(p_span.first_tick) +
	       netphys::keys::valueU64(p_span.last_tick) + netphys::keys::valueU64(p_span.shown_epoch);
}
inline std::optional<CommittedSpan> parse_span(std::string_view p_value) {
	if (p_value.size() < 24) {
		return std::nullopt;
	}
	return CommittedSpan{ netphys::keys::parseU64(p_value.substr(0, 8)),
		                  netphys::keys::parseU64(p_value.substr(8, 8)),
		                  netphys::keys::parseU64(p_value.substr(16, 8)),
		                  p_value.size() < 32 ? 0 : netphys::keys::parseU64(p_value.substr(24, 8)) };
}

// Defects a simulation plants to prove that a gate can fail, and the slowness it plants to prove that a gate
// gives the same verdict when the island is late. They are one process's memory, which under the simulator is
// every simulated process's; nothing sets them elsewhere.
struct PlantedDefects {
	bool relay_off = false; // no tick is delivered to anybody
	bool byes_unbounded = false; // a BYE is queued however many actions wait
	bool action_age_unbounded = false; // an action is begun however long it has waited
	bool holder_unchecked = false; // a push moves a cube whoever sent it
	bool push_order_unchecked = false; // a push that comes after a newer one puts its older pose over it
	bool grant_check_skipped = false; // a grab commits without asking the rules whether the player may
	bool connection_by_address = false; // a new connection is taken for the one before it at its address
	bool wrong_zone_served = false; // a connection that asks for another zone is welcomed and served here
	bool identity_not_scoped = false; // a request's row is under its player and not under its session
	bool written_player_accepted = false; // a request is taken as the player it writes, not as its session's
	bool stale_move_taken = false; // a MOVE moves its player however long ago it was taken
	bool part_without_sub_index = false; // a person's parts replace each other in the outbox
	bool avatar_beyond_halo = false; // a viewer is handed everybody, however far
	bool far_unseen = false; // nothing past halo 0 is sent to a viewer
	bool middle_ring_unseen = false; // what stands in ring 1 is not sent
	bool last_numbers_starved = false; // of what is past halo 0, the highest numbers are never sent
	bool people_untold = false; // people are left out of what holders tell each other
	bool silent_cubes_dropped = false; // the cubes of an island whose holder is not heard are forgotten
	bool leaving_unsaid = false; // nobody is told that somebody has left
	bool losses_unheard = false; // what the connection says it lost of people is not sent again
	bool near_by_cubes_alone = false; // what is near another island is asked of its cubes and not of its people
	bool handed_over_never = false; // a person who went on to another island is kept, and everybody is told of both
	bool crossing_forgets_place = false; // a person who comes from another island starts where new players do
	bool places_not_restored = false; // a holder that takes the island forgets where its people stood
	bool refusal_not_written = false; // an action that ran out of time is answered busy with no row to stop it
	bool conflict_unsettled = false; // a request is answered as not done though a copy of it may still land
	int actions_to_hold = 0; // not a defect: an action's transaction starts a second late, and its lane is full then
	bool held_is_quiet = false; // not a defect: the holder is quiet, and not only busy, while an action is held
	int actions_to_land_late = 0; // not a defect: an action's commit is held until after it is settled
	bool overlay_grant_unchecked = false; // an entering is committed without asking whether the overlay is held
	bool like_duplicates_counted = false; // a giver's second Like of a build is counted
	bool like_acknowledged_before_commit = false; // a giver is told its Like is given before it is committed
	bool build_shown_before_commit = false; // a build is in the island from the event that asks for it
	bool circle_owner_unchecked = false; // a build commits under a circle whoever sends it
	bool work_circle_unchecked = false; // a work already under one circle commits under another
	uint64_t party_every_ticks = 0; // not a defect: a test's shorter period, so that a run sees several jumps
	int64_t span_commit_timeout_milliseconds = 0; // not a defect: a comparison run's timeout in place of the contract's
	bool spans_sent_at_once = false; // not a defect: a comparison run without the wait for the bound
	bool party_off_schedule = false; // the party jumps by another period's draw
	bool party_restarts = false; // a holder that takes the island counts the party's periods from zero
	bool span_held_past_bound = false; // the next span is kept back after the tick has reached the bound
	bool release_without_pose = false; // a release commits without the pose its cube was shown at
	bool free_release_refused = false; // a release of a cube that nobody holds is refused
	bool replies_unidentified = false; // an answer does not repeat its request's identity
	bool quiet_late = false; // the holder goes quiet a margin late: it delivers on a lease with no margin left
	bool lease_counted_in_ticks = false; // the lease's age is the timer's firings since it was heard to be renewed
	double timer_late_seconds = 0; // not a defect: the next firing of a tick timer comes this much late, once
	double restore_delay_seconds = 0; // not a defect: an island's rows take this much longer to read back
	bool unknown_cubes_read = false; // a push for a cube that has no rows makes an entry and has the rows read
	bool failures_unheard = false; // an error in a transaction of the island, or in its feed, ends nothing
	int commits_to_fail = 0; // not a defect: this many span commits end in an error that no retry mends
	bool restoring_unrenewed = false; // the lease is not renewed while an island's rows are read back
	bool first_page_only = false; // of an island's rows only the first page is read
	int rows_page_bytes = 0; // not a defect: a test's smaller page, so that a run reads several
	int restores_to_delay = 0; // for this many restores; -1 is every one
	bool commit_delay_within_timeout = false; // not a defect: the delay is the database's, and counts as its time
	bool commits_stalled = false; // a write-behind commit waits here, as behind a database that has stopped
	uint64_t stalled_owner = 0; // the instance whose commits wait; 0 is every instance
	bool standbys_wait = false; // no instance takes a zone, so that a test's own second holder can
	bool relay_without_lease = false; // a holder that is fenced, or cannot commit, goes on delivering
	double commit_delay_seconds = 0; // every write-behind commit waits this long first: a slow database
	bool lease_read_removed = false; // a write-behind commit does not read the lease
	bool sequence_check_removed = false; // a commit sent again is applied again
	int unknown_results_to_inject = 0; // this many commits land and are reported as of unknown result
	int timeouts_to_inject = 0; // this many commits land and are reported as out of time
	bool timeout_is_failure = false; // a commit that ran out of time is taken as not landed, and a new span is written
	// Planted misses of the visibility check, each over a few ticks in every 32.
	bool miss_viewer_left_out = false; // one viewer is delivered nothing
	bool miss_tick_twice = false; // a tick is delivered a second time
	bool miss_stale_after_newer = false; // the tick before is delivered after a tick
	bool miss_resting_cube = false; // a cube nobody holds is not delivered
	bool miss_tick_zero = false; // a tick is delivered stamped with tick 0
	bool miss_beyond_kept = false; // a viewer is handed every held cube, however far
	// On every tick: a viewer that stands nowhere is handed every held cube of its island and of the neighbours.
	bool miss_nowhere_sees = false;
	// Planted misses across islands, each on every tick.
	bool miss_across_left_out = false; // interest is computed for each island alone
	bool miss_across_beyond_kept = false; // a neighbour's cubes are handed however far
	bool miss_across_band_dropped = false; // a neighbour's cube is let go at 50 m and not kept to 52 m
	bool miss_across_twice = false; // a neighbour's cube is handed twice in a tick, as by two instances
	bool miss_across_two_ticks_late = false; // a neighbour's state is that of two ticks before, stamped as on time
	bool miss_across_own_tick = false; // a neighbour's cubes are stamped with this island's tick
	bool miss_across_from_rows = false; // halo 0 is taken from the neighbour's committed rows and not from its holder
	bool miss_across_feed_late = false; // the live exchange opens at 50 m and not at halo 1
	bool miss_across_arrival_order = false; // a neighbour's states are applied as they arrive, the last one winning
	bool miss_across_held_on = false; // the state of a neighbour that has gone silent is held for ever
	bool jump_untold = false; // a jump is not told to the neighbours that were far by the last reading
	uint32_t read_as_ring = 0; // every neighbour's rows are read at this ring's pace, wherever it stands
	uint32_t read_as_ring_standing = 0; // the same, only while the island stands at its bound
	bool reading_missed_standing = false; // the first reading that falls due in each stand at the bound is left out
	bool reading_missed_after_stand = false; // one that falls due on the first tick after a stand is left out
	bool ring_forgotten = false; // what a dropped state told of a nearer ring is forgotten with it
	bool deposed_accepted = false; // a state is taken from an instance that the rows say lost the island
	// Not defects: what a test does to the messages between instances.
	double feed_dropped = 0; // the share that is lost
	double feed_delayed = 0; // the share that comes one to four ticks late
	bool feed_down = false; // nothing comes through while this is set
	bool feed_outages = false; // nothing comes through for half a second in every four

	// How often each defect changed what the role did, by its name above: not how often its place was reached, but how
	// often the role would have done something else there. A run in which it never did says nothing of the check.
	mutable std::map<std::string, uint64_t> effects;
	std::map<std::string, uint64_t> identity_of; // which session's request a row is, where a row does not say it
	void took_effect(const char* p_defect) const { effects[p_defect]++; }
};
inline PlantedDefects& planted_defects() {
	static PlantedDefects defects;
	return defects;
}

// What the visibility check reads, kept only under a simulation that asks for it: what the island had at each
// tick it delivered, and what it handed each viewer. A viewer is named by the address its session comes from.
struct CubeSeen {
	uint32_t gid = 0;
	uint32_t controller = 0; // 0: nobody holds the cube
	bool built = false; // a committed build, which is seen though nobody holds it
	int64_t position[3] = { 0, 0, 0 };
	bool operator==(CubeSeen const&) const = default;
};
// What a tick was delivered with of a neighbouring island: the reading of its committed rows that says who is in
// halo 1 (which of its ticks that is, when the reading began, and whose the lease is), and the live state its viewers
// are handed, when there is one.
struct NeighbourStated {
	uint32_t zone = 0;
	uint64_t epoch = 0;
	uint64_t tick = 0;
	double read_started = 0;
	uint64_t lease_owner = 0;
	uint64_t lease_epoch = 0;
	bool live = false;
	uint64_t live_epoch = 0;
	uint64_t live_tick = 0;
};
// A message of a holder to the holder of a neighbouring island, as it was sent, with the reading that said who is
// near; and as it came.
struct FeedMessage {
	uint32_t zone = 0;
	uint64_t owner = 0;
	uint64_t epoch = 0;
	uint64_t tick = 0;
	uint32_t to_zone = 0;
	double at = 0;
	uint64_t reading_epoch = 0;
	uint64_t reading_tick = 0;
	// And the live state that said so with it, when there was one: its tick and its cubes.
	uint64_t live_epoch = 0;
	uint64_t live_tick = 0;
	std::vector<uint32_t> live_gids;
	std::vector<uint32_t> gids;
	bool held_by_test = false; // the test dropped it or made it late
};
// A reading of a neighbour's rows: whose, of which island, which ring it stood in, and how long it took.
struct RingReading {
	uint64_t owner = 0;
	uint32_t zone = 0;
	uint32_t ring = 0;
	double asked_at = 0;
	double ended_at = std::numeric_limits<double>::max(); // for one that never ended too
	uint32_t of_zone = 0; // the island the reader held, and under which lease
	uint64_t of_epoch = 0;
	bool answered = false; // and then what the rows were: which tick, and whose lease
	uint64_t epoch = 0;
	uint64_t tick = 0;
	uint64_t lease_epoch = 0;
};
struct FeedArrival {
	uint64_t to_owner = 0;
	uint32_t zone = 0;
	uint64_t epoch = 0;
	uint64_t tick = 0;
	double at = 0;
	std::vector<uint32_t> gids;
};
// A cube of a neighbouring island as a viewer was handed it, with the neighbour's tick it was stamped with.
struct CubeAcross {
	uint32_t zone = 0;
	uint64_t tick = 0;
	CubeSeen cube;
	bool operator==(CubeAcross const&) const = default;
};
struct TickPositions {
	double at = 0; // the run loop's time when the tick was delivered
	uint64_t committed_tick = 0; // the last tick a commit covered, as the holder knew it then
	uint32_t zone = 0;
	uint64_t owner = 0; // the instance that held the island
	uint64_t epoch = 0;
	uint64_t tick = 0;
	std::vector<CubeSeen> cubes; // every cube the island has a pose for, by gid
	std::vector<std::pair<uint32_t, netphys::player::Place>> people; // by player
	std::vector<std::string> viewers; // every session that was up, by address
	std::vector<uint32_t> viewer_players; // and the player each acts for, or 0
	std::vector<NeighbourStated> neighbours; // by zone
};
struct TickDelivery {
	uint32_t zone = 0;
	uint64_t owner = 0;
	uint64_t epoch = 0;
	uint64_t tick = 0;
	std::string viewer;
	std::vector<CubeSeen> cubes;
	std::vector<CubeAcross> across; // by zone and gid
};
using PersonSeen = netphys::people::PersonSeen;
// The people of a tick, and which of them each viewer was handed.
struct PeopleTick {
	struct Viewer {
		std::string viewer;
		uint32_t player = 0;
		std::vector<uint32_t> handed; // by player
	};
	double at = 0;
	uint32_t zone = 0;
	uint64_t owner = 0;
	uint64_t epoch = 0;
	uint64_t tick = 0;
	std::vector<PersonSeen> people;
	std::vector<Viewer> viewers;
};
// Everything a viewer was told of in a tick of its island, near or far, of its own island or another.
struct ToldOf {
	bool person = false; // or a cube
	uint32_t zone = 0; // of the island that has it
	uint64_t tick = 0; // of a cube, that island's; of a person, the viewer's
	uint32_t number = 0; // the player, or the gid
	std::array<int64_t, 3> position = {};
	std::array<int16_t, 3> velocity = {}; // of a person: the code that their avatar carries
	size_t parts = 0; // tracked parts that their avatar names
	bool left = false; // a person, of whom this says that they have left
};
struct SightOfTick {
	double at = 0;
	uint32_t zone = 0;
	uint64_t owner = 0;
	uint64_t epoch = 0;
	uint64_t tick = 0;
	std::string viewer;
	uint32_t player = 0;
	std::vector<ToldOf> told;
};
// When a build's transaction was known to have committed, by the run loop's time.
struct BuildCommitted {
	uint32_t zone = 0;
	uint32_t gid = 0;
	double at = 0;
};
struct Observations {
	bool recording = false;
	// Commits that a test held back until their action was settled: those that then wrote nothing, and those
	// that landed.
	uint64_t late_commits_refused = 0;
	uint64_t islands_ended = 0; // instances whose island ended, but for those that were killed
	uint64_t commits_held = 0; // span commits that a test's stop of the database kept from starting
	uint64_t late_commits_landed = 0;
	// An answer as it was sent: to whom, to which request, and what identity it repeated.
	struct Answer {
		std::string viewer;
		uint32_t gid = 0;
		uint8_t action = 0;
		int outcome = 0;
		bool identified = false;
		uint32_t identity = 0;
	};
	std::vector<Answer> answers;
	std::vector<BuildCommitted> builds;
	// What an island did while it was held, by zone: for the cost of the span commit's timeout.
	struct Measured {
		uint64_t commits_sent = 0; // attempts, a span sent again counted again
		uint64_t commits_timed_out = 0;
		uint64_t timer_ticks = 0; // tick periods that passed
		uint64_t ticks_taken = 0; // of them, those in which the island's tick advanced
		// Where the island's one lane of transactions went, and how long a span commit attempt took from its send
		// to its result or to being cut off.
		uint64_t commit_attempts = 0;
		uint64_t commits_longer_than[4] = { 0, 0, 0, 0 }; // than 100, 250, 500 and 1000 ms
		double commit_seconds = 0;
		double action_seconds = 0;
		double read_seconds = 0;
		uint64_t cubes_read = 0; // cubes whose rows were read back one by one
		uint64_t spans_waited = 0; // spans kept back for the bound after a slow commit
		uint64_t idle_at_bound = 0; // tick periods at the bound with nothing in the island's lane
		uint64_t most_waiting = 0; // the most actions that waited at once
		uint64_t oldest_begun = 0; // the timer ticks the longest-waiting action had waited when it began
		uint64_t pushes_moved = 0;
		uint64_t pushes_behind = 0; // pushes older than one the island had taken
	};
	std::map<uint32_t, Measured> measured;
	// A span commit that landed: when its rows were first sent, which is when its lease renewal counts from.
	struct Renewal {
		uint32_t zone = 0;
		uint64_t owner = 0;
		uint64_t epoch = 0;
		double sent_at = 0;
		double landed_at = 0;
	};
	std::vector<Renewal> renewals;
	std::vector<Renewal> claims; // the same of a claim, and of a renewal before the island's first span
	std::vector<TickPositions> positions;
	std::vector<TickDelivery> deliveries;
	std::vector<PeopleTick> people; // the ticks that had anybody
	std::vector<SightOfTick> sights;
	std::vector<FeedMessage> messages;
	std::vector<FeedArrival> arrivals;
	std::vector<RingReading> readings;
};
inline Observations& observations() {
	static Observations observed;
	return observed;
}

} // namespace island_authority

#endif
